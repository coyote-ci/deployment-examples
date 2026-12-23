# GKE reference values

Use the [published generic chart](../README.md) with `control-plane-values.yaml`, optionally adding `unified-worker-values.yaml` to the **same** release. Replace every `example-*` resource name, identity, bucket, hostname, certificate and regional setting with site-owned configuration. These values do not create cloud resources. A separate worker Helm release is not required.

Prepare the control and execution namespaces; namespace values and workload-identity bindings must agree. Provide Workload Identity, the Secret Manager CSI integration, the Cloud SQL instance and reachable database, Gateway API and the referenced address/certificate map, and scoped GCS buckets or prefixes. Supply approved Secret Manager references for DB, workspace helper capability and session; create the referenced local recovery Secret separately. Grant access only to the identities that consume each resource. The optional worker overlay configures its own DB CSI mount and Cloud Build identity, registry and source bucket. Customize or disable Cloud Build if it is not part of this deployment.

Generate `release-overlay.yaml` and pull `PACKAGE` as in the [Kubernetes guide](../README.md#resolve-and-render-an-exact-release). From the examples root (or using absolute paths), render control only and then unified:

```sh
helm template coyote-ci "$PACKAGE" -n coyote-ci \
  -f kubernetes/gke/control-plane-values.yaml -f release-overlay.yaml
helm template coyote-ci "$PACKAGE" -n coyote-ci \
  -f kubernetes/gke/control-plane-values.yaml -f kubernetes/gke/unified-worker-values.yaml \
  -f release-overlay.yaml
```

Use the same values order for `helm upgrade --install`. Start with the [private install sequence](../README.md#private-install-and-acceptance). In addition to its zero-replica settings, use `--set server.replicasManagedExternally=false,frontend.replicasManagedExternally=false,worker.replicasManagedExternally=false,gateway.enabled=false` for initial migration and recovery setup. Restore only the intended replicas after those checks succeed, coordinating any external replica manager and leaving Gateway exposure off until private acceptance passes. Choose a unique TokenReview binding name when multiple installs share a cluster. After adding or moving a worker, verify the existing controller and its namespace are still owned by the intended release and no second controller claims its work.

Both forms rendered offline against the verified OCI chart for 0.0.91. GKE scheduling, CSI mounts, IAM and Cloud SQL connectivity, Gateway routing, Cloud Build, authenticated execution and cutover were not exercised in slice 5B. The [external workspace verifier](../external-workspace-verifier.md) is for an external Compose server, not the unified chart's in-cluster verifier.
