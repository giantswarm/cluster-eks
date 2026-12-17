# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Breaking change: Node pools run Giant Swarm's Flatcar Container Linux image by default, like on the other providers. The new `global.nodePools.<name>.os` field selects the operating system per node pool, `flatcar` (default) or `al2023`. EKS cannot change the image type of a managed node group, so existing node pools of type `machinepool` must set `os: al2023`, or be replaced by new node pools to move to Flatcar. The chart fails with an explanation when an existing node pool would change. The default node pool `def00` runs Flatcar and no longer sets `amiType`.
- Requires a cluster chart version with `EKSConfig` support, a CAPA version with Ignition support for EKS (`EKSConfig` `format: ignition`, `AWSManagedControlPlane.spec.s3Bucket` and `AWSManagedMachinePool.spec.ignition`, with the `BootstrapFormatIgnition` feature gate), an aws-resolver-rules-operator version that supports Flatcar Karpenter node pools on EKS, and Flatcar images with `aws-iam-authenticator`.
- Cilium: Enable ENI prefix delegation (`eni.awsEnablePrefixDelegation`). Without it, xlarge and 2xlarge nodes can only run 42 pods. It only applies to nodes that join after the `cilium-operator` restarted with the new flag.
- Chart: Update `cluster` to v9.7.0, which adds the `cilium-extensions` HelmRelease and lets Cilium fail over between API server endpoints.

### Added

- Flatcar node pools: The cluster chart renders an `EKSConfig` in Ignition format for each Flatcar node pool, with the same node configuration as on cluster-aws, and the `MachinePool` refers to it. CAPA stores the Ignition configs in the S3 bucket `<region>-capa-<cluster>`, which the Flatcar managed node group roles and the Karpenter node role can read.
- Flatcar managed node pools use a launch template with the Flatcar image, a 15 GB root volume and separate volumes for /var/lib (120 GB) and /var/log (30 GB), like cluster-aws. The new `architecture` field selects the arm64 image.
- Flatcar Karpenter node pools select the Flatcar images of both architectures, use the same volumes, and register with the `karpenter.sh/do-not-sync-taints=true` label and their taints and startup taints, since Karpenter does not set them for custom images.
- Flatcar Karpenter node pools keep the kubelet default of 110 pods, so the chart fails when such a node pool sets `maxPods` to another value. Other values need `os: al2023`.
- Add `global.nodePools.<name>.maxPods` for Karpenter node pools, rendered into the `EC2NodeClass` kubelet configuration. Defaults to 110, the same as on CAPA clusters, and allows 1 to 250. Needs aws-resolver-rules-operator with giantswarm/aws-resolver-rules-operator#544 on the management cluster. The `EC2NodeClass` changes once, so Karpenter replaces the existing nodes as drifted.
- Enable `cilium-extensions` with the Cilium IP pre-allocation per node size (`cluster.providerIntegration.apps.ciliumExtensions.enable`, values in `global.apps.ciliumExtensions`). Karpenter waits for it, so new nodes start with their `CiliumNodeConfig`, but only when the cluster's Release contains `cilium-extensions` and the app is rendered.

## [4.4.0] - 2026-12-15

### Changed

- Chart: Pull the `cluster` dependency from `oci://gsoci.azurecr.io/charts/giantswarm` instead of the HTTP `cluster-catalog`.
- Karpenter: Render the kubelet reservations and eviction threshold on the `KarpenterMachinePool`, with the values aws-resolver-rules-operator hardcodes today, so the `EC2NodeClass` keeps them once the operator takes the kubelet configuration from the `KarpenterMachinePool`.

## [4.3.0] - 2026-12-09

### Changed

- Breaking change: Replace the single OIDC identity provider of `global.controlPlane.oidc` with up to 10 providers in `global.controlPlane.oidc.eks.issuers`, keyed by the identity provider config name, and render them into `oidcIdentityProviderConfigs`. This requires a CAPA version that supports `oidcIdentityProviderConfigs`. The schema now rejects the previous fields below `global.controlPlane.oidc`.

## [4.2.1] - 2026-11-19

### Fixed

- Create the ServiceAccount and RBAC of the Cilium values jobs as pre-install hooks so that the install job can start while Helm waits for the release's resources.

## [4.2.0] - 2026-11-17

### Changed

- Chart: Update `cluster` to v9.6.0.

## [4.1.0] - 2026-11-04

### Changed

- Chart: Update `cluster` to v9.5.0.

## [4.0.0] - 2026-10-26

### Added

- Add the `giantswarm.io/machine-pool` label to the nodes of each EKS managed node group.
- Apply `global.nodePools.<name>.customNodeLabels` to the nodes of EKS managed node groups.
- Enable external-dns and external-dns-crossplane-resources, which creates the external-dns IAM role for the EKS OIDC provider. The OIDC domain is read from the `<cluster>-crossplane-config` ConfigMap.
- Enable cilium-servicemonitors and net-exporter.
- Enable the remaining default apps from `cluster-aws` that work on EKS: cert-exporter, cert-manager, chart-operator-extensions, cluster-autoscaler, coredns-extensions, k8s-dns-node-cache, metrics-server, node-exporter, observability-policies, priority-classes, prometheus-blackbox-exporter, security-bundle, vertical-pod-autoscaler, and vertical-pod-autoscaler-crd.
- Enable cluster-autoscaler-crossplane-resources, which creates the cluster-autoscaler IAM role for the EKS OIDC provider.
- Enable cert-manager-crossplane-resources, which creates the cert-manager IAM role for the EKS OIDC provider, and let cert-manager solve ACME challenges with Route53 DNS01 challenges.
- Add `global.nodePools.<pool>.replicas` for Karpenter node pools to keep a fixed number of nodes (static node pool). This is a tech preview of the alpha Karpenter `StaticCapacity` feature and requires a release with Karpenter v1.14.1 and the matching `aws-resolver-rules-operator`.
- Add `global.nodePools.<pool>.limits.nodes` to cap the number of nodes of a Karpenter node pool.
- Add the `Balanced` consolidation policy for Karpenter node pools.

### Changed

- Karpenter node pools: `customNodeLabels` can no longer override the `giantswarm.io/machine-pool` node label.
- Fail rendering if a `customNodeLabels` entry is not in `key=value` form.
- Bump `OCIRepository` resources from the `source.toolkit.fluxcd.io/v1beta2` API to `source.toolkit.fluxcd.io/v1`.
- Chart: Update `cluster` to v9.2.0.
- Chart: Migrate Apps to HelmReleases. This skips the App to HelmRelease migration of `cluster` v8.x, since there are no live EKS clusters that would need it.
- Cilium: Tolerate the `karpenter.sh/unregistered` taint for `cilium-operator`, `hubble-relay`, `hubble-ui` and `certgen`, since `cluster` no longer tolerates all taints for them.
- CoreDNS: Drop the deprecated network values, the `cluster` chart defaults already set them via the new interface.

### Fixed

- CoreDNS: Don't deploy the `coredns-controlplane` instance, since EKS has no control-plane nodes. `cluster` v7 sets `controlPlane.enabled`, which takes precedence over the deprecated `mastersInstance.enabled` that disabled it before. This requires coredns-app v1.31.0 or newer.
- Normalize lowercase `extraConfigs[*].kind` values of `global.apps.awsEbsCsiDriver` and `global.apps.karpenter` to the `ConfigMap` and `Secret` kinds that Flux accepts.
- The `helm.sh/chart` label is valid for long chart versions: the 63-character cut trims the whole trailing run of `-`, `.` and `_`.
- Make use of Kyverno and VPA CRDs conditional for Alloy components. This requires a newer version of observability-bundle, which takes `apps.<appName>.dependsOn` as a map.

## [3.1.0] - 2026-10-06

### Added

- CI: Run the full set of E2E test suites automatically on release PRs, via `.github/release-pr-body.md`. Towards https://github.com/giantswarm/roadmap/issues/4334
- Add karpenter support. For a node pool, set `global.nodePools.<name>.type` to `karpenter` to have karpenter manage a pool instead of an EKS managed node group. For now, karpenter can only run on a managed node pool, not on karpenter-provisioned node pools, to ensure it keeps running and doesn't get stopped while doing any provisioning.
- Deploy the `karpenter-taint-remover` app

### Changed

- Read the EKS node group update configuration from `global.nodePools.<name>.updateConfig`, where the schema has always documented it
- aws-ebs-csi-driver: Don't wait for a `cloud-provider-aws` HelmRelease, since the AWS cloud provider is part of the EKS control plane

## [3.0.0] - 2026-08-05

### Changed

- Chart: Update `cluster` to v7.0.0.

## [2.3.0] - 2026-07-15

### Changed

- Chart: Update `cluster` to v6.8.0.

## [2.2.0] - 2026-06-18

### Changed

- Chart: Update `cluster` to v6.7.0.

## [2.1.1] - 2026-06-17

### Changed

- Teleport Kube Agent: Conditionally disable PodMonitors and respect new values schema.

## [2.1.0] - 2026-06-16

### Changed

- Enable observabilityBundle app.
- Make: Align custom Makefile.
- Chart: Update `cluster` to v6.6.0.
- Chart: Properly truncate & trim version labels.
- Chart: Fix validation errors.
- Chart: Only install `install-cilium-values-update-job` on initial installation.

### Removed

- Renovate: Do no longer trigger E2E Tests on new PRs.

## [2.0.0] - 2026-05-11

### Added

- Add `appVersion` field to `Chart.yaml`.

### Removed

- Remove `cluster-shared` dependency — coredns-adopter job is now handled by `coredns-app` directly.

### Changed

- Disable kube-proxy and vpc addon by default since cilium replaces it.
- Override cluster-autoscaler `nodeSelector` for EKS — remove control-plane selector since EKS has no control-plane nodes.
- Disable coredns `mastersInstance` and null its control-plane nodeSelector for EKS.
- Enable coredns adopter job for EKS.
- Enable CoreDNS, Cilium and network-policies Apps.
- Chart: Update `cluster` to v6.4.0.

### Fixed

- Use `.Chart.AppVersion` instead of `.Chart.Version` for `app.kubernetes.io/version` labels.
- Rename `coreDnsExtensions` config template from `EKSCorednsHelmValues` to `EKSCoreDNSExtensionsHelmValues` to avoid confusion with the `coreDns` template name.
- Move `coreDns` Helm values config from `apps/` to the helmrelease config file, since coreDns is deployed as a HelmRelease.
- Use `cluster.providerIntegration.workers.defaultNodePools` of parent chart and define a working default for `replicas` (must be between `minSize` and `maxSize`).
- Only use `ServiceMonitor` and `VerticalPodAutoscaler` in aws-ebs-csi-driver if needed dependencies are enabled

## [1.3.0] - 2026-02-27

### Changed

- Chart: Update `cluster` to v5.3.0.
- Apps: Enable `rbac-bootstrap` as a default HelmRelease app.

## [1.2.1] - 2026-02-11

### Changed

- Disable podMonitor in teleport-kube-agent app.

## [1.2.0] - 2026-02-10

### Changed

- Disable all Giant Swarm apps by default, keeping only Teleport agent enabled.
- Only install Cilium hook jobs when Cilium is enabled.

### Added

- Add support for EKS addons configuration (`global.providerSpecific.addons`).
- Add support for disabling VPC CNI and kube-proxy (`global.providerSpecific.vpcCni.disable`, `global.providerSpecific.kubeProxy.disable`).
- Add support for pre-setting network resource IDs (`vpcId`, `internetGatewayId`).
- Add support for secondary VPC CIDR blocks (`vpcCidrs`).

### Fixed

- Fix Cilium HelmRelease patching to only run if HelmRelease exists.
- Fix EBS CSI driver HelmRelease values.

## [1.1.0] - 2025-11-03

### Fixed

- Fix availability zone handling in managed machine pool template.

## [1.0.0] - 2025-10-10

### Added

- Add `machine-pool-bootstrap-config` template to render `MachinePool` bootstrap config.
- Move `MachinePool` to be rendered by `giantswarm/cluster` chart.
- Expose `amiType` for node pools and default to `AL2023_x86_64_STANDARD`.
- Add `giantswarm/cluster` as a chart dependency.

### Changed

- Update API version for HelmReleases to `helm.toolkit.fluxcd.io/v2beta2`.
- Disable privilege escalation for helmrelease cleanup job.
- Use `giantswarm/cluster` to render the `Cluster` object.
- Fix ManagedMachinePool spec.
- Update AWSManagedControlPlane resource to align with the Cluster chart.
- Integrate Releases into the chart.
- Remove MachinePool spec hash from resource names.
- Update `giantswarm/cluster` to 4.0.2.
- Update `aws-ebs-csi-driver-app` to 3.2.0.

### Removed

- Remove deprecated `capi-node-labeler` app.

## [0.19.0] - 2024-09-19

### Fixed

- Give permissions to clean up all used `HelmReleases` to the cleanup job.

### Changed

- Don't delete `HelmRelease` clean up job if it failed.

## [0.18.0] - 2024-09-09

### Removed

- Remove permissive policies removal from cilium-app. There shouldn't be any clusters with those policies installed anymore.

### Changed

- Set `kubeProxyReplacement` to `'true'` instead of deprecated value `strict` in cilium values.
- Set provider specific configuration for cilium CNI ENI values.

## [0.17.1] - 2024-06-04

### Changed

- Fix rendering of control-plane role mapping values.

## [0.17.0] - 2024-06-04

### Changed

- Bump `cilium-app` to version 0.24.0 (cilium v1.15.4).
- Bump `cluster-shared` to version `0.7.1`.
- Fix `update-values-job` to include full CR name for `clusters.cluster.x-k8s.io`.

### Added

- Add network-policies-app with DNS policies enabled. This makes `kube-system` and `giantswarm` namespaces to be `deny` by default.
- Add `cluster-catalog` and `cluster-test-catalog` HelmRepositories.

### Changed

- Disable and remove permissive policies from cilium-app.

## [0.16.0] - 2024-03-20

### Changed

- Update kubernets version to `1.25.16` and remove use of PSPs.

## [0.15.0] - 2024-02-21

### Breaking Changes

- Set `availabilityZoneSubnetType` to `private` for machine pools. This prevents nodes from landing on public subnets. As this is an immutable field, upgrading will cause the existing machine pool will be deleted and replaced with a new one.

## [0.14.0] - 2024-02-13

### Added

- Add option to specify encryption config for the `AWSManagedControlPlane` to encrypt certain Kubernetes resources.

## [0.13.0] - 2024-02-12

### Changed

- Remove `"helm.sh/resource-policy": keep` annotation from node pool resources to properly deleted them when it is removed from helm values.

### Added

- Add propagating tags from `cluster-eks` to resources managed my `ebs-csi-driver`.
- Allow configuration of `subnetIDs` for node pool.
- Add option to configure `updateConfig` for node pool.

## [0.12.0] - 2024-01-30

### Changed

- Remove ingress and egress rules from the security group that AWS creates by default when creating a new VPC.

## [0.11.0] - 2024-01-19

### Changed

- Added additionalTags and annotation in managed machine pool template to support cluster-autoscaler in EKS.
- Render secondary subnets used for pods to the `AWSManagedControlPlane.spec.network.subnets` field.

## [0.10.0] - 2023-12-13

### Changed

- Add option to configure OIDC Provider Config.

## [0.9.0] - 2023-12-12

### Changed

- Move values under `.global`.

## [0.8.0] - 2023-12-12

### Changed

- Support longer node pool names and allow dashes.

## [0.7.0] - 2023-12-06

### Changed

- Fill `AWSManagedControlPlane.spec.network.subnets[*].id` field for managed subnets for compatibility with CAPA v2.3.0

## [0.6.3] - 2023-11-29

### Added

- Add global fields.

## [0.6.2] - 2023-11-08

### Changed

- Rollback default instance type to `r6i.xlarge`.

## [0.6.1] - 2023-11-08

### Changed

- Increased default instance type to `r6i.2xlarge`.

## [0.6.0] - 2023-11-07

### Added

- Allow configuration of `AWSManagedControlPlane.spec.AdditionalTags` value and add a default giantswarm tag.
- Add `aws-ebs-csi-driver-app` via `HelmRelease` CR.

## [0.5.2] - 2023-10-27

### Changed

- Bump `cilium-app` to version 0.16.0.
- Fetch AWS account ID automatically.

## [0.5.1] - 2023-10-25

### Changed

- Bump `coredns-app` to version 1.19.0 and adjust values.

## [0.5.0] - 2023-10-25

### Changed

- Use Cilium ENI mode.

### Added

- Add option to map custom IAM roles to EKS roles.
- Expose option to configure logging and enable logging by default.

## [0.4.0] - 2023-08-09

### Added

- Configure `IAMAuthenticatorConfig` to allow role `GiantSwarmAdmin` to get `cluster-admin` privileges in the EKS cluster.

## [0.3.2] - 2023-08-04

### Added

- Add annotation to `AWSManagedControlPlane` to enabled garbage collection of loadbalancers.

## [0.3.1] - 2023-07-20

- Add annotation to `AWSManagedControlPlane` for vpc and dns mode.

## [0.3.0] - 2023-07-12

### Added

- Add `coredns` adopter resource.

## [0.2.0] - 2023-07-07

### Added

- Add CNI/CSI/coredns apps as HelmReleases.

## [0.1.0] - 2023-06-29

### Added

- Add EKS templates.

[Unreleased]: https://github.com/giantswarm/cluster-eks/compare/v4.4.0...HEAD
[4.4.0]: https://github.com/giantswarm/cluster-eks/compare/v4.3.0...v4.4.0
[4.3.0]: https://github.com/giantswarm/cluster-eks/compare/v4.2.1...v4.3.0
[4.2.1]: https://github.com/giantswarm/cluster-eks/compare/v4.2.0...v4.2.1
[4.2.0]: https://github.com/giantswarm/cluster-eks/compare/v4.1.0...v4.2.0
[4.1.0]: https://github.com/giantswarm/cluster-eks/compare/v4.0.0...v4.1.0
[4.0.0]: https://github.com/giantswarm/cluster-eks/compare/v3.1.0...v4.0.0
[3.1.0]: https://github.com/giantswarm/cluster-eks/compare/v3.0.0...v3.1.0
[3.0.0]: https://github.com/giantswarm/cluster-eks/compare/v2.3.0...v3.0.0
[2.3.0]: https://github.com/giantswarm/cluster-eks/compare/v2.2.0...v2.3.0
[2.2.0]: https://github.com/giantswarm/cluster-eks/compare/v2.1.1...v2.2.0
[2.1.1]: https://github.com/giantswarm/cluster-eks/compare/v2.1.0...v2.1.1
[2.1.0]: https://github.com/giantswarm/cluster-eks/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/giantswarm/cluster-eks/compare/v1.3.0...v2.0.0
[1.3.0]: https://github.com/giantswarm/cluster-eks/compare/v1.2.1...v1.3.0
[1.2.1]: https://github.com/giantswarm/cluster-eks/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/giantswarm/cluster-eks/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/giantswarm/cluster-eks/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/giantswarm/cluster-eks/compare/v0.19.0...v1.0.0
[0.19.0]: https://github.com/giantswarm/cluster-eks/compare/v0.18.0...v0.19.0
[0.18.0]: https://github.com/giantswarm/cluster-eks/compare/v0.17.1...v0.18.0
[0.17.1]: https://github.com/giantswarm/cluster-eks/compare/v0.17.0...v0.17.1
[0.17.0]: https://github.com/giantswarm/cluster-eks/compare/v0.16.0...v0.17.0
[0.16.0]: https://github.com/giantswarm/cluster-eks/compare/v0.15.0...v0.16.0
[0.15.0]: https://github.com/giantswarm/cluster-eks/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/giantswarm/cluster-eks/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/giantswarm/cluster-eks/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/giantswarm/cluster-eks/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/giantswarm/cluster-eks/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/giantswarm/cluster-eks/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/giantswarm/cluster-eks/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/giantswarm/cluster-eks/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/giantswarm/cluster-eks/compare/v0.6.3...v0.7.0
[0.6.3]: https://github.com/giantswarm/cluster-eks/compare/v0.6.2...v0.6.3
[0.6.2]: https://github.com/giantswarm/cluster-eks/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/giantswarm/cluster-eks/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/giantswarm/cluster-eks/compare/v0.5.2...v0.6.0
[0.5.2]: https://github.com/giantswarm/cluster-eks/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/giantswarm/cluster-eks/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/giantswarm/cluster-eks/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/giantswarm/cluster-eks/compare/v0.3.2...v0.4.0
[0.3.2]: https://github.com/giantswarm/cluster-eks/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/giantswarm/cluster-eks/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/giantswarm/cluster-eks/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/giantswarm/cluster-eks/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/giantswarm/cluster-eks/releases/tag/v0.1.0
