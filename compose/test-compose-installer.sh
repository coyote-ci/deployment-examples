#!/usr/bin/env bash
set -euo pipefail
export examples="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${PRODUCT_ASSETS:?set PRODUCT_ASSETS to an absolute directory of the pinned distribution files, preserving product paths}"
: "${PUBLISHED_MANIFEST:?set PUBLISHED_MANIFEST to the absolute path of the original 0.0.95 manifest}"
export PRODUCT_ASSETS PUBLISHED_MANIFEST
export PRODUCT_COMMIT=dc2646224c3ff5bfb19e01db5126e7c2c1ddaa59
export EXAMPLES_COMMIT=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
real_docker=$(command -v docker)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/coyote-installer-XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
cd "$scratch"
mkdir bin
export FIXTURE="$scratch/manifest.json" REQUESTS="$scratch/requests" PATH="$scratch/bin:$PATH"
cat > bin/curl <<'SH'
#!/bin/sh
while [ "$#" -gt 3 ]; do shift; done
printf '%s\n' "$1" >> "$REQUESTS"
case "$1" in
  https://storage.googleapis.com/bryanchoate-coyote-ci-releases/releases/1.2.3.json) cp "$FIXTURE" "$3";;
  https://storage.googleapis.com/bryanchoate-coyote-ci-releases/releases/0.0.95.json) cp "$PUBLISHED_MANIFEST" "$3";;
  https://raw.githubusercontent.com/coyote-ci/coyote-ci/"$PRODUCT_COMMIT"/*)
    cp "$PRODUCT_ASSETS/${1#*/$PRODUCT_COMMIT/}" "$3";;
  https://raw.githubusercontent.com/coyote-ci/deployment-examples/"$EXAMPLES_COMMIT"/compose/*)
    asset=${1##*/}
    [ "${FAIL_ASSET:-}" != "$asset" ] || exit 22
    if [ "${EMPTY_ASSET:-}" = "$asset" ]; then : > "$3"; else cp "$examples/$asset" "$3"; fi;;
  *) exit 1;;
esac
SH
cat > bin/docker <<'SH'
#!/bin/sh
case "$*" in 'buildx imagetools inspect --raw '*@sha256:*) ;; *) exit 1;; esac
printf '{"mediaType":"application/vnd.oci.image.index.v1+json","manifests":[{"platform":{"os":"linux","architecture":"amd64"}},{"platform":{"os":"linux","architecture":"%s"}}]}\n' "${TEST_ARCH:-arm64}"
SH
chmod +x bin/*
jq -n --arg digest "$(printf '%064d' 1)" --arg commit "$PRODUCT_COMMIT" '
  {commit:$commit,created_at:"2026-01-01T00:00:00Z"} as $source |
  {release:"1.2.3",schema_version:3,assembly:{build_id:"1",source:$source},
   components:(["frontend","worker","server","mcp","migrate"]|map({key:.,value:{version:"1.2.3",image:("registry.example/"+.+"@sha256:"+$digest),build:{id:"1",source:$source}}})|from_entries),
   helm:{name:"coyote-ci",version:"1.2.3",repository:"oci://registry.example/charts/coyote-ci",digest:("sha256:"+$digest)},
  compatibility:{schema_target:"123"},
   cli_artifacts:{"linux-arm64":{filename:"coyote_linux_arm64.tar.gz",url:"https://example.org/coyote_linux_arm64.tar.gz",size:1,sha256:$digest,build_id:"1"}}}' > good.json
install_release() { sh "$examples/install-assets.sh" 1.2.3 "$EXAMPLES_COMMIT"; }
for invalid_pin in '' main "${EXAMPLES_COMMIT:1}" "$EXAMPLES_COMMIT/../main" "$EXAMPLES_COMMIT"$'\nmain'; do
  if sh "$examples/install-assets.sh" 1.2.3 "$invalid_pin" 2>/dev/null; then exit 1; fi
done
if sh "$examples/install-assets.sh" 1.2.3 2>/dev/null; then exit 1; fi
[[ ! -e "$REQUESTS" && ! -e releases ]]
for invalid in 'del(.components.worker)' '.release="2.0.0"' '.components.server.image="example.org/server:latest"' '.assembly.source.commit="main"' 'del(.compatibility.schema_target)' '.compatibility.schema_target="0"' '.compatibility.schema_target="01"' '.compatibility.maintenance=null'; do
  jq "$invalid" good.json > "$FIXTURE"
  if install_release 2>/dev/null || [[ -e releases/1.2.3 ]]; then exit 1; fi
done
cp good.json "$FIXTURE"
if TEST_ARCH=386 install_release 2>/dev/null || [[ -e releases/1.2.3 ]]; then exit 1; fi
if FAIL_ASSET=prod-smoke.sh install_release 2>/dev/null || [[ -e releases/1.2.3 ]]; then exit 1; fi
if EMPTY_ASSET=single-host-compose.md install_release 2>/dev/null || [[ -e releases/1.2.3 ]]; then exit 1; fi
install_release
cmp good.json releases/1.2.3/manifest.json
R=$scratch/releases/1.2.3
SITE=$scratch/site
cmp "$PRODUCT_ASSETS/deploy/compose/keyring.yml" "$R/keyring.yml"
sh "$R/install-assets.sh" init
if sh "$R/install-assets.sh" init 2>/dev/null; then exit 1; fi
grep -Eq '^[0-9a-f]{64}$' site/secrets/push_event
tree=https://github.com/coyote-ci/coyote-ci/blob/$PRODUCT_COMMIT
links=$(grep -Eo '\]\([^)]+\)' "$R/single-host-compose.md")
while IFS= read -r link; do
  target=${link:2:${#link}-3}
  [[ "$target" == "$tree/"* ]] || exit 1
  if [[ -n "${PRODUCT_DOCS:-}" ]]; then
    path=${target#"$tree/"}
    [[ -f "$PRODUCT_DOCS/${path%%#*}" ]] || exit 1
    if [[ "$path" == *'#'* ]]; then
      sed -nE 's/^#+ (.*)$/\1/p' "$PRODUCT_DOCS/${path%%#*}" | tr '[:upper:] ' '[:lower:]-' | tr -d '.,' | grep -Fx "${path#*#}" >/dev/null
    fi
  fi
done <<< "$links"
[[ $(wc -l < releases/1.2.3/release.env) -eq 6 ]]
if install_release 2>/dev/null; then exit 1; fi
printf 'Passed release lock, exact commit, negative input, partial download and overwrite checks.\n'

jq -e --arg commit "$PRODUCT_COMMIT" '.release=="0.0.95" and .assembly.source.commit==$commit and .compatibility.schema_target=="84"' "$PUBLISHED_MANIFEST" >/dev/null
: > "$REQUESTS"
sh "$examples/install-assets.sh" 0.0.95 "$EXAMPLES_COMMIT"
R=$scratch/releases/0.0.95
cmp "$PUBLISHED_MANIFEST" "$R/manifest.json"
{
  printf '%s\n' 'https://storage.googleapis.com/bryanchoate-coyote-ci-releases/releases/0.0.95.json'
  printf "https://raw.githubusercontent.com/coyote-ci/coyote-ci/$PRODUCT_COMMIT/%s\n" docker-compose.prod.yml deploy/compose/{postgres,evaluation,header,keyring}.yml
  printf "https://raw.githubusercontent.com/coyote-ci/deployment-examples/$EXAMPLES_COMMIT/compose/%s\n" install-assets.sh site.env.example prod-smoke.sh single-host-compose.md
} | diff -u - "$REQUESTS"
cmp "$examples/prod-smoke.sh" "$R/prod-smoke.sh"
cmp "$examples/install-assets.sh" "$R/install-assets.sh"

walkthrough_wrapper() {
  awk -v heading="$1" '$0 == heading {section=1; next} section && /^### / {exit}
    section && /^COYOTE_COMPOSE_PROJECT=/ {body=1} body {print} body && /^\)$/ {exit}' \
    "$R/single-host-compose.md"
}
walkthrough_wrapper '### Start local evaluation' > dc.sh
test -s dc.sh
docker() {
  [[ "$1" == compose && ( "$*" == *' config --format json' || "$*" == *' config --quiet' ) ]] || return 1
  "$real_docker" "$@"
}
unset COYOTE_COMPOSE_PROJECT
source ./dc.sh
export MIGRATION_SCHEMA_TARGET=999
evaluation_site=$SITE
dc --profile mcp config --format json > evaluation.json
jq -e --slurpfile manifest "$PUBLISHED_MANIFEST" --arg site "$SITE" '
  .name=="coyote" and .services.server.environment.AUTH_MODE=="disabled" and
  .services.frontend.ports[0].host_ip=="127.0.0.1" and
  (.secrets|has("application_keyring")|not) and
  (.services.frontend.ports[0].published|tostring)=="3000" and
  .services.worker.environment.WORKER_EXECUTION_WORKSPACE_ROOT==($site+"/workspaces") and
  all(.secrets[]; .file|startswith($site+"/secrets/")) and
  (.services as $services | all($manifest[0].components|to_entries[]; $services[.key].image==.value.image)) and
  .services.migrate.environment.MIGRATION_SCHEMA_TARGET==$manifest[0].compatibility.schema_target' evaluation.json >/dev/null
walkthrough_wrapper '### Start privately and verify' > dc-auth.sh
test -s dc-auth.sh
(
  mkdir coyote-auth-install
  cd coyote-auth-install
  sh "$R/install-assets.sh" init
  sed 's/^WEB_PORT=3000$/WEB_PORT=3001/' site/site.env > site/site.env.port
  mv site/site.env.port site/site.env
  grep -E '^COYOTE_(PUBLIC_URL|APPLICATION_CONFIG_(MODE|EPOCH))=' "$R/site.env.example" >> site/site.env
  unset COYOTE_COMPOSE_PROJECT
  source ../dc-auth.sh
  for secret in database_url postgres_password session push_event; do
    test -s "$SITE/secrets/$secret"
    if cmp -s "$evaluation_site/secrets/$secret" "$SITE/secrets/$secret"; then exit 1; fi
  done
  export SITE_DIR="$evaluation_site" WORKSPACE_ROOT="$evaluation_site/workspaces" WEB_PORT=3000
    export COYOTE_PUBLIC_URL=https://wrong.invalid COYOTE_APPLICATION_CONFIG_MODE=deployment COYOTE_APPLICATION_CONFIG_EPOCH=9
    dc --profile mcp config --quiet
    dc --profile mcp config --format json | jq -e --slurpfile evaluation ../evaluation.json --slurpfile manifest "$PUBLISHED_MANIFEST" --arg site "$SITE" '
      .name=="coyote-auth" and .services.server.environment.AUTH_MODE=="oidc" and
      .services.server.environment.COYOTE_PUBLIC_URL=="https://ci.example.org" and
      .services.server.environment.COYOTE_APPLICATION_CONFIG_MODE=="application" and
      .services.server.environment.COYOTE_APPLICATION_CONFIG_EPOCH=="1" and
      .services.server.environment.COYOTE_APPLICATION_CONFIG_KEYRING_FILE=="/run/secrets/application_keyring" and
      ([.services.server.secrets[].source]|sort)==["application_keyring","database_url","local_auth_recovery","push_event","session"] and
      ([.services.migrate.secrets[].source]==["database_url"]) and
      (.services as $services | all($manifest[0].components|to_entries[]; $services[.key].image==.value.image)) and
      (.services as $services | all(["server","worker","mcp"][]; $services[.].depends_on.migrate.condition=="service_completed_successfully")) and
      .services.migrate.environment.MIGRATION_SCHEMA_TARGET=="84" and
      .services.frontend.ports[0].host_ip=="127.0.0.1" and
      (.services.frontend.ports[0].published|tostring)=="3001" and
      (.services|has("db")) and
      .services.worker.environment.WORKER_EXECUTION_WORKSPACE_ROOT==($site+"/workspaces") and
      any(.services.worker.volumes[]; .source==($site+"/workspaces") and .source==.target) and
      all(.secrets[]; .file|startswith($site+"/secrets/")) and
      ([$evaluation[0].volumes[].name] as $used | all(.volumes[]; .name as $name | ($used|index($name))==null)) and
      (.volumes|keys)==($evaluation[0].volumes|keys)' >/dev/null
  COYOTE_COMPOSE_PROJECT=coyote-proxy DB_OVERLAY= AUTH_OVERLAY="$R/header.yml" TRUSTED_PROXY_NETWORK=coyote-private-proxy \
    dc --profile mcp config --format json | jq -e --slurpfile manifest "$PUBLISHED_MANIFEST" '
      .services as $services | .name=="coyote-proxy" and ($services|has("db")|not) and ($services|has("mcp")) and
      $services.server.environment.AUTH_MODE=="header" and
      (.secrets|has("application_keyring")|not) and
      ($services.frontend.ports//[]|length)==0 and
      all($manifest[0].components|to_entries[]; $services[.key].image==.value.image) and
      $services.migrate.environment.MIGRATION_SCHEMA_TARGET==$manifest[0].compatibility.schema_target' >/dev/null
)
printf 'Passed 0.0.95 offline replay: evaluation, managed native and trusted-header Compose configuration.\n'
