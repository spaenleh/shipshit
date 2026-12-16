#!/usr/bin/env bash
# Seam D: `install.sh` run as a process, against a `file://` fixture of release assets, into a
# throwaway `HOME`, with a fake `uname` on `PATH` to pick the platform. Asserts on exit codes, output
# and the files left under `HOME`. Never touches the network or the real `HOME`.
#
# Also exercises `packaging/package.sh` as a process (the `package_*` tests), asserting on the
# contents of the assets it makes.
#
#   packaging/install_test.sh            runs every test
#   packaging/install_test.sh <name>…    runs the named tests
#
# The releases hold stand-in binaries, except in `installs_a_real_build`, which packages the binary
# at `SHIPSHIT_BINARY` (and is skipped without it).
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

failures=0

# Fails the running test. Each test runs in its own subshell, so this ends only that test.
fail() {
    echo "    $*" >&2
    exit 1
}

# Writes a stand-in `shipshit` binary that reports `version`.
fake_binary() {
    local path=$1 version=$2
    mkdir -p "$(dirname "$path")"
    printf '#!/bin/sh\necho "shipshit %s"\n' "$version" >"$path"
    chmod 755 "$path"
}

# Publishes release `tag` (all three assets and `SHA256SUMS`) into the fixture at `$releases`, laid
# out as GitHub serves it: `download/<tag>/<asset>`, and `latest/download/<asset>` when the second
# argument is `latest`. The assets hold a stand-in binary, or a copy of the binary at `$3`.
publish() {
    local tag=$1 latest=${2:-} binary=${3:-}
    local version=${tag#v}
    local dir="$releases/download/$tag" build="$work/build/$tag"
    mkdir -p "$dir" "$build/bin"

    if [[ -n $binary ]]; then
        install -m 755 "$binary" "$build/bin/shipshit"
    else
        fake_binary "$build/bin/shipshit" "$version"
    fi
    "$root/packaging/package.sh" linux "$build/bin/shipshit" "shipshit-$tag-x86_64-unknown-linux-gnu" "$dir" \
        >/dev/null 2>&1
    for target in aarch64-apple-darwin x86_64-apple-darwin; do
        "$root/packaging/package.sh" macos "$build/bin/shipshit" "shipshit-$tag-$target" "$dir" \
            "$work/backend-release" "$work/shipshit-shell" >/dev/null 2>&1
    done
    (cd "$dir" && sha256 shipshit-* >SHA256SUMS)

    if [[ $latest == latest ]]; then
        rm -rf "$releases/latest"
        mkdir -p "$releases/latest"
        cp -R "$dir" "$releases/latest/download"
    fi
}

# Writes a stand-in backend release (`$work/backend-release`) and shell (`$work/shipshit-shell`),
# each printing what it is, for the assets that hold them.
fake_backend_and_shell() {
    mkdir -p "$work/backend-release/bin"
    printf '#!/bin/sh\necho backend\n' >"$work/backend-release/bin/shipshit"
    printf '#!/bin/sh\necho shell\n' >"$work/shipshit-shell"
    chmod 755 "$work/backend-release/bin/shipshit" "$work/shipshit-shell"
}

sha256() {
    if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

# Puts a fake `uname` first on `PATH` that reports `os` for `-s` and `arch` for `-m`.
fake_platform() {
    local os=$1 arch=$2
    mkdir -p "$work/fakebin"
    cat >"$work/fakebin/uname" <<EOF
#!/bin/sh
case \$1 in -s) echo $os ;; -m) echo $arch ;; *) echo $os ;; esac
EOF
    chmod 755 "$work/fakebin/uname"
}

# The repository the workspace names, which `install.sh` reads when it runs from a checkout.
workspace_repository() {
    sed -n 's/^repository = "\(.*\)"$/\1/p' "$root/Cargo.toml" | head -n1
}

# Runs `install.sh` with the test environment plus any `VAR=value` arguments. Leaves its exit code in
# `status` and its combined output in `output`. Runs it with `/bin/bash`, as `curl | bash` mostly
# does: on macOS that is bash 3.2.
run_install() {
    set +e
    output=$(env -u XDG_DATA_HOME HOME="$home" PATH="$work/fakebin:$PATH" SHIPSHIT_RELEASES_URL="file://$releases" "$@" \
        /bin/bash "$root/install.sh" 2>&1)
    status=$?
    set -e
}

test_installs_a_pinned_version_on_linux() {
    fake_platform Linux x86_64
    publish v1.2.3

    run_install SHIPSHIT_VERSION=v1.2.3

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    [[ $("$home/.local/bin/shipshit" --version) == "shipshit 1.2.3" ]] || fail "wrong binary installed"
    [[ -f $home/.local/share/applications/shipshit.desktop ]] || fail "no launcher entry"
    [[ $output == *"shipshit 1.2.3"* ]] || fail "doesn't report the installed version: $output"
}

test_installs_the_latest_stable_release_by_default() {
    fake_platform Linux x86_64
    publish v1.2.3 latest
    publish v1.3.0-rc.1

    run_install

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    [[ $("$home/.local/bin/shipshit" --version) == "shipshit 1.2.3" ]] || fail "didn't install the latest stable"
}

test_installs_a_pinned_pre_release() {
    fake_platform Linux x86_64
    publish v1.2.3 latest
    publish v1.3.0-rc.1

    run_install SHIPSHIT_VERSION=v1.3.0-rc.1

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    [[ $("$home/.local/bin/shipshit" --version) == "shipshit 1.3.0-rc.1" ]] || fail "didn't install the pre-release"
}

test_refuses_an_asset_whose_hash_doesnt_match() {
    fake_platform Linux x86_64
    publish v1.2.3
    echo tampered >>"$releases/download/v1.2.3/shipshit-v1.2.3-x86_64-unknown-linux-gnu.tar.gz"

    run_install SHIPSHIT_VERSION=v1.2.3

    [[ $status -ne 0 ]] || fail "install succeeded with a tampered asset"
    [[ $output == *"SHA256SUMS"* ]] || fail "doesn't say the checksum failed: $output"
    [[ ! -e $home/.local ]] || fail "installed something: $(find "$home/.local")"
}

test_an_unsupported_platform_is_refused_with_the_releases_page() {
    fake_platform Linux aarch64
    publish v1.2.3 latest

    run_install

    [[ $status -ne 0 ]] || fail "install succeeded on Linux aarch64"
    [[ $output == *"$(workspace_repository)/releases"* ]] || fail "no Releases page: $output"
    [[ ! -e $home/.local ]] || fail "installed something: $(find "$home/.local")"
}

# Checks a macOS install of `version` into `home`: the bundle, and the symlink into it.
assert_macos_install() {
    local version=$1
    local app="$home/Applications/Shipshit.app" link="$home/.local/bin/shipshit"
    [[ -x $app/Contents/MacOS/shipshit ]] || fail "no app bundle"
    [[ -L $link ]] || fail "$link isn't a symlink"
    [[ $(readlink "$link") == "$app/Contents/MacOS/shipshit" ]] || fail "$link points at $(readlink "$link")"
    [[ $("$link" --version) == "shipshit $version" ]] || fail "wrong binary installed"
}

test_installs_the_app_and_a_symlink_on_apple_silicon() {
    fake_platform Darwin arm64
    publish v1.2.3 latest

    run_install

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    assert_macos_install 1.2.3
    [[ $output == *"shipshit 1.2.3"* ]] || fail "doesn't report the installed version: $output"
}

test_installs_the_intel_asset_on_an_intel_mac() {
    fake_platform Darwin x86_64
    publish v1.2.3 latest
    rm "$releases/download/v1.2.3/shipshit-v1.2.3-aarch64-apple-darwin.zip"

    run_install SHIPSHIT_VERSION=v1.2.3

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    assert_macos_install 1.2.3
}

test_rerunning_reports_the_replaced_and_the_installed_version() {
    fake_platform Linux x86_64
    publish v1.2.3
    publish v1.3.0 latest
    run_install SHIPSHIT_VERSION=v1.2.3

    run_install

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    [[ $output == *"replaced shipshit 1.2.3 with shipshit 1.3.0"* ]] || fail "doesn't report both versions: $output"
}

test_rerunning_on_linux_upgrades_the_install_in_place() {
    fake_platform Linux x86_64
    publish v1.2.3
    publish v1.3.0 latest
    run_install SHIPSHIT_VERSION=v1.2.3

    run_install

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    [[ $("$home/.local/bin/shipshit" --version) == "shipshit 1.3.0" ]] || fail "didn't replace the binary"
    [[ $(ls -A "$home/.local/bin") == shipshit ]] || fail "left extra files: $(ls -A "$home/.local/bin")"
}

test_rerunning_on_macos_upgrades_the_app_in_place() {
    fake_platform Darwin arm64
    publish v1.2.3
    publish v1.3.0 latest
    run_install SHIPSHIT_VERSION=v1.2.3

    run_install

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    assert_macos_install 1.3.0
    [[ $(ls -A "$home/Applications") == Shipshit.app ]] || fail "left extra bundles: $(ls -A "$home/Applications")"
}

test_prints_the_path_line_when_the_bin_dir_isnt_on_path() {
    fake_platform Linux x86_64
    publish v1.2.3 latest

    run_install

    # The line the script prints for the user to paste, unexpanded.
    # shellcheck disable=SC2016
    [[ $output == *'export PATH="$HOME/.local/bin:$PATH"'* ]] || fail "no PATH line: $output"
    [[ ! -e $home/.bashrc && ! -e $home/.zshrc && ! -e $home/.profile ]] || fail "edited a shell rc file"
}

test_prints_no_path_line_when_the_bin_dir_is_on_path() {
    fake_platform Linux x86_64
    publish v1.2.3 latest

    run_install PATH="$home/.local/bin:$work/fakebin:$PATH"

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    [[ $output != *"export PATH"* ]] || fail "printed a PATH line: $output"
    [[ $output != *"not this install"* ]] || fail "warned about another shipshit: $output"
}

test_warns_when_another_shipshit_comes_first_on_path() {
    fake_platform Darwin arm64
    publish v1.2.3 latest
    fake_binary "$work/usr-local-bin/shipshit" 0.0.1

    run_install PATH="$work/usr-local-bin:$home/.local/bin:$work/fakebin:$PATH"

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    [[ $output == *"runs $work/usr-local-bin/shipshit, not this install"* ]] || fail "no warning: $output"
}

test_explains_a_release_without_sha256sums() {
    fake_platform Linux x86_64
    publish v1.2.3
    rm "$releases/download/v1.2.3/SHA256SUMS"

    run_install SHIPSHIT_VERSION=v1.2.3

    [[ $status -ne 0 ]] || fail "install succeeded without SHA256SUMS"
    [[ $output == *"SHA256SUMS for release v1.2.3"*"SHIPSHIT_VERSION to a newer tag"* ]] || fail "unclear: $output"
    [[ ! -e $home/.local ]] || fail "installed something: $(find "$home/.local")"
}

# Checks that the data home `$1` holds the launcher entry naming the icon, and every icon size
# `packaging/` ships, byte for byte.
assert_launcher_and_icons() {
    local data=$1 icon size
    grep -qx 'Icon=shipshit' "$data/applications/shipshit.desktop" || fail "the launcher entry names no icon"
    grep -qx 'Name=Shipshit' "$data/applications/shipshit.desktop" || fail "the launcher entry isn't named Shipshit"
    for icon in "$root"/packaging/icons/hicolor/*/apps/shipshit.png; do
        size=$(basename "$(dirname "$(dirname "$icon")")")
        cmp -s "$icon" "$data/icons/hicolor/$size/apps/shipshit.png" || fail "the $size icon isn't installed"
    done
}

test_installs_the_icon_into_the_hicolor_theme_on_linux() {
    fake_platform Linux x86_64
    publish v1.2.3 latest

    run_install

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    assert_launcher_and_icons "$home/.local/share"
}

test_installs_the_launcher_entry_and_icon_under_xdg_data_home() {
    fake_platform Linux x86_64
    publish v1.2.3 latest

    run_install XDG_DATA_HOME="$home/xdg-data"

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    assert_launcher_and_icons "$home/xdg-data"
    [[ ! -e $home/.local/share ]] || fail "wrote under the default data home too"
}

test_reads_the_repository_from_the_workspace_when_run_from_a_checkout() {
    # No other source of the repository: the page the errors point to is the workspace's.
    fake_platform Linux aarch64

    run_install

    [[ $output == *"$(workspace_repository)/releases"* ]] || fail "not the workspace's repository: $output"
}

test_the_repository_can_be_named_in_the_environment() {
    fake_platform Linux aarch64

    run_install SHIPSHIT_REPOSITORY=https://github.com/acme/elsewhere

    [[ $output == *"https://github.com/acme/elsewhere/releases"* ]] || fail "not the named repository: $output"
}

test_an_install_script_outside_a_checkout_without_a_repository_says_how_to_name_one() {
    fake_platform Linux x86_64
    cp "$root/install.sh" "$work/alone.sh"

    set +e
    output=$(env -u SHIPSHIT_RELEASES_URL HOME="$home" PATH="$work/fakebin:$PATH" /bin/bash "$work/alone.sh" 2>&1)
    status=$?
    set -e

    [[ $status -ne 0 ]] || fail "install succeeded with nowhere to install from"
    [[ $output == *"set SHIPSHIT_REPOSITORY"* ]] || fail "no hint: $output"
}

test_a_release_script_has_its_repository_baked_in() {
    fake_platform Linux aarch64
    sed "s|^baked_repository=.*|baked_repository='https://github.com/acme/baked'|" "$root/install.sh" >"$work/baked.sh"

    set +e
    output=$(env HOME="$home" PATH="$work/fakebin:$PATH" /bin/bash "$work/baked.sh" 2>&1)
    set -e

    [[ $output == *"https://github.com/acme/baked/releases"* ]] || fail "not the baked repository: $output"
}

# Packages with a stand-in binary for `$1` (`linux` or `macos`) and leaves the asset's path in `asset`.
package() {
    local build="$work/build/package"
    mkdir -p "$build"
    fake_binary "$build/shipshit" 1.2.3
    local inside=()
    [[ $1 == macos ]] && inside=("$work/backend-release" "$work/shipshit-shell")
    asset=$("$root/packaging/package.sh" "$1" "$build/shipshit" shipshit-v1.2.3-test "$work/package" \
        ${inside[@]+"${inside[@]}"} 2>/dev/null)
}

test_package_macos_holds_the_backend_and_the_shell_inside_the_bundle() {
    package macos

    mkdir "$work/unpacked"
    unzip -q "$asset" -d "$work/unpacked"
    local contents="$work/unpacked/Shipshit.app/Contents"
    [[ $("$contents/Resources/backend/bin/shipshit") == "backend" ]] || fail "no backend release in Resources/backend"
    [[ $("$contents/MacOS/shipshit-shell") == "shell" ]] || fail "no shell beside the binary in Contents/MacOS"
    [[ $(ls -A "$work/unpacked") == Shipshit.app ]] || fail "the zip holds: $(ls -A "$work/unpacked")"
}

test_package_linux_holds_one_binary_and_no_second_executable() {
    package linux

    mkdir "$work/unpacked"
    tar -C "$work/unpacked" -xzf "$asset"
    local found
    found=$(cd "$work/unpacked" && find . -type f -perm -u+x | sort)
    [[ $found == "./shipshit-v1.2.3-test/shipshit" ]] || fail "executables in the tarball: $found"
}

test_payload_holds_the_release_and_the_shell_as_the_binary_unpacks_them() {
    local out="$work/payload.tar.gz" listed
    "$root/packaging/payload.sh" "$work/backend-release" "$work/shipshit-shell" "$out" >/dev/null

    mkdir "$work/unpacked"
    tar -C "$work/unpacked" -xzf "$out"
    [[ $("$work/unpacked/release/bin/shipshit") == "backend" ]] || fail "no release/bin/shipshit"
    [[ $("$work/unpacked/shipshit-shell") == "shell" ]] || fail "no shipshit-shell"
    listed=$(cd "$work/unpacked" && echo ./*)
    [[ $listed == "./release ./shipshit-shell" ]] || fail "the payload holds: $listed"
}

test_payload_refuses_a_directory_that_is_not_a_release() {
    mkdir -p "$work/not-a-release"

    if "$root/packaging/payload.sh" "$work/not-a-release" "$work/shipshit-shell" "$work/payload.tar.gz" 2>/dev/null; then
        fail "packed a directory with no bin/shipshit"
    fi
}

test_package_linux_holds_the_icons_and_a_launcher_entry_naming_them() {
    package linux

    mkdir "$work/unpacked"
    tar -C "$work/unpacked" -xzf "$asset"
    local dir="$work/unpacked/shipshit-v1.2.3-test" icon size
    grep -qx 'Icon=shipshit' "$dir/shipshit.desktop" || fail "the launcher entry names no icon"
    grep -qx 'Name=Shipshit' "$dir/shipshit.desktop" || fail "the launcher entry isn't named Shipshit"
    for icon in "$root"/packaging/icons/hicolor/*/apps/shipshit.png; do
        size=$(basename "$(dirname "$(dirname "$icon")")")
        cmp -s "$icon" "$dir/icons/hicolor/$size/apps/shipshit.png" || fail "the tarball lacks the $size icon"
    done
}

test_package_macos_holds_shipshit_app_with_the_icon_its_plist_names() {
    package macos

    mkdir "$work/unpacked"
    unzip -q "$asset" -d "$work/unpacked"
    local contents="$work/unpacked/Shipshit.app/Contents" icon
    [[ $(ls -A "$work/unpacked") == Shipshit.app ]] || fail "the zip holds: $(ls -A "$work/unpacked")"
    [[ -x $contents/MacOS/shipshit ]] || fail "no binary in the bundle"
    icon=$(awk '/<key>CFBundleIconFile<\/key>/ { getline; gsub(/<\/?string>|[ \t]/, ""); print }' "$contents/Info.plist")
    [[ -n $icon ]] || fail "Info.plist names no icon file"
    [[ -f $contents/Resources/${icon%.icns}.icns ]] || fail "Info.plist names $icon, which isn't in Resources"
    cmp -s "$root/packaging/icons/shipshit.icns" "$contents/Resources/${icon%.icns}.icns" || fail "not the .icns"
    [[ $(grep -c '<string>Shipshit</string>' "$contents/Info.plist") -eq 2 ]] || fail "the bundle names aren't Shipshit"
}

test_installs_a_real_build() {
    if [[ -z ${SHIPSHIT_BINARY:-} ]]; then
        echo "skip (set SHIPSHIT_BINARY to a built shipshit)"
        return
    fi
    local expected
    expected=$("$SHIPSHIT_BINARY" --version)
    publish "v${expected#shipshit }" latest "$SHIPSHIT_BINARY"

    run_install

    [[ $status -eq 0 ]] || fail "install exited $status: $output"
    [[ $("$home/.local/bin/shipshit" --version) == "$expected" ]] || fail "installed binary doesn't run"
}

# Plain arrays and `read` only: macOS ships bash 3.2, which has no `mapfile`.
if [[ $# -gt 0 ]]; then
    tests=("$@")
else
    tests=()
    while read -r name; do tests+=("$name"); done < <(declare -F | awk '$3 ~ /^test_/ { sub(/^test_/, "", $3); print $3 }')
fi
for name in "${tests[@]}"; do
    rm -rf "$work/fakebin" "$work/build" "$work/package" "$work/unpacked" "$work/old-release" \
        "$work/payload.tar.gz" "$work/not-a-release"
    fake_backend_and_shell
    home="$work/home-$name" releases="$work/releases-$name"
    mkdir -p "$home" "$releases"
    if ("test_$name"); then
        echo "ok   $name"
    else
        echo "FAIL $name"
        failures=$((failures + 1))
    fi
done
[[ $failures -eq 0 ]] || { echo "$failures failed" >&2; exit 1; }
