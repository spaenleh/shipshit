#!/usr/bin/env bash
# Starts a packaged release asset as a user would get it and checks that it works: a CLI call
# starts the app headless with no backend named in the environment, migrates its database in a
# fresh state directory, and answers the commands. This is what proves the SQLite native library
# in a packaged build, on each target.
#
#   packaging/smoke_test.sh linux <asset.tar.gz>
#   packaging/smoke_test.sh macos <asset.zip>
#
# Needs only what the asset needs. Never touches the real `HOME`, state or runtime directories.
set -euo pipefail

if [[ $# -ne 2 ]] || [[ $1 != linux && $1 != macos ]]; then
    echo "usage: $0 linux|macos <asset>" >&2
    exit 2
fi
platform=$1 asset=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")

# Under /tmp, not TMPDIR (long on macOS): a unix socket's path is limited to about 104 bytes.
work=$(mktemp -d /tmp/shipshit-smoke.XXXXXX)
app_pid=""
cleanup() {
    if [[ -n $app_pid ]]; then kill "$app_pid" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# Polls until the command succeeds, or fails with `message` after 90 seconds (a first start unpacks
# and migrates). No bare sleeps to synchronise.
wait_until() {
    local message=$1 deadline=$((SECONDS + 90))
    shift
    until "$@"; do
        [[ $SECONDS -lt $deadline ]] || fail "$message"
        sleep 0.2
    done
}

mkdir -p "$work/pkg" "$work/home" "$work/state"
case $platform in
linux)
    tar -xzf "$asset" -C "$work/pkg"
    bin=$(echo "$work"/pkg/shipshit-*/shipshit)
    ;;
macos)
    ditto -x -k "$asset" "$work/pkg"
    bin="$work/pkg/Shipshit.app/Contents/MacOS/shipshit"
    ;;
esac
[[ -x $bin ]] || fail "no shipshit binary in the asset"
"$bin" --version

# No backend is named: the app must find the one that ships with it. Headless, so no Window opens.
unset SHIPSHIT_BACKEND SHIPSHIT_SHELL SHIPSHIT_NO_LAUNCH SHIPSHIT_RUNTIME_DIR
export HOME="$work/home" SHIPSHIT_STATE_DIR="$work/state" SHIPSHIT_HEADLESS=1

# The first call launches the app; with no group watched, it says so, and that is an answer.
if "$bin" map >"$work/map.out" 2>"$work/map.err"; then fail "map succeeded with no group watched"; fi
grep -q "no group is watched yet" "$work/map.err" || fail "map said: $(cat "$work/map.err")"
app_pid=$(cat "$work/state/shipshit.lock") || fail "the app left no state lock (see $work/state/app.log)"

[[ -s $work/state/shipshit.db ]] || fail "the app made no database in the state directory"
if [[ $platform == linux ]]; then
    unpacked=$(echo "$work"/state/backend/*/release/bin/shipshit)
    [[ -x $unpacked ]] || fail "the backend wasn't unpacked under the state directory"
fi

# The same app answers the next calls: the group is chosen, and the map is empty but well formed.
"$bin" watch git.example.test team/invest --no-refresh >"$work/watch.out" || fail "watch failed"
grep -q "Watching team/invest on git.example.test" "$work/watch.out" || fail "watch said: $(cat "$work/watch.out")"
"$bin" map --json >"$work/map.json" || fail "map --json failed"
grep -q '"dependencies": \[\]' "$work/map.json" || fail "map --json said: $(cat "$work/map.json")"
guide=$("$bin" agent-help)
[[ $guide == *"shipshit first"* ]] || fail "agent-help printed no guide"

kill "$app_pid"
wait_until "the app didn't stop" bash -c "! kill -0 $app_pid 2>/dev/null"
app_pid=""

echo "smoke test passed: $platform"
