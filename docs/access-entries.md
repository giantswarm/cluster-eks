# EKS access entries

EKS authenticates IAM principals in one of three modes, set with
`global.controlPlane.authenticationMode`:

| Mode | EKS reads | The chart renders |
| --- | --- | --- |
| `CONFIG_MAP` | the `aws-auth` ConfigMap | `aws-auth` mappings only |
| `API_AND_CONFIG_MAP` (default) | access entries, then `aws-auth` | access entries and `aws-auth` mappings |
| `API` | access entries only | access entries only |

If a principal has both an access entry and an `aws-auth` mapping, EKS uses the
access entry.

The values use the AWS spelling. CAPA takes the same names in lower case, so the
`AWSManagedControlPlane` shows `api_and_config_map` and `ec2_linux`.

The mode only moves forward: `CONFIG_MAP` → `API_AND_CONFIG_MAP` → `API`. The
CAPA webhook rejects any change back, and EKS can't turn access entries off once
they are on. Once a cluster runs in `API` mode, EKS ignores `aws-auth` for good.

## What the chart creates

| Principal | Access entry |
| --- | --- |
| Role of the `AWSClusterRoleIdentity` (the CAPA role) | `STANDARD`, user `capa-controller`, group `giantswarm:cluster-admins`, `AmazonEKSClusterAdminPolicy` on the whole cluster |
| `GiantSwarmAdmin` role | `STANDARD`, user `cluster-admin`, group `giantswarm:cluster-admins`, `AmazonEKSClusterAdminPolicy` on the whole cluster |
| Karpenter node role (`<cluster>-karpenter-worker`) | `EC2_LINUX` |
| Each `global.controlPlane.accessEntries` item | as given |

CAPA creates the cluster as the CAPA role, and the kubeconfig it writes
authenticates as that role too. CAPI, CAPA and Flux, which installs the apps,
all reach the cluster through it. The chart reads the role from the
`AWSClusterRoleIdentity` that `global.providerSpecific.awsClusterRoleIdentityName`
names. If it can't look the identity up, it renders no entry for the role.

On a new cluster the chart sets `bootstrapClusterCreatorAdminPermissions: false`,
so EKS doesn't give the CAPA role an entry of its own. EKS reads the setting only
when it creates the cluster. If the chart has no entry for the role, it leaves
the setting at its default, `true`.

### `giantswarm:cluster-admins`

A ClusterResourceSet, `<cluster>-cluster-admins`, makes CAPI create a
ClusterRoleBinding in the workload cluster. The binding gives the
`giantswarm:cluster-admins` group the `cluster-admin` ClusterRole.

`AmazonEKSClusterAdminPolicy` alone isn't enough. Kyverno checks whether the
author of a policy with a generate rule may manage what the rule generates
(kyverno/kyverno#18720). It does that with a SubjectAccessReview that carries
only the user name and groups, and EKS access policies don't grant anything on
that basis. Without the group, Kyverno rejects every such policy Flux installs
with `policy author ... is not authorized`. In `aws-auth`, `system:masters`
covered this.

The chart creates no entries for managed node groups. EKS creates an `EC2_LINUX`
entry for a node group's role when it creates the node group in
`API_AND_CONFIG_MAP` or `API` mode.

CAPA creates and updates only the entries it created itself, which it tags. It
leaves entries that EKS or anyone else created alone. If a principal already has
an entry that CAPA didn't create, CAPA fails to create the entry from the chart
and keeps retrying. Don't list a managed node group role, or a principal you
created an entry for by hand.

## `accessEntries`

```yaml
global:
  controlPlane:
    accessEntries:
    - principalARN: arn:aws:iam::123456789012:role/viewers
      username: viewer:{{SessionName}}
      accessPolicies:
      - policyARN: arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy
    - principalARN: arn:aws:iam::123456789012:role/team-a
      kubernetesGroups:
      - team-a
      accessPolicies:
      - policyARN: arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy
        accessScope:
          type: namespace
          namespaces:
          - team-a
```

- Rendering fails if `authenticationMode` is `CONFIG_MAP`.
- `principalARN` is the full ARN of the role, including its IAM path, for
  example `arn:aws:iam::123456789012:role/aws-reserved/sso.amazonaws.com/eu-west-1/AWSReservedSSO_Admin_0123456789abcdef`
  for an IAM Identity Center role. `aws-auth` needs the path removed, access
  entries need it kept.
- Usernames and groups can't start with `system:`, `eks:`, `aws:`, `amazon:` or
  `iam:`. Grant cluster admin with `AmazonEKSClusterAdminPolicy` rather than
  `system:masters`.
- `EC2_LINUX` and `EC2_WINDOWS` entries take no username, groups or policies.
- Set a `username` on `STANDARD` entries. Without one, our CAPA version deletes
  and recreates the entry on every reconcile.
- An access entry is bound to the IAM role it was created for. If the role is
  deleted and created again with the same name, delete the entry so CAPA
  creates a new one.

## `roleMapping`

`roleMapping` is deprecated. The chart writes it to `aws-auth` only, so it keeps
working in `CONFIG_MAP` and `API_AND_CONFIG_MAP` mode. In `API` mode rendering
fails while `roleMapping` is set.

The chart doesn't turn `roleMapping` items into access entries: their role ARNs
have the IAM path removed, so in an access entry they would name the wrong
principal. Move each item to `accessEntries` yourself:

| `roleMapping` item | Access entry |
| --- | --- |
| `rolearn` | `principalARN`, with the role's IAM path added back |
| `groups` with `system:nodes` | `type: EC2_LINUX`, no username or groups |
| `groups` with `system:masters` | `AmazonEKSClusterAdminPolicy` instead of the group |
| other `groups` | `kubernetesGroups`, none starting with `system:`, `eks:`, `aws:`, `amazon:` or `iam:` |
| `username` | `username`, with the same restriction |

While a role is in both, EKS uses the access entry.

## Migrating an existing cluster

Clusters created before this change run in `CONFIG_MAP` mode.

### 1. `CONFIG_MAP` → `API_AND_CONFIG_MAP`

The chart upgrade does this step, because `API_AND_CONFIG_MAP` is the default.
To hold a cluster back, set `global.controlPlane.authenticationMode` to
`CONFIG_MAP` before upgrading.

CAPA switches the mode, which puts the control plane into `UPDATING` for a few
minutes, and then creates the access entries. Until they exist, `aws-auth`
still grants access, so this step should not lock anyone out.

Check that the switch worked:

```sh
aws eks describe-cluster --name <cluster> --query cluster.accessConfig
aws eks list-access-entries --cluster-name <cluster>
kubectl get events -n <org-namespace> --field-selector involvedObject.kind=AWSManagedControlPlane
```

There is no way back to `CONFIG_MAP` after this step. If something breaks, the
`aws-auth` mappings still work, so fix the access entry values rather than
rolling back.

EKS may create an access entry for the CAPA role itself when access entries are
turned on, because the role created the cluster. The EKS docs say it does so
for clusters created before access entries existed. CAPA can't take that entry
over, so it fails to create the chart's entry for the role and stops reconciling
the control plane:

```text
failed to create access entry for principal arn:aws:iam::<account>:role/giantswarm-<installation>-capa-controller
```

Delete the entry EKS created. CAPA creates the chart's entry at its next
reconcile, and needs no access to the cluster to do so:

```sh
aws eks delete-access-entry --cluster-name <cluster> --principal-arn <capa-role-arn>
```

### 2. Before `API`

In `API` mode, any principal without an access entry loses access at once.
Before you switch, check `aws eks list-access-entries` for:

- `GiantSwarmAdmin`
- the Karpenter node role
- every managed node group role (`nodes-<cluster>-<pool>`). The EKS docs don't
  say whether EKS creates entries for node groups that existed before the
  switch. If one is missing, create it with
  `aws eks create-access-entry --cluster-name <cluster> --principal-arn <role-arn> --type EC2_LINUX`
  or replace the node pool.
- the CAPA role, with the user `capa-controller` and the group
  `giantswarm:cluster-admins`. The kubeconfig CAPA generates authenticates as
  this role, and CAPA, CAPI and Flux use it to reach the cluster. If EKS's entry
  for the role is still there, see step 1.
- every `roleMapping` item, moved to `accessEntries`
- every principal in `aws-auth` that someone added by hand rather than through
  the chart: `kubectl -n kube-system get configmap aws-auth -o yaml`

Our CAPA fork must also include the upstream fix that stops CAPA from
recreating access entries without a username on every reconcile
(kubernetes-sigs/cluster-api-provider-aws `be0dc409`). In `API` mode, every
recreation of the Karpenter node role's entry briefly locks those nodes out.

### 3. `API_AND_CONFIG_MAP` → `API`

Set `global.controlPlane.authenticationMode` to `API`. The chart then stops
rendering `aws-auth` mappings, and EKS ignores the ConfigMap. This can't be
undone. If a principal turns out to be missing, add it to `accessEntries`.

## Behaviour changes

- `GiantSwarmAdmin` and the CAPA role are no longer in the `system:masters`
  group once their access entries exist, and neither is a `roleMapping` item
  moved to `accessEntries`. They are in `giantswarm:cluster-admins` instead,
  which has the same permissions, but policies or webhooks that exempt
  `system:masters` by group no longer match them.
- A principal that gets admin rights only from `AmazonEKSClusterAdminPolicy`
  can't create Kyverno policies with generate rules, see
  [`giantswarm:cluster-admins`](#giantswarmcluster-admins). Give such an entry a
  `kubernetesGroups` that RBAC binds to the permissions it needs.
- CAPA creates the access entries early in each control plane reconcile. If an
  entry can't be created, for example because the Karpenter node role doesn't
  exist yet, CAPA marks the control plane not ready and skips the rest: logging,
  encryption, tags, the IRSA OIDC provider, EKS add-ons, OIDC identity providers
  and `aws-auth`. It retries until the entry can be created.
