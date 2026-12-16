#!/usr/bin/env bash
# Packs the backend's release and the Tauri shell into the payload that the Linux `shipshit`
# embeds (`SHIPSHIT_PAYLOAD`, with `--features embedded`) and unpacks on first run, and prints
# the payload's path.
#
#   packaging/payload.sh <release-dir> <shell-binary> <out-file>   -> <out-file> (a .tar.gz)
#
# <release-dir> is `backend/_build/prod/rel/shipshit`. The payload holds it as `release/` and the
# shell as `shipshit-shell`, which is what `crates/shipshit/src/payload.rs` expects.
set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "usage: $0 <release-dir> <shell-binary> <out-file>" >&2
    exit 2
fi
release=$1 shell=$2 out=$3

[[ -x $release/bin/shipshit ]] || { echo "no backend release at $release (no bin/shipshit)" >&2; exit 1; }
[[ -x $shell ]] || { echo "no shell at $shell" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R "$release" "$work/release"
install -m 755 "$shell" "$work/shipshit-shell"

mkdir -p "$(dirname "$out")"
out=$(cd "$(dirname "$out")" && pwd)/$(basename "$out")
tar -C "$work" -czf "$out" release shipshit-shell
echo "$out"
