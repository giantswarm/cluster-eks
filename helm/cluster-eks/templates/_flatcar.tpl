{{- /*
    Operating system of a node pool: `flatcar` (default) or `al2023`.

    Argument: the node pool config, a value from the `global.nodePools` map.
*/ -}}
{{- define "node-pool-os" -}}
{{- .os | default "flatcar" -}}
{{- end -}}

{{- /*
    Name of Giant Swarm's Flatcar image, the same that cluster-aws uses. The image is built by the CI for every
    combination of Flatcar, Kubernetes and OS tooling version of a release.

    Example x86_64 result: `flatcar-stable-4230.2.0-kube-1.33.2-tooling-1.26.1-gs`
    Example arm64 result:  `flatcar-stable-4230.2.0-kube-1.33.2-tooling-1.26.1-arm64-gs`

    Argument: the root context, merged with `architecture` set to `x86_64` or `arm64`.

    This template is using "cluster.os.*" named templates that are defined in the cluster chart. For more details about
    how these templates work see cluster chart docs at https://github.com/giantswarm/cluster/tree/main/helm/cluster.
*/ -}}
{{- define "flatcar-image-name" -}}
{{- $osName := include "cluster.os.name" $ }}
{{- $osReleaseChannel := include "cluster.os.releaseChannel" $ }}
{{- $osVersion := include "cluster.os.version" $ }}
{{- $osToolingVersion := include "cluster.os.tooling.version" $ }}
{{- $k8sVersion := include "cluster.component.kubernetes.version" $ }}
{{- /* arm64 images use an `arm64-` infix before `-gs` because Packer's amazon-ebs builder rejects same-named AMIs across architectures. */}}
{{- $archInfix := "" }}
{{- if eq (.architecture | default "") "arm64" }}{{ $archInfix = "arm64-" }}{{ end }}
{{- $osName }}-{{ $osReleaseChannel }}-{{ $osVersion }}-kube-{{ $k8sVersion }}-tooling-{{ $osToolingVersion }}-{{ $archInfix }}gs
{{- end -}}

{{- /* AWS account that owns Giant Swarm's Flatcar images in the partition of the cluster */ -}}
{{- define "flatcar-image-owner" -}}
{{- if hasPrefix "cn-" (include "aws-region" $) }}306934455918{{ else }}706635527432{{ end }}
{{- end -}}

{{- /*
    S3 bucket that CAPA creates for the Ignition configs of Flatcar nodes. Same name as in cluster-aws.
*/ -}}
{{- define "s3-bucket-name" -}}
{{ include "aws-region" $ }}-capa-{{ include "resource.default.name" $ }}
{{- end -}}

{{- /*
    `AWSManagedControlPlane.spec.s3Bucket`, if any node pool runs Flatcar. CAPA uploads the Ignition config of each
    Flatcar node there, and the nodes download it with their IAM role:

    - the role of each Flatcar EKS managed node group (`nodesIAMInstanceProfiles` holds role names for EKS),
    - the Karpenter node role, for the Ignition configs that aws-resolver-rules-operator uploads under the
      `karpenter-machine-pool/` prefix.
*/ -}}
{{- define "s3-bucket" -}}
{{- $managedPoolRoles := list }}
{{- $hasFlatcarKarpenterPool := false }}
{{- range $name, $value := $.Values.global.nodePools | default $.Values.cluster.providerIntegration.workers.defaultNodePools }}
{{- if eq (include "node-pool-os" $value) "flatcar" }}
{{- if eq ($value.type | default "machinepool") "karpenter" }}
{{- $hasFlatcarKarpenterPool = true }}
{{- else }}
{{- $managedPoolRoles = append $managedPoolRoles (printf "nodes-%s-%s" (include "resource.default.name" $) $name) }}
{{- end }}
{{- end }}
{{- end }}
{{- if or $managedPoolRoles $hasFlatcarKarpenterPool }}
s3Bucket:
  name: {{ include "s3-bucket-name" $ }}
  {{- with $managedPoolRoles }}
  nodesIAMInstanceProfiles:
  {{- range . }}
  - {{ . }}
  {{- end }}
  {{- end }}
  {{- if $hasFlatcarKarpenterPool }}
  additionalIAMRoles:
  - name: {{ include "karpenter-node-iam-role" $ }}
    prefix: karpenter-machine-pool/*
  {{- end }}
{{- end }}
{{- end -}}

{{- /*
    Kubelet node labels of Flatcar worker nodes, rendered once per node pool by the `cluster` chart
    (`providerIntegration.workers.kubeadmConfig.nodeLabelsTemplateName`). Flatcar nodes register with the labels
    their kubelet sets, so this adds what EKS and Karpenter set on Amazon Linux nodes:

    - EKS managed node groups with a custom image don't get the node group labels, so the Karpenter host label
      is set here.
    - Karpenter node pools get `karpenter.sh/do-not-sync-taints=true`, so that Karpenter does not copy the
      NodePool taints and startup taints onto the Node, which races with controllers removing their startup
      taints. Karpenter only adds this label itself for non-`Custom` AMI families, and it has to be on the
      Node when it registers. See https://github.com/kubernetes-sigs/karpenter/issues/1772
*/ -}}
{{- define "eksWorkersNodeLabels" }}
{{- if eq ($.nodePool.config.type | default "machinepool") "karpenter" }}
- karpenter.sh/do-not-sync-taints=true
{{- else }}
{{- range $key, $value := include "karpenter-host-node-selector" $ | fromYaml }}
- {{ $key }}={{ $value }}
{{- end }}
{{- end }}
{{- end }}

{{- /*
    Kubelet node taints of Flatcar worker nodes, rendered once per node pool by the `cluster` chart
    (`providerIntegration.workers.kubeadmConfig.taintsTemplateName`). `customNodeTaints` are added by the
    `cluster` chart.

    Karpenter node pools register with `karpenter.sh/unregistered:NoExecute`, which Karpenter removes once
    it has registered the node, and with the taints and startup taints of the NodePool (see
    `karpenter-node-pool-taints` and `karpenter-node-pool-startup-taints`), since Karpenter does not sync
    them (see `eksWorkersNodeLabels`).
*/ -}}
{{- define "eksWorkersTaints" }}
{{- if eq ($.nodePool.config.type | default "machinepool") "karpenter" }}
- key: karpenter.sh/unregistered
  value: karpenter
  effect: NoExecute
{{- include "karpenter-node-pool-startup-taints" $.nodePool.config }}
{{- include "karpenter-node-pool-taints" $.nodePool.config }}
{{- end }}
{{- end }}

{{- /*
    Startup taints of a Karpenter node pool. EKS nodes never get a KubeadmConfig, so
    `node.cluster.x-k8s.io/uninitialized` is never applied and nothing would ever remove it. Cilium clears its
    own taint.

    Argument: the node pool config, a value from the `global.nodePools` map.
*/ -}}
{{- define "karpenter-node-pool-startup-taints" }}
- key: node.cilium.io/agent-not-ready
  value: "true"
  effect: NoExecute
{{- end }}

{{- /*
    Taints that cluster-eks adds automatically to a Karpenter node pool, on top of `customNodeTaints`.

    arm64 node pools get `kubernetes.io/arch=arm64:NoSchedule`, unless `customNodeTaints` already has a
    `kubernetes.io/arch` taint with the same effect: taints must be unique by key and effect.

    Argument: the node pool config, a value from the `global.nodePools` map.
*/ -}}
{{- define "karpenter-node-pool-taints" }}
{{- if eq (.architecture | default "") "arm64" }}
{{- $alreadySet := false }}
{{- range .customNodeTaints }}
{{- if and (eq .key "kubernetes.io/arch") (eq .effect "NoSchedule") }}
{{- $alreadySet = true }}
{{- end }}
{{- end }}
{{- if not $alreadySet }}
- key: kubernetes.io/arch
  value: arm64
  effect: NoSchedule
{{- end }}
{{- end }}
{{- end }}
