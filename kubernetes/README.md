# Published Kubernetes installation

Use the product's generic OCI chart. This repository owns the procedures and platform values, not the chart, cloud resources, or release manifests. Use a disposable cluster or a private namespace for initial acceptance. The [GKE example](gke/README.md) is the only platform-specific example here; EKS, AKS and RKE2 remain #847.

## Resolve and render an exact release

Install the matching [published CLI](https://github.com/coyote-ci/coyote-ci/blob/main/docs/guides/cli-installation.md) (verify archive size and checksum). In a private working directory, fetch the unchanged manifest and use it for the image digests, migration target and OCI chart digest:

```sh
set -eu
: "${VERSION:?set the published version}"
umask 077
mkdir -p store/releases chart
manifest="store/releases/$VERSION.json"
curl --proto '=https' --proto-redir '=https' -fsSLo "$manifest" \
  "https://storage.googleapis.com/bryanchoate-coyote-ci-releases/releases/$VERSION.json"
jq -e --arg version "$VERSION" '.release == $version and .helm.version == $version and .helm.name == "coyote-ci"' "$manifest" >/dev/null
coyote release resolve --release "$VERSION" --release-source "$PWD/store" --output release-overlay.yaml
chart_ref=$(jq -er '.helm.repository + "@" + .helm.digest' "$manifest")
helm pull "$chart_ref" --destination chart
```

Use a fresh `chart` directory per version and set `PACKAGE` to the single archive returned by Helm. For a generic cluster, start from the product's `deploy/helm/examples/generic-values.yaml` at the manifest's `.assembly.source.commit`, and adapt it to a site-owned `site.yaml`. See the [chart configuration reference](https://github.com/coyote-ci/coyote-ci/blob/main/deploy/helm/README.md#portable-configuration-reference). Provision PostgreSQL with TLS, secret references, ingress/certificates, and writable persistent storage before install. Create the control and execution namespaces before enabling a worker. For the filesystem backend, ensure the configured claim is writable and persist it across rollouts. Do not mount that PVC into execution Pods.

## Private install and acceptance

Set `NS` to the prepared control namespace and render before applying. Keep the resolved release overlay last among the values files. For native authentication, prepare the recovery descriptor offline and mount it with the other site secrets. Start with zero replicas, so migration is checked before application startup. Turn off any external autoscaler during this step.

```sh
: "${NS:?set the control namespace}" "${PACKAGE:?set the verified chart archive path}"
helm template coyote-ci "$PACKAGE" -n "$NS" -f site.yaml -f release-overlay.yaml > rendered.yaml
helm upgrade --install coyote-ci "$PACKAGE" -n "$NS" -f site.yaml -f release-overlay.yaml \
  --set server.replicas=0,frontend.replicas=0,worker.replicas=0,mcp.replicas=0 --wait --timeout 15m
```

Confirm the migration Job exits successfully at the manifest target. Native deployments also require the [DB-only recovery command](https://github.com/coyote-ci/coyote-ci/blob/main/deploy/docs/native-authentication.md#run-the-operator-commands) from the selected release's server image. Use release-specific operator instructions at the manifest's assembly source commit. The historical Helm operator renderer v1 is restricted to schema 76 and does not qualify 0.0.91 (schema 79); this example does not supply a replacement operator runner. Keep native serving replicas at zero unless you have a supported procedure for the selected release and have confirmed its success. Do not bypass migration hooks or use image rollback to reverse a schema change. For an existing installation, use the release-specific migration and backup requirements before changing anything.

Check frontend access privately first. Verify `/api/readyz` and anonymous denial from `/api/me`, then verify authenticated identity on intended HTTPS ingress. For native mode, verify and publish the initial catalog and switch to its application epoch before opening access. Confirm a fresh persisted worker heartbeat, run a disposable saved build, reopen its step log and download the exact artifact bytes. Repeat artifact retrieval after a workload restart. See the [full installation acceptance checklist](https://github.com/coyote-ci/coyote-ci/blob/main/docs/deployment.md#installation-acceptance). Verify these on the exact release and topology you operate; renderer success does not prove a running deployment.
