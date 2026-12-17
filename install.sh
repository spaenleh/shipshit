#!/usr/bin/env bash
# Installs shipshit from its GitHub release, without sudo:
#
#   curl -fsSL https://github.com/spaenleh/shipshit/releases/latest/download/install.sh | bash
#
# Installs the latest stable release, or the tag in `SHIPSHIT_VERSION` (pre-releases included), after
# checking the asset against the release's `SHA256SUMS`. Re-running it replaces the install in place.
#
#   Linux:  ~/.local/bin/shipshit, and under the data home (`$XDG_DATA_HOME`, else ~/.local/share) the
#           launcher entry applications/shipshit.desktop and the icon in icons/hicolor/
#   macOS:  ~/Applications/Shipshit.app, and a ~/.local/bin/shipshit symlink to the binary inside it
#
# These locations are a contract: self-update replaces installs found there (docs/adr/0003).
# `SHIPSHIT_RELEASES_URL` points it at another copy of the Releases tree, for the tests' `file://` one.
#
# Written for bash 3.2, which macOS still ships. Everything runs from `main`, called on the last line,
# so a download cut short by `curl | bash` runs nothing.
set -euo pipefail

# The repository's URL, which the workspace's `Cargo.toml` names (its `repository`, the one place
# it is written down). The release workflow replaces the next line's value when it attaches this
# script to a release, so the script a user downloads from a release knows where it came from; run
# from a checkout, it reads `Cargo.toml` beside it; `SHIPSHIT_REPOSITORY` overrides both.
baked_repository='@REPOSITORY@'
# How often curl retries a download that fails for a transient reason (a timeout, a 5xx), since
# GitHub's release CDN sometimes drops a connection. A 404 isn't retried.
download_retries=3

say() { echo "shipshit: $*"; }

# Prints the repository's URL (`https://github.com/<owner>/shipshit`), or nothing when it can't be
# told.
repository() {
    local manifest
    if [[ -n ${SHIPSHIT_REPOSITORY:-} ]]; then
        echo "$SHIPSHIT_REPOSITORY"
    elif [[ $baked_repository != @* ]]; then
        echo "$baked_repository"
    else
        manifest=$(dirname "${BASH_SOURCE[0]:-$0}")/Cargo.toml
        [[ -f $manifest ]] || return 0
        sed -n 's/^repository = "\(.*\)"$/\1/p' "$manifest" | head -n1
    fi
}

die() {
    echo "shipshit: $*" >&2
    exit 1
}

# Prints the SHA-256 of a file: Linux has `sha256sum`, macOS has `shasum`.
sha256() {
    if command -v sha256sum >/dev/null; then
        sha256sum "$1" | awk '{ print $1 }'
    else
        shasum -a 256 "$1" | awk '{ print $1 }'
    fi
}

# Downloads `$1` to `$2`. Returns non-zero when it can't, for the caller to explain.
fetch() {
    curl -fsSL --retry "$download_retries" -o "$2" "$1"
}

# Prints the version the binary at `$1` reports (`shipshit 1.2.3`), or nothing when there's no
# working install there.
installed_version() {
    [[ -x $1 ]] || return 0
    "$1" --version 2>/dev/null || true
}

main() {
    local repo
    repo=$(repository)
    # Global, for the messages that point to the releases.
    releases_page=${repo:+$repo/releases}
    local releases_url=${SHIPSHIT_RELEASES_URL:-$releases_page}
    [[ -n $releases_url ]] ||
        die "can't tell which repository to install from; set SHIPSHIT_REPOSITORY to its URL, or download the install.sh attached to a release"
    local version=${SHIPSHIT_VERSION:-}
    local bin_dir="$HOME/.local/bin"
    local platform target ext
    command -v curl >/dev/null || die "curl is needed to download shipshit; install it and run this again"

    # Assigned on its own line so that `set -e` stops here when `release_target` dies.
    platform=$(release_target)
    read -r target ext <<<"$platform"

    # Global, for the `EXIT` trap.
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT

    # `SHA256SUMS` names every asset, so it also gives the latest stable release's tag without the
    # GitHub API: `releases/latest/download/` serves the newest release that isn't a pre-release.
    local sums_url release
    if [[ -n $version ]]; then
        sums_url="$releases_url/download/$version/SHA256SUMS" release="release $version"
    else
        sums_url="$releases_url/latest/download/SHA256SUMS" release="the latest release"
    fi
    fetch "$sums_url" "$work/SHA256SUMS" ||
        die "can't download SHA256SUMS for $release from $sums_url; releases from before the install script have none, so set SHIPSHIT_VERSION to a newer tag from $releases_page"
    local asset expected tag
    asset=$(awk -v suffix="-$target.$ext" \
        'length($2) > length(suffix) && substr($2, length($2) - length(suffix) + 1) == suffix { print $2; exit }' \
        "$work/SHA256SUMS")
    [[ -n $asset ]] || die "$release has no asset for $target; pick another from $releases_page"
    expected=$(awk -v name="$asset" '$2 == name { print $1; exit }' "$work/SHA256SUMS")
    if [[ -n $version ]]; then
        tag=$version
    else
        tag=${asset#shipshit-}
        tag=${tag%-"$target.$ext"}
    fi

    say "downloading $asset"
    fetch "$releases_url/download/$tag/$asset" "$work/$asset" ||
        die "can't download $asset from $releases_url/download/$tag; check your connection and run this again"
    [[ $(sha256 "$work/$asset") == "$expected" ]] ||
        die "$asset doesn't match its hash in SHA256SUMS, so nothing was installed; try again, or report it at $releases_page"

    mkdir "$work/unpacked"
    local old new
    old=$(installed_version "$bin_dir/shipshit")
    if [[ $ext == tar.gz ]]; then
        tar -C "$work/unpacked" -xzf "$work/$asset"
        local dir="$work/unpacked/${asset%.tar.gz}"
        [[ -f $dir/shipshit && -f $dir/shipshit.desktop ]] ||
            die "$asset doesn't hold shipshit and its launcher entry, so nothing was installed; report it at $releases_page"
        install_linux "$dir" "$bin_dir"
    else
        unzip -q "$work/$asset" -d "$work/unpacked"
        local app=''
        [[ -f $work/unpacked/Shipshit.app/Contents/MacOS/shipshit ]] && app="$work/unpacked/Shipshit.app"
        [[ -n $app ]] ||
            die "$asset doesn't hold Shipshit.app, so nothing was installed; report it at $releases_page"
        install_macos "$app" "$bin_dir"
    fi
    new=$("$bin_dir/shipshit" --version) ||
        die "the installed $bin_dir/shipshit doesn't run; report it at $releases_page with your OS version"

    if [[ -n $old ]]; then
        say "replaced $old with $new"
    else
        say "installed $new"
    fi
    path_hint "$bin_dir"
}

# Prints the target triple and archive extension of this machine's release asset, or dies when
# there's no release for it.
release_target() {
    local os arch
    os=$(uname -s)
    arch=$(uname -m)
    case "$os/$arch" in
    Linux/x86_64) echo x86_64-unknown-linux-gnu tar.gz ;;
    Darwin/arm64) echo aarch64-apple-darwin zip ;;
    Darwin/x86_64) echo x86_64-apple-darwin zip ;;
    *) die "there's no shipshit release for $os $arch; see $releases_page for the platforms there are" ;;
    esac
}

# Tells the user how to reach the install at `$1/shipshit` when their `PATH` doesn't: the line to
# add when `$1` isn't on it, or a warning when another `shipshit` comes first, such as a
# `/usr/local/bin` link left by a manual install.
path_hint() {
    local bin_dir=$1 found
    case ":$PATH:" in
    *":$bin_dir:"*) ;;
    *)
        say "$bin_dir isn't on your PATH; add this line to your shell's startup file:"
        # Printed for the user to paste, so `$HOME` and `$PATH` stay unexpanded.
        # shellcheck disable=SC2016
        echo '  export PATH="$HOME/.local/bin:$PATH"'
        return
        ;;
    esac
    found=$(command -v shipshit || true)
    if [[ -n $found && $found != "$bin_dir/shipshit" ]]; then
        say "\`shipshit\` runs $found, not this install; remove it, or put $bin_dir before $(dirname "$found") on your PATH"
    fi
}

# Prints the user's XDG data home. The app repairs its launcher entry there at launch, so both must
# agree where it is; a relative `$XDG_DATA_HOME` is ignored, as the spec says.
data_home() {
    case ${XDG_DATA_HOME:-} in
    /*) echo "$XDG_DATA_HOME" ;;
    *) echo "$HOME/.local/share" ;;
    esac
}

# Installs the binary, the launcher entry and the icon from the unpacked tarball dir `$1` into bin dir `$2`.
install_linux() {
    local dir=$1 bin_dir=$2
    local data icon
    data=$(data_home)
    replace_file 755 "$dir/shipshit" "$bin_dir/shipshit"
    replace_file 644 "$dir/shipshit.desktop" "$data/applications/shipshit.desktop"
    [[ -d $dir/icons/hicolor ]] || return 0
    while read -r icon; do
        replace_file 644 "$dir/icons/hicolor/$icon" "$data/icons/hicolor/$icon"
    done < <(cd "$dir/icons/hicolor" && find . -type f -name shipshit.png | sed 's|^\./||')
}

# Copies `$2` to `$3` with mode `$1`. It writes beside `$3` and renames over it, so a running
# shipshit keeps its binary and a failed copy leaves the old file whole.
replace_file() {
    local mode=$1 src=$2 dest=$3
    local tmp
    tmp="$(dirname "$dest")/.$(basename "$dest").new"
    mkdir -p "$(dirname "$dest")"
    install -m "$mode" "$src" "$tmp"
    mv -f "$tmp" "$dest"
}

# Installs the unpacked bundle `$1` as `~/Applications/Shipshit.app` and links `$2/shipshit` to the
# binary inside it, so the CLI and the app stay one binary.
install_macos() {
    local app=$1 bin_dir=$2
    local apps="$HOME/Applications"
    mkdir -p "$apps" "$bin_dir"
    # Copy beside the old bundle first (the temp dir may be on another volume), then swap it in.
    rm -rf "$apps/.Shipshit.app.new"
    cp -R "$app" "$apps/.Shipshit.app.new"
    rm -rf "$apps/Shipshit.app"
    mv "$apps/.Shipshit.app.new" "$apps/Shipshit.app"
    # curl sets no quarantine flag, but a proxy or a copied download could: clear it so Gatekeeper
    # doesn't call the unsigned app damaged.
    if command -v xattr >/dev/null; then
        xattr -dr com.apple.quarantine "$apps/Shipshit.app" 2>/dev/null || true
    fi
    ln -sfn "$apps/Shipshit.app/Contents/MacOS/shipshit" "$bin_dir/shipshit"
}

main "$@"
