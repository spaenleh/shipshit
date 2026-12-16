#!/usr/bin/env bash
# Starts the built release (no mix) against a throwaway state directory and checks what a user
# relies on: it serves on loopback only, creates and migrates its database privately, starts
# again, answers no page to anyone but the Window (a start without the shell's token serves
# none), serves the CLI's socket, and leaves no crash dump behind when it fails to start.
#
# Usage: test/release_smoke.sh [path to the release, default _build/prod/rel/shipshit]
set -euo pipefail

release="${1:-$(cd "$(dirname "$0")/.." && pwd)/_build/prod/rel/shipshit}"
bin="$release/bin/shipshit"
[ -x "$bin" ] || { echo "no release at $release; run MIX_ENV=prod mix release first" >&2; exit 1; }

# A short directory: a socket path may be about 100 bytes at most.
work="$(mktemp -d /tmp/shsmoke.XXXXXX)"
state="$work/state"
port="${SHIPSHIT_PORT:-$((20000 + RANDOM % 20000))}"
pid=""

# The release gets a clean environment: nothing a server-style deployment would need. A plain
# command, not a function, so that `$!` is the process that becomes the BEAM.
run_env=(env -u SECRET_KEY_BASE -u DATABASE_PATH -u PHX_HOST -u PHX_SERVER -u PORT
  -u XDG_STATE_HOME -u XDG_RUNTIME_DIR -u RELEASE_NODE -u RELEASE_COOKIE -u SHIPSHIT_RUNTIME_DIR
  SHIPSHIT_STATE_DIR="$state" SHIPSHIT_PORT="$port" RELEASE_TMP="$work/tmp")

cleanup() {
  if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; fi
  rm -rf "$work"
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

# Polls until the command succeeds, or fails with `message` after 60 seconds. No bare sleeps to
# synchronise.
wait_until() {
  local message="$1" deadline=$((SECONDS + 60))
  shift
  until "$@"; do
    [ "$SECONDS" -lt "$deadline" ] || fail "$message"
    sleep 0.2
  done
}

# Any HTTP answer will do: the pages answer 401 to everyone but the Window.
answers() { curl --silent --output /dev/null --max-time 2 "http://127.0.0.1:$port/"; }
status_of() { curl --silent --output /dev/null --max-time 2 --write-out '%{http_code}' "http://127.0.0.1:$port$1"; }
exited() { ! kill -0 "$1" 2>/dev/null; }
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

# One request on the CLI's socket, answered with one line.
ask_socket() {
  python3 - "$state/shipshit.sock" "$1" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(5)
s.connect(sys.argv[1])
s.sendall((sys.argv[2] + "\n").encode())
print(s.makefile().readline(), end="")
PY
}

# Set to `SHIPSHIT_TOKEN=...` for a start as the shell does it (a headless start has none).
token_env=()

start_server() {
  "${run_env[@]}" ${token_env[@]+"${token_env[@]}"} "$bin" start >"$work/server.log" 2>&1 &
  pid=$!
  wait_until "no answer on port $port" answers
}

stop_server() {
  # `bin/shipshit stop` needs Erlang distribution, which the release leaves off (rel/env.sh.eex).
  kill -TERM "$pid" 2>/dev/null || true
  wait_until "the release did not stop" exited "$pid"
  pid=""
}

mkdir -p "$work/tmp"

start_server
[ -s "$state/shipshit.db" ] || fail "no database at $state/shipshit.db"
[ -s "$state/install-secret" ] || fail "no install secret in $state"
[ "$(mode_of "$state/shipshit.db")" = 600 ] || fail "the database is readable by others"
[ "$(mode_of "$state/install-secret")" = 600 ] || fail "the install secret is readable by others"
secret="$(cat "$state/install-secret")"

# Started without the shell's token, the release serves no page to anyone: a prod release is
# never open on loopback, whatever the way it was started.
[ "$(status_of /)" = 401 ] || fail "a release started without a token served its page: $(status_of /)"

# The CLI's socket answers, in the protocol it documents, with a reply about what is missing.
[ -S "$state/shipshit.sock" ] || fail "no socket at $state/shipshit.sock"
reply="$(ask_socket '{"v":1,"op":"map"}')"
case "$reply" in
  *'"code":"no_group"'*) ;;
  *) fail "the socket answered $reply" ;;
esac
case "$(ask_socket '{"v":99,"op":"map"}')" in
  *'"code":"version"'*) ;;
  *) fail "the socket didn't refuse another protocol version" ;;
esac

# Not reachable on a non-loopback address. Skipped when the machine has none.
other=""
if command -v ip >/dev/null; then
  other="$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n1)" || true
elif command -v ipconfig >/dev/null; then
  other="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
fi
if [ -n "$other" ]; then
  if curl --silent --output /dev/null --max-time 3 "http://$other:$port/"; then
    fail "the server answers on $other, which is not loopback"
  fi
else
  echo "note: no non-loopback address found, skipped the reachability check" >&2
fi

# The release listens on loopback and nothing else: no Erlang distribution on any interface.
listeners=""
if command -v lsof >/dev/null; then
  listeners="$(lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn 2>/dev/null | grep '^n' || true)"
elif command -v ss >/dev/null; then
  listeners="$(ss -H -ltnp | grep "pid=$pid," | awk '{print "n" $4}' || true)"
fi
if command -v lsof >/dev/null || command -v ss >/dev/null; then
  [ "$listeners" = "n127.0.0.1:$port" ] || fail "expected to listen on 127.0.0.1:$port only, got: $listeners"
else
  echo "note: no lsof or ss, skipped the listening-sockets check" >&2
fi

# A second backend on the same state directory refuses to start while the first runs.
if "${run_env[@]}" SHIPSHIT_PORT="$((port + 1))" "$bin" start >"$work/second.log" 2>&1; then
  fail "a second backend started on the same state directory"
fi

stop_server
[ ! -e "$state/shipshit.sock" ] || fail "the socket file was left behind"
[ ! -e "$state/shipshit.lock" ] || fail "the state lock was left behind"

# A second start with nothing to migrate answers again, with the same install secret. This one is
# started as the shell does, with a token: the Window's address trades it for a cookie, and a
# request without either is still refused.
token_env=(SHIPSHIT_TOKEN=smoke-launch-token)
start_server
[ "$(cat "$state/install-secret")" = "$secret" ] || fail "the install secret changed between starts"
[ "$(status_of "/?token=smoke-launch-token")" = 302 ] || fail "the Window's address wasn't accepted"
[ "$(status_of /)" = 401 ] || fail "a request without the token or its cookie wasn't refused"
[ "$(status_of "/?token=guess")" = 401 ] || fail "a wrong token wasn't refused"
stop_server
token_env=()

# A start that fails (the state directory is a file) leaves no crash dump in the working
# directory.
mkdir "$work/cwd"
: >"$work/not-a-directory"
(cd "$work/cwd" && "${run_env[@]}" SHIPSHIT_STATE_DIR="$work/not-a-directory" "$bin" start >"$work/failed.log" 2>&1) &
pid=$!
wait_until "the release with a broken state directory kept running" exited "$pid"
pid=""
[ ! -e "$work/cwd/erl_crash.dump" ] || fail "a failed start left erl_crash.dump in the working directory"

echo "release smoke test passed"
