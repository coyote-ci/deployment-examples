# Single-host Docker Compose installation

Use a dedicated trusted Docker host (Linux amd64 or arm64), Compose 2.24.4+ with Buildx, POSIX shell, curl, jq and OpenSSL. Allow registry, source and release HTTPS access. No source checkout, compiler or Coyote CLI is needed. This is not the [contributor stack](https://github.com/coyote-ci/coyote-ci/blob/main/docs/contributing/local-development.md).

## First installation

Choose isolated local evaluation, managed native authentication, or trusted-header authentication before installing. This walkthrough pins published release `0.0.95` (schema target `84`); use release-specific documentation for other versions and upgrades. See [Coyote CI distributions](https://github.com/coyote-ci/coyote-ci/blob/main/docs/deployment.md) for the release contract.

Start in a private parent path without spaces. The evaluation example uses the `coyote-install` directory, Compose project `coyote` and loopback port 3000; choose unused values if any are already in use. For an authenticated install, follow the directory and project selection under **Authenticated deployment** before running this block. The proof also needs Bash, Git 2.28+ and `cmp`, and pulls `alpine:3.20`. On Docker Desktop use a file-shared host path. Set `VERSION` from the [published manifest](https://github.com/coyote-ci/coyote-ci/blob/main/docs/deployment.md#select-a-release) and `EXAMPLES_COMMIT` to the full, reviewed commit of this deployment-examples repository containing the installer and guide. Do not use a branch or a guessed tag. Fetch and inspect the installer as a file; do not pipe it into a shell.

```sh
set -eu
VERSION=0.0.95
: "${EXAMPLES_COMMIT:?set the reviewed deployment-examples commit}"
printf '%s\n' "$EXAMPLES_COMMIT" | jq -Rse 'test("^[0-9a-f]{40}([0-9a-f]{24})?\\n\\z")' >/dev/null
umask 077
INSTALL_DIR=${INSTALL_DIR:-coyote-install}
mkdir "$INSTALL_DIR"
cd "$INSTALL_DIR"
curl --proto '=https' --proto-redir '=https' -fSLo install-assets.sh "https://raw.githubusercontent.com/coyote-ci/deployment-examples/$EXAMPLES_COMMIT/compose/install-assets.sh"
```

After reviewing the downloaded installer:

```sh
sh install-assets.sh "$VERSION" "$EXAMPLES_COMMIT"
R="$PWD/releases/$VERSION"
jq -e '.release == "0.0.95" and .compatibility.schema_target == "84" and .assembly.source.commit == "dc2646224c3ff5bfb19e01db5126e7c2c1ddaa59"' "$R/manifest.json" >/dev/null
sh "$R/install-assets.sh" init
```

Run the install blocks in order in a fresh shell on the Docker host. The installer checks the five registry indexes for both architectures and stores the original manifest and coordinated `release.env` under `releases/VERSION`. The Compose distribution comes from the manifest's assembly source commit; the guide, installer, site template and smoke script come from `EXAMPLES_COMMIT`. `init` creates `site/site.env`, site secrets, and a private workspace. Neither operation replaces existing files. Keep absolute paths free of whitespace and shell metacharacters, and keep the site and secrets directories mode 0700. The database URL file must be readable by the non-root MCP container; its parent directory protects it on the host. Do not source env files or export site or component image overrides.

### Start local evaluation

Use the bundled PostgreSQL 17 overlay and the explicit disabled-identity overlay **only for isolated local evaluation**. The UI supplies a synthetic administrator without login. Do not expose it through a proxy, tunnel, ingress, or non-loopback bind. Set `COYOTE_COMPOSE_PROJECT` to a unique name and `WEB_PORT` in `site/site.env` to a free port if other instances exist; keep the project name and port consistent for follow-up commands. For a shared site, follow **Authenticated deployment** below instead.

```sh
COYOTE_COMPOSE_PROJECT=${COYOTE_COMPOSE_PROJECT:-coyote}
SITE="$(pwd -P)/site"
dc() (
  unset SITE_DIR WORKSPACE_ROOT WEB_PORT COYOTE_SERVER_IMAGE COYOTE_WORKER_IMAGE COYOTE_FRONTEND_IMAGE COYOTE_MIGRATE_IMAGE COYOTE_MCP_IMAGE MIGRATION_SCHEMA_TARGET
  docker compose -p "$COYOTE_COMPOSE_PROJECT" --env-file "$SITE/site.env" --env-file "$R/release.env" -f "$R/docker-compose.prod.yml" -f "$R/postgres.yml" -f "$R/evaluation.yml" "$@"
)
dc config --quiet
dc pull
dc up -d --wait
dc ps -a
dc logs migrate
test "$(dc port frontend 3000)" = 127.0.0.1:3000
curl -fsS http://127.0.0.1:3000/api/readyz
curl -fsS http://127.0.0.1:3000/api/me | jq -e '.data.auth_mode == "disabled" and .data.user.id == "disabled-mode-user"'
dc exec -T worker docker version
```

Expect `migrate` to exit **0**, the API readiness call to succeed, and Docker to report both client and daemon information. In `dc ps -a`, the frontend should be the only published host port, bound to loopback. If you changed `WEB_PORT`, use that port in the checks and URLs below. Visit `http://127.0.0.1:3000` and check **Workers** for a fresh persisted heartbeat. Worker process health and a successful `docker version` are not proof that a job runs.

### Run a proof build

The examples revision's smoke script creates a disposable project and saved job with a fixed inline pipeline. It checks for a real Alpine Docker step without a step-mounted Docker socket, looks for the persisted `coyote-compose-ok` log marker, and compares the downloaded `proof.txt` byte for byte. Even inline jobs need Git source. Use an empty, test-owned repository with one local commit and copy the same bundle into both containers. This needs no remote repository, Git credentials, GitHub App, or other integration.

```sh
FIXTURE=$(mktemp -d "$PWD/coyote-fixture.XXXXXXXX")
ORIGIN="/tmp/$(basename "$FIXTURE").git"
git init -q -b main "$FIXTURE/source"
git -C "$FIXTURE/source" -c user.name='Coyote proof' -c user.email=proof@localhost \
  -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q --allow-empty -m 'Local proof fixture'
git -C "$FIXTURE/source" bundle create "$FIXTURE/origin.bundle" main
for service in server worker; do
  dc cp "$FIXTURE/origin.bundle" "$service:$ORIGIN.bundle"
  dc exec -T "$service" git clone -q --bare "$ORIGIN.bundle" "$ORIGIN"
done
```

```sh
WEB=http://127.0.0.1:3000 \
  SMOKE_REPOSITORY="file://$ORIGIN" \
  SMOKE_REF=main bash "$R/prod-smoke.sh"
```

Expect `Verified persisted log and exact artifact`. Record the reported build and artifact IDs. In **Activity > Builds**, open that build and inspect the `verify` step log. The script leaves the records in place. For a manual run, use `file://$ORIGIN` (substitute its actual value) in [Your first Coyote build](https://github.com/coyote-ci/coyote-ci/blob/main/docs/getting-started.md#save-a-job). If a check fails, see [installation acceptance](https://github.com/coyote-ci/coyote-ci/blob/main/docs/deployment.md#installation-acceptance).

### Check persistence and stop

From the same installation directory, run `dc down` followed by `dc up -d --wait`. This recreates containers while retaining the named volumes. Check `/api/readyz` and the worker heartbeat again. Reopen the **same build**, confirm the step log still contains `coyote-compose-ok`, and set `BUILD_ID` and `ARTIFACT_ID` to the values from the smoke output to verify the **same artifact**:

```sh
: "${BUILD_ID:?set the recorded build ID}" "${ARTIFACT_ID:?set the recorded artifact ID}"
curl -fsS "http://127.0.0.1:3000/api/builds/$BUILD_ID/artifacts/$ARTIFACT_ID/download" -o proof-after-restart.txt
printf 'coyote-compose-ok\n' | cmp - proof-after-restart.txt
```

`cmp` exits zero with no output when the bytes match. The container-local Git origins do not survive recreation; repeat the bundle copy and clone before rerunning a job that uses them. When done, `dc stop` leaves containers and volumes, and `dc down` removes containers and the project network but preserves named volumes. Only use `dc down -v` to deliberately discard **this evaluation project's** database, artifact, workspace revision and cache volumes. It does not remove host files, site secrets or the downloaded release. Never use `-v` for a restart or upgrade.

## Authenticated deployment

### Preflight

- Use a dedicated Linux Docker host and the prerequisites above. Keep the Docker daemon private. Allocate persistent disk for the database (if bundled), artifacts, workspace revisions and the worker workspace. Keep the worker's absolute `WORKSPACE_ROOT` identical on the host and in the container; leave step Docker-socket mounting off.
- Select an [exact release](https://github.com/coyote-ci/coyote-ci/blob/main/docs/deployment.md#select-a-release). From the private **parent** directory in a fresh shell, set `INSTALL_DIR=coyote-auth-install` and `COYOTE_COMPOSE_PROJECT=coyote-auth` before running the asset download and `init` block under **First installation**. Use other unused names if needed. Do not run that block inside the evaluation directory, copy its `site/`, or point the authenticated project at evaluation data. The new directory gives `init` a fresh `site/site.env`, secrets and workspace; the distinct project name gives Compose separate database (when bundled), artifact, workspace revision and cache volumes. For external PostgreSQL or GCS, explicitly use a separate database or bucket/prefix, respectively; changing the project name does not isolate external state. If OIDC and evaluation run on the same host, set `WEB_PORT` in the new `site/site.env` to an unused loopback port (for example `3001`) and point the HTTPS proxy to it, never to the evaluation port.
- Keep the selected release's Compose files, `release.env`, image digests and schema target together. Verify backups, restoration and the intended isolation before starting a shared deployment.
- Choose bundled PostgreSQL 17 (`postgres.yml`) or a dedicated external database. For external PostgreSQL omit that overlay and replace the initialized `site/secrets/database_url` with the full URL. Use a reachable hostname, URL-escaped credentials, `sslmode=verify-full` and a trusted CA. Mount a private CA read-only at the same `sslrootcert` path for migrator, server, worker and optional MCP. Give Goose DDL rights and runtime consumers the required data/sequence access, not cluster superuser. See [database configuration](https://github.com/coyote-ci/coyote-ci/blob/main/deploy/docs/gcp-cloud-sql-postgres.md).
- Choose a canonical HTTPS origin, DNS, a certificate trusted by the browser and a reverse proxy. For native auth, also arrange an OAuth/OIDC client and an external account for the first administrator. Restrict ingress to operators until normal sign-in works. Coyote does not provision external databases, storage, ingress or identity providers. For acceptance use a fresh, disposable host or VM and the packaged PostgreSQL and filesystem storage; the released Compose file creates project-local volumes. Keep site files and secret backups protected and out of Git. Do not print resolved Compose config or enable shell tracing.

### Configure identity and ingress

Set `COYOTE_PUBLIC_URL` to the exact browser origin, without a path or trailing slash, in `site/site.env`. Use the downloaded `site.env.example` and the [authentication guide](https://github.com/coyote-ci/coyote-ci/blob/main/docs/guides/authentication.md) for callback, cookie and forwarded-header requirements.

- **Managed native:** In `site/site.env` set `COYOTE_APPLICATION_CONFIG_MODE=application` and `COYOTE_APPLICATION_CONFIG_EPOCH=1`. Keep this mode and epoch through startup and wizard completion. Preserve the generated browser signing secret (`site/secrets/session`); prepare an independent recovery password and descriptor plus a separate [application keyring](https://github.com/coyote-ci/coyote-ci/blob/main/deploy/docs/application-configuration.md#mounted-keyring) before startup. Register `https://<canonical-host>/auth/callback/<registration-id>` with the provider using the same registration ID you will enter in the wizard. Keep the provider client secret in protected storage until browser entry. Point the HTTPS proxy at the loopback frontend, preserve the public Host and Origin and forward the HTTPS scheme and `/api/setup/` and `/auth/` paths. Disable caching on setup and auth routes; do not capture setup bodies, cookies or callback query strings in any logs, traces or recordings.
- **Trusted authenticating proxy:** Add `header.yml`. Set `TRUSTED_PROXY_NETWORK` to the name of a dedicated, precreated external Docker network. Attach only the authenticating proxy and frontend to it; this overlay removes frontend host ports. Route to `frontend:3000`. Protect browser and application routes at the proxy, replace both Coyote identity headers from the authenticated identity, and exclude all direct backend routes from client access. Configure proxy login/logout and a policy for exposed machine or webhook routes. Use the exact asserted email in `BOOTSTRAP_ADMIN_EMAILS` if required. Do not synthesize human identity for unauthenticated requests. No native descriptor, keyring, or browser signing secret is required for header sign-in.

### Start privately and verify

From the new authenticated install directory, use the variables below before running `dc`. Set `DB_OVERLAY=` for external PostgreSQL. For trusted-header auth set `AUTH_OVERLAY="$R/header.yml"` instead of the keyring overlay. Do not include `evaluation.yml`. If needed, add reviewed local CA or storage overlays to the Compose invocation after the release files. Keep the same project name and site directory for later operations; changing the project name can select a different set of volumes.

```sh
COYOTE_COMPOSE_PROJECT=${COYOTE_COMPOSE_PROJECT:-coyote-auth}
SITE="$(pwd -P)/site"
DB_OVERLAY="$R/postgres.yml"
AUTH_OVERLAY="$R/keyring.yml"
dc() (
  unset SITE_DIR WORKSPACE_ROOT WEB_PORT COYOTE_SERVER_IMAGE COYOTE_WORKER_IMAGE COYOTE_FRONTEND_IMAGE COYOTE_MIGRATE_IMAGE COYOTE_MCP_IMAGE MIGRATION_SCHEMA_TARGET
  unset COYOTE_PUBLIC_URL COYOTE_APPLICATION_CONFIG_MODE COYOTE_APPLICATION_CONFIG_EPOCH
  if [ -n "$AUTH_OVERLAY" ]; then set -- -f "$AUTH_OVERLAY" "$@"; fi
  if [ -n "$DB_OVERLAY" ]; then set -- -f "$DB_OVERLAY" "$@"; fi
  docker compose -p "$COYOTE_COMPOSE_PROJECT" --env-file "$SITE/site.env" --env-file "$R/release.env" \
    -f "$R/docker-compose.prod.yml" "$@"
)
```

### Prepare and migrate a fresh managed site

If using trusted-header authentication, skip to **Start trusted-header authentication**. Do not commission an existing installation, an evaluation database, or a database with running Coyote writers. For existing data use the release-specific upgrade or recovery procedure instead.

Pull the server image selected by the manifest. In a private interactive terminal, generate the recovery password hash in a dedicated protected directory. The hash command prompts twice; never supply the password via flags, variables or pipes.

```sh
umask 077
SERVER_IMAGE=$(jq -er '.components.server.image' "$R/manifest.json")
dc pull server migrate
mkdir "$SITE/recovery-prep"
docker run --rm -it --pull=never --network none \
  --user "$(id -u):$(id -g)" \
  --mount "type=bind,src=$SITE/recovery-prep,dst=/prepare" \
  --entrypoint /app/server "$SERVER_IMAGE" auth-recovery hash --output /prepare/hash
```

Create `site/secrets/local-auth-recovery.yaml` locally with four fields: `administrator_id` (a new dedicated UUID), `username` (for example `recovery`), `password_hash` (the PHC string from the protected hash file), and `generation: 1`. Keep the descriptor and hash private; remove the temporary hash after recording it in the descriptor. Store the recovery password separately from browser credentials. Create the keyring at `site/secrets/application-keyring.yaml` with an independent random 32-byte key encoded as standard base64, following the mounted keyring format. Never put actual secret values in `site.env`, example files, Terraform, deployment logs or shell arguments.

Render quietly and run only PostgreSQL and the migrator. Omit the `db` command for external PostgreSQL. Confirm the migrator exits zero at target `84`; there must be no server, worker, frontend or MCP running yet.

```sh
dc config --quiet
dc up -d --wait db
dc up --force-recreate --no-deps --exit-code-from migrate migrate
dc ps -a
dc logs migrate
```

### Initialize recovery, commission and arm offline

The operator container uses only the database URL and recovery descriptor, and publishes no ports. For external PostgreSQL with a private CA or custom network, give this invocation the same trust mount and connectivity as the migrator. Confirm this is the intended fresh database before commissioning. The temporary `deployment` mode is for the commissioning command only; it is not the runtime configuration.

```sh
auth_operator() (
  mode=$1
  shift
  docker run --rm --pull=never --network "${COYOTE_COMPOSE_PROJECT}_default" \
    --mount "type=bind,src=$SITE/secrets/database_url,dst=/operator/database-url,readonly" \
    --mount "type=bind,src=$SITE/secrets/local-auth-recovery.yaml,dst=/operator/recovery.yaml,readonly" \
    -e DATABASE_URL_FILE=/operator/database-url \
    -e COYOTE_LOCAL_AUTH_RECOVERY_FILE=/operator/recovery.yaml \
    -e AUTH_MODE=oidc -e COYOTE_APPLICATION_CONFIG_MODE="$mode" \
    -e COYOTE_APPLICATION_CONFIG_EPOCH=1 \
    --entrypoint /app/server "$SERVER_IMAGE" "$@"
)
auth_operator deployment auth-recovery initialize &&
  auth_operator deployment installation commission --epoch 1 &&
  auth_operator application installation arm --epoch 1 --expect commissioned &&
  auth_operator application installation status
```

Require a commissioned, armed installation at epoch `1` before continuing. Arming is durable; it is not undone by an environment change. For an uncertain result, inspect status rather than changing the epoch or attempting to arm a different classification.

### Start application mode and complete the wizard

```sh
dc pull
dc up -d --wait
dc ps -a
curl -fsS https://ci.example.org/api/setup/status | jq -e '.status == "setup_required"'
```

Replace `https://ci.example.org` with the canonical HTTPS origin. Readiness is not installation completion. Before issuing a code, confirm that a clean browser on that origin reaches the wizard and cannot enter the normal application. In a private interactive terminal with shell tracing and session recording off, run:

```sh
dc exec server /app/server installation issue-setup-code --epoch 1
```

Enter the code directly in the browser. The command displays it once; it is single-use and expires after 30 minutes. The resulting setup session lasts at most one hour. If the code was lost or exposed, or access must be revoked, add `--replace` to invalidate the previous code or session. Do not capture stdout or run issuance through a hook, pipeline, Terraform, or a log collector. The recovery password cannot authorize setup.

1. **Welcome:** Redeem the code on the canonical HTTPS origin.
2. **Storage:** Validate the deployed storage. A server-side probe does not prove worker access.
3. **Identity provider:** Enter the registration and client credential. Confirm the exact callback, then verify using the intended administrator account.
4. **Administrator:** Enter the administrator's profile details. The verified external identity, not the email field, determines who can sign in.
5. **Review:** Complete installation and wait for `ready`. If the result is uncertain, check `/api/setup/status` rather than resubmitting. Sign in normally with the same provider and account; setup itself does not sign you in.

Do not change Compose values, recreate containers, or restart anything to finish the wizard. After normal sign-in, continue to **Clean-install acceptance**.

### Start trusted-header authentication

With `AUTH_OVERLAY="$R/header.yml"` and the authenticating proxy and network prepared, start privately. This is not a managed wizard installation.

```sh
dc config --quiet
dc pull
dc up -d --wait
dc ps -a
dc logs migrate
dc exec -T server printenv AUTH_MODE
dc exec -T worker docker version
```

Require migration exit zero at the manifest target and only the intended frontend exposure. `printenv AUTH_MODE` should show `header`; it does not prove that the service enforces authentication or that the proxy routes to the right stack. Before opening the site, verify a clean client cannot access `/api/me` through the intended HTTPS ingress. The proxy may deny or redirect before forwarding. Then verify `/api/me` reports the intended signed-in identity and complete the applicable [authenticated installation checks](https://github.com/coyote-ci/coyote-ci/blob/main/docs/deployment.md#authenticated-checks). A successful `/api/readyz` is not an authentication check.

The packaged Docker worker uses the same database and registers itself; there is no separate enrollment token. Check **Workers** for a fresh persisted heartbeat, then run a disposable saved job as an authorized user and verify persisted logs and exact artifact bytes. Independent native recovery applies to native deployments, not the trusted-header configuration.

- **MCP (optional):** Use `dc --profile mcp up -d --wait`. It has no host port. Use controlled private routing and [scoped human PAT authentication](https://github.com/coyote-ci/coyote-ci/blob/main/docs/guides/mcp.md#deploy-and-connect); verify absent/invalid bearer denial and an allowed read, not just readiness.
- **Push events (optional):** Use the site-owned `site/secrets/push_event` value in `X-Coyote-Secret` over HTTPS. Store it separately from the session key. Rotate by replacing the file, recreating the server and updating trusted senders; do not put it in `site.env`. [GitHub App webhooks](https://github.com/coyote-ci/coyote-ci/blob/main/docs/guides/github-app-integration.md) use a separate signing secret.

## Clean-install acceptance

Use a unique Compose project and empty site directory on a disposable Docker host/VM. Use the bundled database, filesystem storage, a private HTTPS endpoint with browser-trusted TLS, and a disposable provider registration/account. Do not use disabled auth to make a managed acceptance check pass. Record the manifest version and migration exit status. Run this before redeeming the code and again after completion; the output must not change:

```sh
docker inspect --format '{{.Id}} {{.State.StartedAt}} {{.RestartCount}}' $(dc ps -q server frontend worker)
```

Confirm `/api/setup/status` is `ready` and `dc exec -T server /app/server installation status` reports completion. A clean browser must not have administrator access; the verified administrator must be able to sign in normally. Check that the proxy and deployment logs do not capture setup bodies, cookies or callback queries. Confirm a fresh persisted worker heartbeat and `dc exec -T worker docker version`.

Run the local Git bundle creation and copy block under **Run a proof build** using the managed project's `dc` function. In the signed-in browser, follow [Your first Coyote build](https://github.com/coyote-ci/coyote-ci/blob/main/docs/getting-started.md#save-a-job): use **Manual URL** with `file://$ORIGIN` (substitute the actual path), ref `main`, and the documented inline pipeline. The build must succeed, its persisted `verify` step log must contain `coyote-compose-ok`, and downloaded `proof.txt` must match `printf 'coyote-compose-ok\n'` byte for byte. Record the build and artifact IDs. To prove persistence, separately recreate the same stack without deleting volumes, sign in, and reopen that same log and download the same artifact. Do not count this deliberate restart as a wizard step.

Report migration, initialization, arming, wizard and sign-in failures separately from worker execution, missing persisted logs and artifact failures. Record the last successful phase and the build ID when available; correlate only redacted diagnostics. See <https://github.com/coyote-ci/coyote-ci/issues/734> for execution diagnostics and step logging. Issue <https://github.com/coyote-ci/coyote-ci/issues/743> is specific to Kubernetes workload eviction and is not an explanation for a Compose failure. No live managed Compose acceptance is implied by the offline installer replay.

## Storage and trust

Service account credentials are disabled by default. The instance switch and lifetimes are optional server-only settings in `site/site.env`; recreate the server after changing them. Leave them disabled for the evaluation overlay. See [service account credential management and activation](https://github.com/coyote-ci/coyote-ci/blob/main/backend/docs/service-account-credentials.md) before enabling them on an authenticated installation.

PostgreSQL owns metadata, leases and logs. Named volumes hold authoritative artifact bytes and workspace revisions shared by server and worker. Worker cache snapshots persist but are regenerable. Execution worktrees and runtime cache binds are disposable: the worker and the host daemon **must see the same absolute workspace directory**. Do not reuse another installation's workspace. GCS remains opt-in: configure matching provider/bucket/prefix settings and scoped application-default credentials on each consumer via a site overlay; retain old provider access while rows reference it. See [GCS artifacts](https://github.com/coyote-ci/coyote-ci/blob/main/deploy/docs/gcp-gcs-artifacts.md) and [workspace revisions](https://github.com/coyote-ci/coyote-ci/blob/main/backend/docs/workspace-revisions.md).

Only the worker gets the host Docker socket. This gives it root-equivalent host authority; a shared daemon is not strong multi-tenant isolation. `WORKER_MOUNT_DOCKER_SOCKET=true` passes the socket into **every step on this worker**, not just one trusted job. Leave it false for normal work. Heartbeat and lease reclaim can repeat side effects. Immutable managed-image references work without a server-side Docker client; refreshing a tag through the local managed-image publisher requires one and is not supported here. Do not grant the API server the socket. Provider-backed Kubernetes workflows are unchanged.

## Maintenance and recovery

Where supported by the selected release, the smoke script can use a protected `SMOKE_COOKIE_JAR` for an OIDC test session or a mode-0600 `SMOKE_NETRC` for an authenticating test proxy. Treat those files as credentials, do not log their contents, and retire them after the test. Never use a caller-supplied identity header as proof of authentication. See [installation diagnostics](https://github.com/coyote-ci/coyote-ci/blob/main/deploy/docs/operations.md#diagnose-the-installation) if a check fails; do not disable auth or mount the daemon socket on the server to resolve a failure.

`dc logs -f server worker frontend` inspects services. `dc --profile mcp down` stops the project without deleting data. Restart using the same project, site, workspace and volumes. **`down -v` deletes named volumes**, not external DBs, GCS objects or host binds; never use it for an upgrade.

Record `jq -r .release "$R/manifest.json"` and the current schema. Download the matched new release into a separate directory; do **not** run `init` again. Drain work and quiesce ingress, then stop all old writers including MCP. Keep DB running for a consistent dump; back up database, both authoritative blob stores, secrets and site config together. Verify the backup can be restored. For bundled DB use `dc exec -T db pg_dump -U coyote -Fc coyote_ci > database.dump` into protected backup storage. Review the [migration runbook](https://github.com/coyote-ci/coyote-ci/blob/main/deploy/docs/database-migrations.md) and the target release notes before changing an existing installation.

```sh
dc --profile mcp stop frontend worker mcp server
R="$PWD/releases/$NEW_VERSION"
dc config --quiet && dc --profile mcp pull &&
  MIGRATION_MAINTENANCE_ACKNOWLEDGED=true dc up --force-recreate --no-deps --exit-code-from migrate migrate
```

A failed migration must leave writers stopped; diagnose before retrying. Maintenance acknowledgment does not override a retired transition. Do not bypass the guard; use a separately authorized fresh installation for an unsupported upgrade. After a supported migration succeeds, run `dc up -d --wait` (with `--profile mcp` if previously enabled). Do not use `start` or `--no-deps` to bypass the application service gate. Recheck `/api/readyz`, an old artifact by ID, worker heartbeat and a new proof job. An image rollback does not undo migrations; restore a compatible backup with ingress closed and workloads stopped.
