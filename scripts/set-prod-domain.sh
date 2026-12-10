#!/usr/bin/env bash
#
# Point the on-prem production stack at its public hostname — in one step.
#
#   ./scripts/set-prod-domain.sh sekar.example.go.id
#
# Single-host layout: web, API (/api/) and WebSocket (/socket.io/) are all
# served from https://<host> by infra/nginx.conf; the public user manual is on
# docs.<host>. This rewrites every value that embeds the hostname:
#
#   .env.production              CORS_ORIGIN            = https://<host>
#   apps/web/.env.production     NEXT_PUBLIC_API_URL    = https://<host>
#                                NEXT_PUBLIC_WS_URL     = wss://<host>
#   apps/mobile/.env.production  API_BASE_URL           = https://<host>
#   infra/nginx.conf             server_name            = <host> / docs.<host>
#
# The env values are re-encrypted with dotenvx (encrypting needs only the
# public key already in each file — no private key required). Review with
# `git diff`, then commit. Rebuild web + mobile afterwards: their URLs are
# baked in at build time.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"

HOST="${1:-}"
if [[ -z "$HOST" ]]; then
  print_error "Usage: $0 <hostname>   e.g. $0 sekar.example.go.id"
  exit 1
fi
# Hostname only: lowercase labels, no scheme, path, port or trailing dot.
if ! [[ "$HOST" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$ ]]; then
  print_error "'$HOST' is not a bare hostname (no https://, no path, no port, lowercase)."
  exit 1
fi

DOTENVX="$ROOT/apps/be/node_modules/.bin/dotenvx"
if [[ ! -x "$DOTENVX" ]]; then
  print_error "dotenvx not found at $DOTENVX — run 'npm install' in apps/be first."
  exit 1
fi
require_cmd perl

set_env() { # <file> <key> <value>
  "$DOTENVX" set "$2" "$3" -f "$ROOT/$1" >/dev/null
  print_success "$1  $2=$3"
}

set_env .env.production             CORS_ORIGIN         "https://$HOST"
set_env apps/web/.env.production    NEXT_PUBLIC_API_URL "https://$HOST"
set_env apps/web/.env.production    NEXT_PUBLIC_WS_URL  "wss://$HOST"
set_env apps/mobile/.env.production API_BASE_URL        "https://$HOST"

# nginx: "server_name A docs.A;" / "server_name A;" / "server_name docs.A;"
H="$HOST" perl -pi -e '
  s/server_name (?!docs\.)[^ ;]+ docs\.[^ ;]+;/server_name $ENV{H} docs.$ENV{H};/;
  s/server_name (?!docs\.)[^ ;]+;/server_name $ENV{H};/;
  s/server_name docs\.[^ ;]+;/server_name docs.$ENV{H};/;
' "$ROOT/infra/nginx.conf"
print_success "infra/nginx.conf  server_name -> $HOST, docs.$HOST"

print_info "Next: git diff, commit, then put the TLS cert for $HOST + docs.$HOST in infra/certs/"
print_info "(fullchain.pem + privkey.pem) and rebuild web + mobile (URLs are baked in at build time)."
