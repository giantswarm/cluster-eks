{{- define "validation" }}
{{/*
No rendered templates live in here.
Instead this is used to perform some validation checks on values that dont make sense elsewhere.
*/}}
{{- $karpenterNodePools := list }}
{{- $managedNodePools := list }}
{{- range $name, $value := .Values.global.nodePools | default .Values.cluster.providerIntegration.workers.defaultNodePools }}
{{- if eq ($value.type | default "machinepool") "karpenter" }}
{{- $karpenterNodePools = append $karpenterNodePools $name }}
{{- else }}
{{- $managedNodePools = append $managedNodePools $name }}
{{- end }}
{{- end }}
{{- range $name, $value := .Values.global.nodePools | default .Values.cluster.providerIntegration.workers.defaultNodePools }}
{{- /* The `EKSConfig` of Flatcar nodes keeps the kubelet default of 110 pods */}}
{{- if and (eq ($value.type | default "machinepool") "karpenter") (eq (include "node-pool-os" $value) "flatcar") (hasKey $value "maxPods") (ne (int $value.maxPods) 110) }}
{{- fail (printf "node pool %q: `maxPods` other than 110 is only supported with `os: al2023`" $name) }}
{{- end }}
{{- if ne ($value.type | default "machinepool") "karpenter" }}
{{- $os := include "node-pool-os" $value }}
{{- if and (eq $os "flatcar") $value.amiType (ne $value.amiType "CUSTOM") }}
{{- fail (printf "node pool %q: `amiType: %s` is an Amazon Linux image, but the node pool runs Flatcar (`os` defaults to `flatcar`). Set `os: al2023` to keep Amazon Linux." $name $value.amiType) }}
{{- end }}
{{- if and (eq $os "al2023") (eq ($value.amiType | default "") "CUSTOM") }}
{{- fail (printf "node pool %q: `amiType: CUSTOM` needs `os: flatcar`" $name) }}
{{- end }}
{{- /*
    EKS cannot change the image type of a managed node group, so the operating system of an existing node pool
    cannot change. Since `os` defaults to `flatcar`, explain that instead of failing on the CAPA webhook.
*/}}
{{- $existing := lookup "infrastructure.cluster.x-k8s.io/v1beta2" "AWSManagedMachinePool" $.Release.Namespace (printf "%s-%s" (include "resource.default.name" $) $name) }}
{{- if $existing }}
{{- $existingIsFlatcar := eq ((($existing).spec).amiType | default "") "CUSTOM" }}
{{- if and (eq $os "flatcar") (not $existingIsFlatcar) }}
{{- fail (printf "node pool %q runs Amazon Linux, and EKS cannot change the image type of a managed node group. Set `os: al2023` to keep it, or create a new node pool to move to Flatcar." $name) }}
{{- else if and (eq $os "al2023") $existingIsFlatcar }}
{{- fail (printf "node pool %q runs Flatcar, and EKS cannot change the image type of a managed node group. Set `os: flatcar` to keep it, or create a new node pool to move to Amazon Linux." $name) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- if and $karpenterNodePools (not $managedNodePools) }}
{{- fail (printf "karpenter node pools (%s) require at least one node pool of type \"machinepool\", because we schedule the karpenter controller not to run on nodes it provisions" (join ", " $karpenterNodePools)) }}
{{- end }}
{{- end -}}
