# Coyote CI Deployment Examples

Public Coyote CI installation procedures, deployment values, external operator tooling, and live acceptance harnesses. The [product repository](https://github.com/coyote-ci/coyote-ci) owns the application, generic Compose distribution, generic Helm chart and immutable releases. These examples do not depend on first-party infrastructure or a running Coyote instance to install or render a release.

| Directory | Reference | Validation |
| --- | --- | --- |
| [compose](compose/single-host-compose.md) | Packaged single-host evaluation, managed native installation and trusted-header authentication | Release 0.0.95 (schema 84) replayed offline; Compose config and site isolation checked. [Clean-install acceptance](compose/single-host-compose.md#clean-install-acceptance) is documented, not yet performed. |
| [kubernetes](kubernetes/README.md) | Published Helm installation, [GKE control plane and unified worker](kubernetes/gke/README.md), [external verifier](kubernetes/external-workspace-verifier.md) | GKE values rendered against the verified 0.0.91 chart. Cluster/CSI/IAM and verifier runtime deferred. |
| [kind](kind/README.md) | Local basic execution, workspace transfer, cancellation and controller restart recovery; separate portable Helm acceptance | Syntax and source-input guards checked. No Kind cluster provisioned. |
| [acceptance](acceptance/run-fixtures.sh) | Scenario runner against a caller-selected test instance and fixture Git repository | Syntax checked. Live fixture execution deferred. |

Run acceptance only against dedicated test installations. The Compose guide includes the manual persisted worker heartbeat and restart checks; the smoke scripts verify a saved build and persisted logs/artifacts. The fixture runner defaults to loopback; `real-network` scenarios depend on external registries/repos. See the [fixture runner usage](acceptance/run-fixtures.sh#L30) for inputs. The development Compose smoke requires the already-running contributor stack and `PRODUCT_ROOT` pointing to its source checkout, for example `PRODUCT_ROOT=/path/to/coyote-ci bash compose/dev-smoke.sh`. Published Compose and Helm installs do not require that checkout.

## Offline installer regression

Use the [original public 0.0.95 manifest](https://storage.googleapis.com/bryanchoate-coyote-ci-releases/releases/0.0.95.json) as `PUBLISHED_MANIFEST`. Populate an absolute `PRODUCT_ASSETS` fixture directory with `docker-compose.prod.yml` and `deploy/compose/{postgres,evaluation,header,keyring}.yml` from its `.assembly.source.commit` (`dc2646224c3ff5bfb19e01db5126e7c2c1ddaa59`), preserving product paths. Files can be fetched individually from the immutable product tree or extracted from a source archive. Optionally point `PRODUCT_DOCS` to that same tree's documentation for existence and anchor checks. With Bash, jq, OpenSSL and Docker Compose 2.24.4+ installed, run:

```sh
PRODUCT_ASSETS=/path/to/product-assets PUBLISHED_MANIFEST=/path/to/0.0.95.json \
  bash compose/test-compose-installer.sh
```

The test mocks HTTPS and Buildx, substitutes this working tree for a synthetic full examples SHA, and uses real `docker compose config`. No Docker daemon, private checkout or running service is used. A real immutable examples commit containing these files must be available publicly before distributing the bootstrap command. Select product versions and examples commits independently; neither the product release URL nor its manifest is changed.

The [slice 5C inventory](docs/slice-5c-inventory.md) records original paths and deferred assertions. Historical schema-76 tooling is not supported here. No new cloud platform was added.
