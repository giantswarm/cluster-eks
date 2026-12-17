{{- define "managed-machine-pool-spec" }}
{{- $_unused := required "nodePoolName must be set" $.nodePoolName -}}
{{- $_unused := required "nodePoolObject must be set" $.nodePoolObject -}}
additionalTags:
  k8s.io/cluster-autoscaler/enabled: "true"
  sigs.k8s.io/cluster-api-provider-aws/cluster/{{ include "resource.default.name" $ }}: "owned"
{{- if eq (include "node-pool-os" $.nodePoolObject) "flatcar" }}
{{- /*
    Flatcar node groups use Giant Swarm's Flatcar image from a launch template. The node group needs
    `amiType: CUSTOM`, since EKS rejects any other AMI type with an image in the launch template.
    The bootstrap data is the Ignition config of the `EKSConfig` (rendered by the `cluster` chart), which
    CAPA stores in the S3 bucket of the cluster (see `s3-bucket`).
*/}}
amiType: CUSTOM
awsLaunchTemplate:
  name: {{ include "resource.default.name" $ }}-{{ $.nodePoolName }}
  {{- /* CAPA finds the image by name and owner, for the architecture of the instance type */}}
  imageLookupBaseOS: {{ include "cluster.os.version" $ | quote }}
  imageLookupFormat: {{ include "flatcar-image-name" (merge (dict "architecture" ($.nodePoolObject.architecture | default "x86_64")) $) }}
  imageLookupOrg: {{ include "flatcar-image-owner" $ | quote }}
  instanceMetadataOptions:
    {{- /* Cilium runs in ENI IPAM mode with `firstInterfaceIndex: 1`, so pods reach IMDS one hop away */}}
    httpPutResponseHopLimit: 2
    httpTokens: required
  instanceType: {{ $.nodePoolObject.instanceType | default "r6i.xlarge" }}
  rootVolume:
    encrypted: true
    size: {{ $.nodePoolObject.rootVolumeSizeGB | default 15 | max 15 }}
    type: gp3
  {{- /* /var/lib and /var/log, formatted and mounted by the Ignition config like in cluster-aws */}}
  nonRootVolumes:
  - deviceName: /dev/xvdd
    encrypted: true
    size: 120
    type: gp3
  - deviceName: /dev/xvde
    encrypted: true
    size: 30
    type: gp3
  sshKeyName: ""
ignition:
  storageType: ClusterObjectStore
  version: "3.4"
{{- else }}
amiType: {{ $.nodePoolObject.amiType | default "AL2023_x86_64_STANDARD" }}
instanceType: {{ $.nodePoolObject.instanceType | default "r6i.xlarge" }}
{{- end }}
availabilityZones: {{ include "aws-availability-zones" (dict "mp" $.nodePoolObject "Values" $.Values "Files" $.Files) | nindent 2 }}
availabilityZoneSubnetType: private
{{- $nodeLabels := include "custom-node-labels" $.nodePoolObject.customNodeLabels | fromYaml }}
{{- $nodeLabels = merge (include "karpenter-host-node-selector" $ | fromYaml) $nodeLabels }}
{{- $_ := set $nodeLabels "giantswarm.io/machine-pool" (printf "%s-%s" (include "resource.default.name" $) $.nodePoolName) }}
labels:
  {{- toYaml $nodeLabels | nindent 2 }}
roleName: nodes-{{ include "resource.default.name" $ }}-{{ $.nodePoolName }}
scaling:
  minSize: {{ $.nodePoolObject.minSize | default 1 }}
  maxSize: {{ $.nodePoolObject.maxSize | default 3 }}
{{- if and $.nodePoolObject.subnetIds (gt (len $.nodePoolObject.subnetIds) 0) }}
subnetIDs: {{ $.nodePoolObject.subnetIds | toYaml | nindent 2 }}
{{- end }}
{{- with $.nodePoolObject.updateConfig }}
updateConfig:
  {{- if .maxUnavailable }}
  maxUnavailable: {{ .maxUnavailable }}
  {{- else if .maxUnavailablePercentage }}
  maxUnavailablePercentage: {{ .maxUnavailablePercentage }}
  {{- end }}
{{- end }}
{{- end }}
{{- define "machine-pools" }}
{{- range $name, $value := .Values.global.nodePools | default .Values.cluster.providerIntegration.workers.defaultNodePools }}
{{- if or (not $value.type) (eq $value.type "machinepool") }}
{{- $ := set $ "nodePoolName" $name }}
{{- $ := set $ "nodePoolObject" $value }}
apiVersion: infrastructure.cluster.x-k8s.io/v1beta2
kind: AWSManagedMachinePool
metadata:
  labels:
    giantswarm.io/machine-pool: {{ include "resource.default.name" $ }}-{{ $name }}
    {{- include "labels.common" $ | nindent 4 }}
  name: {{ include "resource.default.name" $ }}-{{ $name }}
  namespace: {{ $.Release.Namespace }}
spec: {{- include "managed-machine-pool-spec" $ | nindent 2 }}
  eksNodegroupName: nodes-{{ include "resource.default.name" $ }}-{{ $name }}
---
{{ end }}
{{ end }}
{{- end -}}
{{- /*
    Bootstrap of the MachinePool, rendered by the `cluster` chart with its context and `$.nodePool` set.
    Flatcar node pools get the `EKSConfig` that the `cluster` chart renders. Amazon Linux 2023 node pools
    need no bootstrap data: EKS and Karpenter bootstrap the nodes with nodeadm.
*/}}
{{- define "machine-pool-bootstrap-config" }}
{{- if eq (include "node-pool-os" $.nodePool.config) "flatcar" }}
configRef:
  apiGroup: bootstrap.cluster.x-k8s.io
  kind: EKSConfig
  name: {{ include "cluster.internal.workers.eksConfig.name" $ }}
{{- else }}
dataSecretName: ""
{{- end }}
{{- end }}
