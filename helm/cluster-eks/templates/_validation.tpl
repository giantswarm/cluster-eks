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
{{- if and $karpenterNodePools (not $managedNodePools) }}
{{- fail (printf "karpenter node pools (%s) require at least one node pool of type \"machinepool\", because we schedule the karpenter controller not to run on nodes it provisions" (join ", " $karpenterNodePools)) }}
{{- end }}
{{- if and .Values.global.controlPlane.accessEntries (eq (include "cluster-eks.authenticationMode" .) "config_map") }}
{{- fail "global.controlPlane.accessEntries needs global.controlPlane.authenticationMode API_AND_CONFIG_MAP or API, EKS ignores access entries in CONFIG_MAP mode" }}
{{- end }}
{{- if and .Values.global.controlPlane.roleMapping (eq (include "cluster-eks.authenticationMode" .) "api") }}
{{- fail "global.controlPlane.roleMapping only reaches the aws-auth ConfigMap, which EKS ignores in API mode. Move each mapping to global.controlPlane.accessEntries with the role's full ARN, including its IAM path, see https://github.com/giantswarm/cluster-eks/blob/main/docs/access-entries.md" }}
{{- end }}
{{- end -}}
