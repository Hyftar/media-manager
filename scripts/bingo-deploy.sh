#!/usr/bin/env bash
# Deploys one commit of the bingo app (YABET) on the swarm. Runs ON THE SERVER,
# as the forced command of the GitHub Actions SSH key (see modules/bingo.nix),
# so the key can do nothing else:
#
#   ssh -p 22 bingo-deploy@server <40-character commit SHA> < settings.env
#
# The settings of the stack (the names listed below, from the GitHub secrets
# and variables) come on stdin as KEY=VALUE lines. They are parsed, never
# run: only the known names are accepted, and values are taken literally.
#
# It fetches deploy/stack.yaml at that commit from GitHub, deploys the image
# built from that commit (ghcr.io/...:sha-<SHA>) with those settings, then
# waits for the swarm to finish the update and fails if it was rolled back.
#
# By hand, on the server, with a .env file:
#   sudo -H -u bingo-deploy bingo-deploy <SHA> < deploy.env
set -euo pipefail

repo="${BINGO_REPO:-Hyftar/yet-another-bingo-event-tool}"
image_repo="${BINGO_IMAGE_REPO:-ghcr.io/hyftar/yet-another-bingo-event-tool}"
# The Caddyfile proxies to yabet_app.
stack="${STACK_NAME:-yabet}"
timeout="${DEPLOY_TIMEOUT:-300}"

# The settings deploy/stack.yaml reads. Not YABET_IMAGE: the image is the one
# of the commit. Not DATABASE_URL: it is put together below from DB_*.
settings=(
  DB_USER DB_PASSWORD DB_NAME
  SECRET_KEY_BASE TOKEN_SIGNING_SECRET
  PHX_HOST PHX_SCHEME PHX_PORT PHX_CHECK_ORIGIN APP_PORT
  DISCORD_BOT_TOKEN
  WOM_API_KEY WOM_COMPETITION_ID WOM_VERIFICATION_CODE
)
required=(
  DB_USER DB_PASSWORD DB_NAME SECRET_KEY_BASE TOKEN_SIGNING_SECRET PHX_HOST
)

# The command: a full commit SHA, nothing else gets through.
sha="${SSH_ORIGINAL_COMMAND:-${1:-}}"
if [[ ! "$sha" =~ ^[0-9a-f]{40}$ ]]; then
  echo "usage: <40-character commit SHA> < settings.env" >&2
  exit 2
fi

if [[ -t 0 ]]; then
  echo "Give the settings on stdin (KEY=VALUE lines): ... < deploy.env" >&2
  exit 2
fi

# Start from none of them, whatever the environment has.
unset "${settings[@]}"

# KEY=VALUE lines; blank lines and # comments are skipped, and one pair of
# quotes around a value is removed. Values are never printed (secrets).
lineno=0
while IFS= read -r line || [[ -n "$line" ]]; do
  lineno=$((lineno + 1))
  line="${line%$'\r'}"
  [[ -z "${line//[[:space:]]/}" || "$line" =~ ^[[:space:]]*# ]] && continue

  if [[ ! "$line" =~ ^([A-Z][A-Z0-9_]*)=(.*)$ ]]; then
    echo "settings, line $lineno: not KEY=VALUE." >&2
    exit 2
  fi
  name="${BASH_REMATCH[1]}"
  value="${BASH_REMATCH[2]}"

  if [[ " ${settings[*]} " != *" $name "* ]]; then
    echo "settings, line $lineno: unknown setting $name." >&2
    exit 2
  fi

  if [[ ${#value} -ge 2 && ( "$value" == \"*\" || "$value" == \'*\' ) ]]; then
    value="${value:1:${#value}-2}"
  fi

  export "$name=$value"
done

missing=()
for name in "${required[@]}"; do
  [[ -n "${!name:-}" ]] || missing+=("$name")
done
if ((${#missing[@]})); then
  echo "settings: not set: ${missing[*]}." >&2
  exit 2
fi

# In the stack, the database is always at db:5432. @uri percent-encodes each
# value (a password can hold characters that mean something in a URL); jq reads
# them from the environment, so that they don't show in the process list.
DATABASE_URL="$(jq -rn \
  '@uri "ecto://\(env.DB_USER):\(env.DB_PASSWORD)@db:5432/\(env.DB_NAME)"')"
export DATABASE_URL

# The published port: not one of the host's (22, 80, 443...).
if [[ -n "${APP_PORT:-}" ]] && ! [[ "$APP_PORT" =~ ^[0-9]{4,5}$ && "$APP_PORT" -ge 1024 && "$APP_PORT" -le 65535 ]]; then
  echo "settings: APP_PORT must be a port number from 1024 to 65535." >&2
  exit 2
fi

# Only commits already on main. GitHub serves commits pushed to forks under
# this repository's URLs too: without this, the key could deploy a stack.yaml
# of anyone's making (bind-mounting / or the Docker socket: root).
status="$(curl -fsSL --retry 3 -H 'Accept: application/vnd.github+json' \
  "https://api.github.com/repos/$repo/compare/main...$sha?per_page=1" \
  | jq -r .status)"
if [[ "$status" != behind && "$status" != identical ]]; then
  echo "Commit $sha is not on main (status: $status)." >&2
  exit 2
fi

# One deploy at a time.
exec 9>"$HOME/.deploy.lock"
flock 9

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

curl -fsSL --retry 3 -o "$workdir/stack.yaml" \
  "https://raw.githubusercontent.com/$repo/$sha/deploy/stack.yaml"

image="$image_repo:sha-$sha"
export YABET_IMAGE="$image"

echo "Deploying $image"
docker stack deploy \
  --with-registry-auth \
  --resolve-image always \
  --prune \
  -c "$workdir/stack.yaml" \
  "$stack"

# Wait for the app's rolling update. Failed if the swarm rolled back (the new
# container never got healthy). The image alone doesn't tell: redeploying the
# same commit with other settings rolls back to the same image. Done once no
# update is in progress and a container of the new image runs.
service="${stack}_app"
deadline=$((SECONDS + timeout))

# Each deploy clears the update state: leave the swarm time to start the update,
# or the old container could pass for the new one.
sleep 5

while ((SECONDS < deadline)); do
  spec_image="$(docker service inspect "$service" \
    --format '{{.Spec.TaskTemplate.ContainerSpec.Image}}')"
  state="$(docker service inspect "$service" \
    --format '{{if .UpdateStatus}}{{.UpdateStatus.State}}{{end}}')"

  if [[ "$spec_image" != "$image"* ]]; then
    echo "Deploy failed: the swarm went back to $spec_image (state: $state)." >&2
    docker service ps "$service" | head -n 6 >&2
    exit 1
  fi

  case "$state" in
    rollback_* | paused)
      echo "Deploy failed: the update did not get healthy (state: $state)." >&2
      docker service ps "$service" | head -n 6 >&2
      exit 1
      ;;
    updating) ;;
    *)
      tasks="$(docker service ps "$service" --filter desired-state=running \
        --format '{{.Image}} {{.CurrentState}}')"
      if awk -v image="$image" 'index($0, image) && / Running/ { found = 1 }
          END { exit !found }' <<<"$tasks"; then
        echo "Deployed $image"
        exit 0
      fi
      ;;
  esac

  sleep 5
done

echo "Deploy timed out after ${timeout}s (state: ${state:-none})." >&2
exit 1
