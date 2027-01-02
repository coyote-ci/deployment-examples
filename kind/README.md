# kind Kubernetes Smoke Test

These are local acceptance harnesses for Coyote development, not published-release installers or production topology. They were syntax-checked but not run in slice 5B. Use a disposable Docker host/context. The fixed-name Kind harness enables disabled auth and must stay on loopback.

Prerequisites: Docker Desktop, `kind`, `kubectl`, `jq`, `curl`, and a caller-supplied product source checkout. The development stack and build contexts come from that checkout; cluster configuration and worker manifests come from this repository. Run from the deployment-examples root:

```sh
: "${PRODUCT_ROOT:?set PRODUCT_ROOT to an absolute path to the product checkout}"
export PRODUCT_ROOT
bash kind/kind-up.sh
bash kind/kind-load.sh
bash kind/kind-smoke.sh
bash kind/kind-workspace-smoke.sh
bash kind/kind-reliability-smoke.sh
bash kind/kind-down.sh
```

Execution helpers use `imagePullPolicy: Always`. A local-only helper tag can make workspace acceptance fail with `ImagePullBackOff`; loading the worker into Kind does not make the helper tag pullable. Set `WORKER_KUBERNETES_HELPER_IMAGE` on the Kind worker deployment to a compatible image already pullable by the Kind nodes. No helper image was built or pushed in this slice.

For retry validation in an isolated cluster, interrupt only the first capability exchange from a workspace-prepare helper, then allow subsequent requests to reach the control plane. Verify the prepare helper and build succeed and an append-only marker written by the user command has exactly one entry. A normal workspace smoke run verifies the helper lifecycle but does not inject this fault.

The `coyote-ci` kind cluster has one control-plane and two worker nodes. `kind-up` starts the existing Compose Postgres/server dependencies and applies the namespace-scoped worker service account, Role, RoleBinding, and deployment. The worker runs in kind with in-cluster Kubernetes configuration; it reaches the Compose Postgres instance through Docker Desktop's `host.docker.internal` bridge. The server receives a generated kubeconfig from the harness-owned `/tmp/coyote-ci-kind/kubeconfig` path; no kubeconfig or workspace-revision storage is mounted into the worker.

`kind-load` performs a local Docker build and loads `coyote-ci-worker:kind` into Kind. The worker image pull policy is `Never`; this does not change the execution helper's pull policy.

`kind-down` deletes the cluster and stops the Compose database, migration, and server services started for the harness. It preserves the normal Compose volume for subsequent local development.

`kind-smoke` keeps the checkout-free, single-step baseline. `kind-workspace-smoke` submits a normal two-step pipeline through the Coyote API: `generate` publishes its workspace revision on one kind worker node, and `consume` restores that revision on the other node before checking its generated file. The local-only worker configuration pins the first two step indices to the two kind worker nodes; public pipeline syntax does not expose Kubernetes node selection. It verifies the deterministic Coyote Jobs, helper lifecycle, independent `emptyDir` workspaces, distinct Pod nodes, persisted build/step state, persisted terminal logs, Coyote labels, no claim tokens in metadata, and `automountServiceAccountToken: false`. It also verifies the controller identity has only the declared namespace-scoped permissions and cannot read secrets.

`kind-reliability-smoke` validates DB-first cancellation and controller restart/lease reclaim. It cancels a running Coyote-submitted Job through the API and verifies durable canceled build/step state, Job/Pod cleanup, and no terminal overwrite after another reconciliation window. It also scales the controller deployment to zero while a build Job continues, reads the harness-only 30-second lease from the deployed worker, waits for it to expire, restarts the controller, and verifies it adopts the same deterministic Job without rerunning the build before persisting success and terminal logs.

## Portable Helm acceptance

Run `PRODUCT_ROOT=/path/to/coyote-ci bash kind/kind-helm-smoke.sh` with Docker Buildx, Helm, Go, and the same Kind prerequisites. It builds source images in an isolated Kind cluster, installs the generic chart directly, and checks hook ordering, zero-to-normal bootstrap, release adoption without workload/namespace replacement, scoped RBAC, migration rejection and transactional retry, credential gating, and exact artifact bytes across upgrade and pod replacement. This source-based test uses disposable seeded database rows, not a real IdP login or a published release. Set `KIND_HELM_KEEP_CLUSTER=true` only when intentionally retaining the cluster for diagnostics; the reported scratch directory contains disposable test credentials and should not be committed.

The operator-wrapper cases are not run. See the [5C inventory](../docs/slice-5c-inventory.md#deferred-regression-assertions) for the blocked recovery assertions and historical fixtures. Helm runtime, workspace transfer, cancellation and restart recovery remain unverified after relocation.

### Execution evidence overlap

Run `PRODUCT_ROOT=/path/to/coyote-ci KIND_HELM_EVIDENCE=true bash kind/kind-helm-smoke.sh`. The smoke installs dormant support, enables admission, holds an old attempt open through a pinned-image upgrade, then runs a new attempt while the old compatible server is still available. It checks stable CA material, rotated claim, original Pod reuse, publication and finalization for both digests, and a legacy build after disabling admission. Set `EVIDENCE_PREVIOUS_PRODUCT_ROOT` to a separate compatible source checkout to test an actual release pair. Without it the two images use the same source with different embedded release versions; that checks digest continuity, not compatibility between different source revisions.