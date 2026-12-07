#!/bin/sh
# Runs Beeper Server and the self-hosted bridges listed in $BRIDGES (e.g. "sh-whatsapp sh-telegram"),
# restarting each one when it exits. Bridges wait until `bbctl login` has been done once.
# Also serves beeper-mcp (MCP with Beeper events, JSON API and web UI) on $BEEPER_MCP_PORT, but only
# when $BEEPER_MCP_API_KEY is set: beeper-mcp itself refuses to start without it.
#
# This script starts as root only to make /data belong to the unprivileged user (10001) and then
# re-executes itself as that user: the server, the bridges and beeper-mcp never run as root.
set -u

uid=10001
gid=10001
if [ "$(id -u)" = 0 ]; then
  if [ "$(stat -c %u /data 2>/dev/null || echo 0)" != "$uid" ]; then
    echo "[start] /data is not owned by ${uid}:${gid}: fixing ownership (one-time migration of an existing volume)" >&2
    chown -R "$uid:$gid" /data || {
      echo "[start] could not chown /data; on the host run: chown -R ${uid}:${gid} <the volume>" >&2
      exit 1
    }
  fi
  exec setpriv --reuid "$uid" --regid "$gid" --init-groups "$0" "$@"
fi

mkdir -p /data/server /data/cache

supervise() {   # supervise <name> <command...>: run forever, backoff 2 s → 60 s, reset after a minute up
  name=$1; shift; delay=2
  while :; do
    started=$(date +%s)
    "$@"
    code=$?
    [ $(( $(date +%s) - started )) -gt 60 ] && delay=2
    echo "[$name] exited with $code; restarting in ${delay}s" >&2
    sleep "$delay"
    [ "$delay" -lt 60 ] && delay=$((delay * 2))
  done
}

supervise server beeper-server --host=0.0.0.0 --port=23373 --data-dir=/data/server &

for bridge in ${BRIDGES:-}; do
  (
    until [ -s /data/.config/bbctl/config.json ]; do
      echo "[$bridge] waiting for bbctl to be signed in: run 'beeper-setup bridges <email>' or sign in from the web UI" >&2
      sleep 60
    done
    supervise "$bridge" bbctl run "$bridge"
  ) &
done

# beeper-mcp serve: one process for the MCP (/v1/mcp, Bearer), the API (/api) and the web UI (/).
# Setup (Beeper login, verify, link accounts, WhatsApp pairing, bbctl login) is in the UI; the
# beeper-setup command still works for a terminal. Keys and tokens only travel in the environment of
# this subshell, never in a command line (/proc/<pid>/cmdline).
if [ -n "${BEEPER_MCP_API_KEY:-}" ]; then
  mcp_port=${BEEPER_MCP_PORT:-8000}
  mcp_host=${BEEPER_MCP_HOST:-0.0.0.0}
  # Default token file: the Beeper CLI's most recent target (`beeper setup` writes one per login and a new
  # login revokes the previous token, so an older target such as desktop.json can hold a dead token).
  if [ -z "${BEEPER_TOKEN_FILE:-}" ]; then
    BEEPER_TOKEN_FILE=$(ls -t /data/.beeper/targets/*.json 2>/dev/null | head -1)
    BEEPER_TOKEN_FILE=${BEEPER_TOKEN_FILE:-/data/.beeper/targets/desktop.json}
  fi
  token_source=${BEEPER_ACCESS_TOKEN:+BEEPER_ACCESS_TOKEN}
  token_source=${token_source:-$BEEPER_TOKEN_FILE}
  echo "[mcp] beeper-mcp on port ${mcp_port}: MCP /v1/mcp, API /api" >&2
  echo "[mcp] token source: ${token_source}" >&2
  # UI state, as beeper-mcp will decide it: a password always enables it; without one it is only open
  # on a loopback bind or with BEEPER_UI_OPEN=1. In the container the bind is 0.0.0.0, so no password
  # means no UI and /api stays Bearer-only.
  case "$mcp_host" in
    127.0.0.1|localhost|::1|"[::1]") mcp_loopback=1 ;;
    *) mcp_loopback=0 ;;
  esac
  if [ "${BEEPER_UI:-1}" = 0 ]; then
    echo "[mcp] web UI: off (BEEPER_UI=0)" >&2
  elif [ -n "${BEEPER_UI_PASSWORD:-}" ]; then
    echo "[mcp] web UI: on, password login" >&2
  elif [ "${BEEPER_UI_OPEN:-0}" = 1 ]; then
    echo "[mcp] web UI: OPEN (BEEPER_UI_OPEN=1): keep port ${mcp_port} private" >&2
  elif [ "$mcp_loopback" = 1 ]; then
    echo "[mcp] web UI: open on the loopback bind (no BEEPER_UI_PASSWORD)" >&2
  else
    echo "[mcp] web UI: off (no BEEPER_UI_PASSWORD; set one, or BEEPER_UI_OPEN=1 on a private port)" >&2
  fi
  (
    BEEPER_MCP_HOST=$mcp_host
    BEEPER_MCP_PORT=$mcp_port
    BEEPER_URL=${BEEPER_URL:-http://127.0.0.1:23373}
    BEEPER_MCP_READONLY=${BEEPER_MCP_READONLY:-0}
    BBCTL_BIN=${BBCTL_BIN:-$(command -v bbctl || echo /usr/local/bin/bbctl)}
    export BEEPER_MCP_HOST BEEPER_MCP_PORT BEEPER_URL BEEPER_TOKEN_FILE BEEPER_MCP_READONLY BBCTL_BIN
    [ -z "${BEEPER_MCP_UPLOAD_DIR:-}" ] || export BEEPER_MCP_UPLOAD_DIR
    [ -z "${BEEPER_MCP_MAX_UPLOAD_BYTES:-}" ] || export BEEPER_MCP_MAX_UPLOAD_BYTES
    [ -z "${BEEPER_MCP_MAX_REPLAY_MS:-}" ] || export BEEPER_MCP_MAX_REPLAY_MS
    [ -z "${BEEPER_UI_OPEN:-}" ] || export BEEPER_UI_OPEN
    [ -z "${BEEPER_MCP_ALLOWED_HOSTS:-}" ] || export BEEPER_MCP_ALLOWED_HOSTS
    [ -z "${BEEPER_TRUST_PROXY:-}" ] || export BEEPER_TRUST_PROXY
    [ -z "${BEEPER_MCP_SETUP:-}" ] || export BEEPER_MCP_SETUP
    supervise mcp beeper-mcp serve
  ) &
else
  echo "[mcp] BEEPER_MCP_API_KEY is not set: beeper-mcp not started (it is never served without auth)" >&2
fi

wait
