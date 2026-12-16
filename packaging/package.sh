#!/usr/bin/env bash
# Packages a built `shipshit` binary into a release asset, and prints the asset's path.
#
#   packaging/package.sh linux <binary> <asset-stem> <out-dir>
#       -> <asset-stem>.tar.gz, holding the one binary: the backend and the shell are embedded in it
#          (packaging/payload.sh, `--features embedded`)
#   packaging/package.sh macos <binary> <asset-stem> <out-dir> <release-dir> <shell-binary>
#       -> <asset-stem>.zip (Shipshit.app), with the backend's release in Contents/Resources/backend
#          and the shell beside the binary
#
# Runs `<binary> --version` first, as the smoke test, and takes the bundle version from it.
# The release workflow calls this; run it locally to check an asset by hand.
set -euo pipefail

usage="usage: $0 linux <binary> <asset-stem> <out-dir> | $0 macos <binary> <asset-stem> <out-dir> <release-dir> <shell-binary>"
if [[ ${1:-} == linux && $# -eq 4 ]] || [[ ${1:-} == macos && $# -eq 6 ]]; then
    :
elif [[ ${1:-} == linux || ${1:-} == macos ]]; then
    echo "$usage" >&2
    exit 2
else
    echo "unknown platform: ${1:-}; $usage" >&2
    exit 2
fi
platform=$1 binary=$2 stem=$3 out=$4 backend=${5:-} shell=${6:-}
root=$(cd "$(dirname "$0")/.." && pwd)

version_line=$("$binary" --version)
echo "$version_line" >&2
version=${version_line#shipshit }

mkdir -p "$out"
out=$(cd "$out" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

case $platform in
linux)
    dir="$work/$stem"
    mkdir -p "$dir"
    install -m 755 "$binary" "$dir/shipshit"
    install -m 644 "$root/packaging/linux/shipshit.desktop" "$root/README.md" \
        "$root/LICENSE-MIT" "$dir/"
    # The `hicolor` theme's layout, so install.sh copies the tree as it is.
    mkdir -p "$dir/icons"
    cp -R "$root/packaging/icons/hicolor" "$dir/icons/"
    asset="$out/$stem.tar.gz"
    tar -C "$work" -czf "$asset" "$stem"
    ;;
macos)
    app="$work/Shipshit.app/Contents"
    mkdir -p "$app/MacOS" "$app/Resources"
    [[ -x $backend/bin/shipshit ]] || { echo "no backend release at $backend (no bin/shipshit)" >&2; exit 1; }
    install -m 755 "$binary" "$app/MacOS/shipshit"
    # The shell sits beside the binary, where `shipshit app` looks; the release is in Resources.
    install -m 755 "$shell" "$app/MacOS/shipshit-shell"
    cp -R "$backend" "$app/Resources/backend"
    sed "s/@VERSION@/$version/g" "$root/packaging/macos/Info.plist" >"$app/Info.plist"
    install -m 644 "$root/LICENSE-MIT" "$root/packaging/icons/shipshit.icns" "$app/Resources/"
    # Ad-hoc signature (no Developer ID): seals the bundle so Gatekeeper sees one consistent app.
    # The shell is signed first: a second executable in Contents/MacOS is nested code, which the
    # bundle's seal needs signed (an Intel build isn't signed by the linker).
    if command -v codesign >/dev/null; then
        codesign --force --sign - "$app/MacOS/shipshit-shell"
        codesign --force --sign - "$work/Shipshit.app"
        codesign --verify --strict "$work/Shipshit.app"
    fi
    asset="$out/$stem.zip"
    rm -f "$asset"
    if command -v ditto >/dev/null; then
        ditto -c -k --keepParent "$work/Shipshit.app" "$asset"
    else
        (cd "$work" && zip -qry "$asset" Shipshit.app)
    fi
    ;;
*)
    echo "unknown platform: $platform" >&2
    exit 2
    ;;
esac

echo "$asset"
