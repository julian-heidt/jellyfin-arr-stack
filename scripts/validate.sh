#!/usr/bin/env bash
# Checks the compose files and scans the repository for values that should not be public.
#
# What it does:
#   1. Renders media-stack-gluetun.yml with the placeholder values from stack.env.example,
#      alone and with media-stack-no-nfs.override.yml, and checks the result.
#   2. Renders nginx-proxy-manager.yml with docker stack config and with docker compose config.
#   3. Scans every file in the repository for private-looking values.
#
# It copies the compose files to a temporary directory and never reads your stack.env.
# It needs Docker Compose 2.23.1 or later and a Docker CLI that has the stack command.
# It does not need a running Docker daemon or a Swarm.
#
# Optional: set DENYLIST_FILE to a file of extended regular expressions, one per line,
# to fail on your own private names. Lines that start with # are comments. Keep that file
# outside the repository.
#
# Usage: bash scripts/validate.sh
# Exit status is 0 when every check passes and 1 otherwise.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MEDIA=media-stack-gluetun.yml
OVERRIDE=media-stack-no-nfs.override.yml
NPM=nginx-proxy-manager.yml
MIN_COMPOSE=2.23.1

passed=0
failed=0
ok() {
  printf 'ok    %s\n' "$1"
  passed=$((passed + 1))
}
bad() {
  printf 'FAIL  %s\n' "$1"
  failed=$((failed + 1))
}
note() { printf 'warn  %s\n' "$1"; }

# The shell environment outranks --env-file, so clear every variable the stack reads.
unset APPDATA_DIR APPDB_EXPORT NAS_ADDR TZ VPN_SERVICE_PROVIDER VPN_TYPE \
  RECYCLARR_AUTH_USERNAME NPM_NODE PUID PGID UMASK OPENVPN_USER OPENVPN_PASSWORD \
  SERVER_HOSTNAMES FIREWALL_VPN_INPUT_PORTS VPN_PORT_FORWARDING VPN_PORT_FORWARDING_PROVIDER \
  PORT_FORWARD_ONLY JELLYFIN_PublishedServerUrl RECYCLARR_API_KEY SONARR_API_KEY \
  RADARR_API_KEY QBITTORRENT_API_KEY QBITTORRENT_USERNAME QBITTORRENT_PASSWORD 2>/dev/null || true

for tool in docker grep cut mktemp; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "FAIL  $tool is not installed" >&2; exit 1
  }
done

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

for f in "$MEDIA" "$OVERRIDE" "$NPM" stack.env.example; do
  if [ ! -f "$ROOT/$f" ]; then
    echo "FAIL  missing file: $f" >&2
    exit 1
  fi
  cp "$ROOT/$f" "$WORK/$f"
done
cp "$WORK/stack.env.example" "$WORK/stack.env"
grep -v '^NAS_ADDR=' "$WORK/stack.env" >"$WORK/stack.nonas.env"

# True when dotted version $1 is at least dotted version $2.
version_ge() {
  local IFS=. i
  local -a a b
  read -r -a a <<<"$1"
  read -r -a b <<<"$2"
  for i in 0 1 2; do
    if ((${a[i]:-0} > ${b[i]:-0})); then return 0; fi
    if ((${a[i]:-0} < ${b[i]:-0})); then return 1; fi
  done
  return 0
}

# Renders the media stack. Usage: render <name> <env-file> <compose args...>
# Writes $WORK/<name>.yml and $WORK/<name>.err and returns the exit status of compose.
render() {
  local name=$1 envfile=$2
  shift 2
  (cd "$WORK" && docker compose --env-file "$envfile" "$@" config) \
    >"$WORK/$name.yml" 2>"$WORK/$name.err"
}

# ---------------------------------------------------------------- tool versions
compose_version="$(docker compose version --short 2>/dev/null || true)"
compose_version="${compose_version#v}"
compose_version="${compose_version%%-*}"
if [ -z "$compose_version" ]; then
  bad "docker compose is not available"
  echo "validate: $passed passed, $failed failed"
  exit 1
elif version_ge "$compose_version" "$MIN_COMPOSE"; then
  ok "Docker Compose $compose_version is at least $MIN_COMPOSE"
else
  bad "Docker Compose $compose_version is older than $MIN_COMPOSE, which the inline Jellyfin config needs"
fi

# ---------------------------------------------------------------- media stack, NFS volumes
if render base stack.env -f "$MEDIA"; then
  ok "$MEDIA renders with the placeholder environment"
else
  bad "$MEDIA does not render"
  sed 's/^/      /' "$WORK/base.err" >&2
fi

if grep -qi 'is not set' "$WORK/base.err"; then
  bad "$MEDIA reads a variable that stack.env.example does not set"
  grep -i 'is not set' "$WORK/base.err" | sed 's/^/      /' >&2
else
  ok "every variable the compose file reads has a value or a default"
fi

nfs_base="$(grep -c 'type: nfs' "$WORK/base.yml" || true)"
if [ "$nfs_base" -gt 0 ]; then
  ok "$MEDIA defines $nfs_base NFS volumes"
else
  bad "$MEDIA defines no NFS volume, so the override has nothing to replace"
fi

services="$(cd "$WORK" && docker compose --env-file stack.env -f "$MEDIA" config --services 2>/dev/null | grep -c . || true)"
ok "$MEDIA defines $services services"

if grep -q 'network_mode: service:gluetun' "$WORK/base.yml"; then
  ok "qBittorrent shares the gluetun network namespace"
else
  bad "no service uses network_mode: service:gluetun"
fi

# ---------------------------------------------------------------- media stack, non-NFS override
if render merged stack.env -f "$MEDIA" -f "$OVERRIDE"; then
  ok "$MEDIA renders with $OVERRIDE"
else
  bad "$MEDIA with $OVERRIDE does not render"
  sed 's/^/      /' "$WORK/merged.err" >&2
fi

if grep -qE 'type: nfs|addr=' "$WORK/merged.yml"; then
  bad "the override leaves NFS settings in the rendered file"
  grep -nE 'type: nfs|addr=' "$WORK/merged.yml" | sed 's/^/      /' >&2
else
  ok "the override removes every NFS volume and NFS option"
fi

nonas_ok=0
if render nonas stack.nonas.env -f "$MEDIA" -f "$OVERRIDE"; then
  other_warnings="$(grep -v 'NAS_ADDR' "$WORK/nonas.err" || true)"
  if [ -z "$other_warnings" ] && ! grep -qE 'type: nfs|addr=' "$WORK/nonas.yml"; then
    nonas_ok=1
  fi
fi
if [ "$nonas_ok" -eq 1 ]; then
  ok "the override works without NAS_ADDR, and compose only warns about that variable"
else
  bad "the override needs more than NAS_ADDR when you have no NAS"
  sed 's/^/      /' "$WORK/nonas.err" >&2
fi

latest="$(grep -E '^[[:space:]]+image: .*:latest$' "$WORK/base.yml" | sed -E 's/^[[:space:]]+image: //' | sort | tr '\n' ' ' || true)"
if [ -n "$latest" ]; then
  note "images on the latest tag, so an update can change them without a file edit: $latest"
fi

# ---------------------------------------------------------------- Nginx Proxy Manager
if (cd "$WORK" && NPM_NODE=validate-node APPDATA_DIR=/validate docker stack config -c "$NPM") \
  >"$WORK/npm-stack.yml" 2>"$WORK/npm-stack.err"; then
  ok "$NPM is a valid Swarm stack file"
  if grep -q 'node.hostname == validate-node' "$WORK/npm-stack.yml"; then
    ok "NPM_NODE sets the placement constraint"
  else
    bad "NPM_NODE does not reach the placement constraint in $NPM"
  fi
  if grep -q 'source: /validate/nginxproxymanager/data' "$WORK/npm-stack.yml"; then
    ok "APPDATA_DIR sets the NPM data directory"
  else
    bad "APPDATA_DIR does not reach the NPM data volume in $NPM"
  fi
else
  bad "$NPM is not a valid Swarm stack file"
  sed 's/^/      /' "$WORK/npm-stack.err" >&2
fi

if (cd "$WORK" && docker compose -f "$NPM" config --quiet) 2>"$WORK/npm-compose.err"; then
  ok "$NPM is valid for plain docker compose"
else
  bad "$NPM is not valid for plain docker compose"
  sed 's/^/      /' "$WORK/npm-compose.err" >&2
fi

# ---------------------------------------------------------------- scan for private-looking values
# Prints file and line number only, so a hit never copies a secret into a log.
scan() {
  local label=$1
  shift
  local hits
  hits="$(cd "$ROOT" && grep -rInE --exclude-dir=.git --exclude-dir=node_modules \
    --exclude=stack.env --exclude=.env --exclude=validate.sh "$@" . | cut -d: -f1,2 || true)"
  if [ -n "$hits" ]; then
    bad "$label"
    printf '%s\n' "$hits" | sed 's/^/      /' >&2
  else
    ok "no $label"
  fi
}

octet='[0-9]{1,3}'
scan "private IPv4 address in an RFC 1918 range" \
  -e "(^|[^0-9.])(10\\.$octet\\.$octet\\.$octet|192\\.168\\.$octet\\.$octet|172\\.(1[6-9]|2[0-9]|3[01])\\.$octet\\.$octet)([^0-9]|$)"
scan "home directory or user profile path" \
  -e '(/home/|/Users/)[A-Za-z_][A-Za-z0-9_.-]*/' -e '[A-Za-z]:[\\]Users[\\]'
scan "private key or token" \
  -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' -e 'ghp_[A-Za-z0-9]{36}' -e 'github_pat_[A-Za-z0-9_]{20,}' -e 'AKIA[0-9A-Z]{16}'

# Real values in an example file. A placeholder starts with your_.
real_values="$(cd "$ROOT" && grep -rInE --include='*.env' --include='*.env.*' --include='*.example' \
  --exclude-dir=.git --exclude=stack.env --exclude=.env \
  -e '^[[:space:]]*(OPENVPN_USER|OPENVPN_PASSWORD|[A-Z_]*API_KEY)=[^[:space:]]' . |
  grep -vE '=your_' | cut -d: -f1,2 || true)"
if [ -n "$real_values" ]; then
  bad "credential value that does not start with your_ in an example file"
  printf '%s\n' "$real_values" | sed 's/^/      /' >&2
else
  ok "no real credential value in an example file"
fi

tracked=""
if (cd "$ROOT" && git rev-parse --is-inside-work-tree >/dev/null 2>&1); then
  tracked="$(cd "$ROOT" && git ls-files | grep -E '(^|/)(stack\.env|\.env)$' || true)"
fi
if [ -n "$tracked" ]; then
  bad "git tracks an environment file"
  printf '%s\n' "$tracked" | sed 's/^/      /' >&2
else
  ok "git tracks no stack.env or .env file"
fi

if [ -n "${DENYLIST_FILE:-}" ]; then
  if [ ! -r "$DENYLIST_FILE" ]; then
    bad "DENYLIST_FILE is not readable: $DENYLIST_FILE"
  else
    patterns="$WORK/denylist.txt"
    grep -vE '^[[:space:]]*(#|$)' "$DENYLIST_FILE" >"$patterns" || true
    if [ -s "$patterns" ]; then
      hits="$(cd "$ROOT" && grep -rIinE --exclude-dir=.git --exclude-dir=node_modules \
        --exclude=stack.env --exclude=.env --exclude=validate.sh -f "$patterns" . |
        cut -d: -f1,2 || true)"
      if [ -n "$hits" ]; then
        bad "match for a pattern in DENYLIST_FILE"
        printf '%s\n' "$hits" | sed 's/^/      /' >&2
      else
        ok "no match for the patterns in DENYLIST_FILE"
      fi
    else
      note "DENYLIST_FILE holds no patterns"
    fi
  fi
fi

echo "validate: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
