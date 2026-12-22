{{- /*
The values use the AWS spelling, for example `API_AND_CONFIG_MAP`. CAPA takes the same names in
lower case.
*/ -}}
{{- define "cluster-eks.authenticationMode" -}}
{{ $.Values.global.controlPlane.authenticationMode | default "API_AND_CONFIG_MAP" | lower }}
{{- end -}}

{{- /*
The IAM role of the AWSClusterRoleIdentity, which CAPA creates and manages the cluster with. Flux
installs the apps as this role too, through the kubeconfig CAPA writes. Empty if the identity
can't be looked up, as in `helm template`.
*/ -}}
{{- define "cluster-eks.capaRoleARN" -}}
{{- $identity := lookup "infrastructure.cluster.x-k8s.io/v1beta2" "AWSClusterRoleIdentity" "" $.Values.global.providerSpecific.awsClusterRoleIdentityName -}}
{{- if $identity -}}
{{- $identity.spec.roleARN -}}
{{- end -}}
{{- end -}}

{{- /*
Group that cluster-admins.yaml binds to `cluster-admin` in the workload cluster. Access entries
can't use `system:masters`.
*/ -}}
{{- define "cluster-eks.clusterAdminsGroup" -}}
giantswarm:cluster-admins
{{- end -}}

{{- /*
Renders `spec.accessEntries` of the AWSManagedControlPlane: the CAPA role, the GiantSwarmAdmin
role, the Karpenter node role and `global.controlPlane.accessEntries`.

`global.controlPlane.roleMapping` only goes to `aws-auth`. Its role ARNs have the IAM path
removed, as `aws-auth` requires, so they would name the wrong principal in an access entry.

EKS creates the entries for managed node group roles itself. CAPA only touches entries it
created, which it tags, so it leaves those alone.
*/ -}}
{{- define "cluster-eks.accessEntries" -}}
{{- $partition := include "aws-partition" $ }}
{{- $accountID := include "aws-account-id" $ }}
{{- $adminPolicy := dict "policyARN" (printf "arn:%s:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy" $partition) "accessScope" (dict "type" "cluster") }}
{{- $clusterAdmins := list (include "cluster-eks.clusterAdminsGroup" $) }}
{{- $entries := list }}

{{- /*
The access policy lets the CAPA role do everything, but Kyverno checks who may create policies
with generate rules through a SubjectAccessReview with only the user and its groups, which access
policies don't satisfy (kyverno/kyverno#18720). The group gets it through RBAC. The access policy
is still needed: CAPI applies the ClusterRoleBinding for the group as this role.

EKS would create an entry for the role itself, without the group, and CAPA can't take that one
over. `bootstrapClusterCreatorAdminPermissions: false` stops it, but only on new clusters.

It comes first: on a new cluster CAPA has no other way in.
*/}}
{{- with include "cluster-eks.capaRoleARN" $ }}
{{- $entries = append $entries (dict
  "principalARN" .
  "type" "standard"
  "username" "capa-controller"
  "kubernetesGroups" $clusterAdmins
  "accessPolicies" (list $adminPolicy)
) }}
{{- end }}

{{- /*
The username is the one the role has in `aws-auth`. Setting it also stops CAPA from
recreating the entry on every reconcile, which it does when the spec has no username. The group
replaces `system:masters`, for the same reason as above.
*/}}
{{- $entries = append $entries (dict
  "principalARN" (printf "arn:%s:iam::%s:role/GiantSwarmAdmin" $partition $accountID)
  "type" "standard"
  "username" "cluster-admin"
  "kubernetesGroups" $clusterAdmins
  "accessPolicies" (list $adminPolicy)
) }}

{{- /*
Nothing else creates an entry for Karpenter nodes: they belong to no managed node group, so
EKS doesn't know their role.
*/}}
{{- $entries = append $entries (dict
  "principalARN" (printf "arn:%s:iam::%s:role/%s" $partition $accountID (include "karpenter-node-iam-role" $))
  "type" "ec2_linux"
) }}

{{- range $i, $accessEntry := $.Values.global.controlPlane.accessEntries }}
{{- $where := printf "global.controlPlane.accessEntries[%d] (%s)" $i $accessEntry.principalARN }}
{{- $type := $accessEntry.type | default "STANDARD" | lower }}
{{- $entry := dict "principalARN" $accessEntry.principalARN "type" $type }}
{{- if hasPrefix "ec2_" $type }}
{{- if or $accessEntry.username $accessEntry.kubernetesGroups $accessEntry.accessPolicies }}
{{- fail (printf "%s: %s entries take no username, kubernetesGroups or accessPolicies, EKS sets them" $where (upper $type)) }}
{{- end }}
{{- else }}
{{- with $accessEntry.username }}
{{- $_ := set $entry "username" . }}
{{- end }}
{{- with $accessEntry.kubernetesGroups }}
{{- $_ := set $entry "kubernetesGroups" . }}
{{- end }}
{{- $policies := list }}
{{- range $accessEntry.accessPolicies }}
{{- $scope := .accessScope | default dict }}
{{- $scopeType := $scope.type | default "cluster" }}
{{- if and (eq $scopeType "namespace") (not $scope.namespaces) }}
{{- fail (printf "%s: access policy %s has scope type namespace, but lists no namespaces" $where .policyARN) }}
{{- end }}
{{- $policyScope := dict "type" $scopeType }}
{{- if eq $scopeType "namespace" }}
{{- $_ := set $policyScope "namespaces" $scope.namespaces }}
{{- end }}
{{- $policies = append $policies (dict "policyARN" .policyARN "accessScope" $policyScope) }}
{{- end }}
{{- with $policies }}
{{- $_ := set $entry "accessPolicies" . }}
{{- end }}
{{- end }}
{{- $entries = append $entries $entry }}
{{- end }}

{{- /* EKS has one access entry per principal, so CAPA would fail to create the second one. */}}
{{- $seen := dict }}
{{- range $entries }}
{{- if hasKey $seen .principalARN }}
{{- fail (printf "principal %s has more than one access entry. The chart adds the role of the AWSClusterRoleIdentity, GiantSwarmAdmin and the Karpenter node role itself, so global.controlPlane.accessEntries must not list them, or a role twice, see https://github.com/giantswarm/cluster-eks/blob/main/docs/access-entries.md" .principalARN) }}
{{- end }}
{{- $_ := set $seen .principalARN true }}
{{- end }}

{{- toYaml $entries }}
{{- end -}}
