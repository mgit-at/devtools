#!/usr/bin/env bash
# Installs mise and the tools from mgit.toml for the current user (Linux, no root needed).
#   ./install.sh          install missing tools
#   ./install.sh update   pull the repo (only commits signed by a trusted key), then upgrade all tools
set -euo pipefail

repo=$(cd "$(dirname "$0")" && pwd)
allowed_signers=${DEVTOOLS_ALLOWED_SIGNERS:-$HOME/.ssh/allowed_signers.mgit}
bindir=$HOME/.local/bin
mise=$bindir/mise
tmp=""
trap '[[ -z $tmp ]] || rm -rf "$tmp"' EXIT

die() { echo "install.sh: $*" >&2; exit 1; }

# The allowed signers file comes from the mgIT ansible repo (localconfig), never from this repo.
verify_commit() {
	[[ -r $allowed_signers ]] || die "$allowed_signers missing, run localconfig from the mgIT ansible repo"
	git -C "$repo" -c gpg.ssh.allowedSignersFile="$allowed_signers" verify-commit "$1" \
		|| die "commit $1 is not signed by a key in $allowed_signers"
}

# mise-release-key.gpg is the mise release key 24853EC9F655CE80B48E6C3A8B81C9D17413A06D
# (mise.jdx.dev/gpg-key.pub, cross-checked at keys.openpgp.org).
install_mise() {
	local arch tag
	case $(uname -sm) in
		"Linux x86_64") arch=x64 ;;
		"Linux aarch64") arch=arm64 ;;
		*) die "unsupported platform: $(uname -sm)" ;;
	esac
	command -v gpgv >/dev/null || die "gpgv is needed to verify mise (apt install gpgv)"
	tag=$(curl -fsSL https://api.github.com/repos/jdx/mise/releases/latest | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p')
	[[ -n $tag ]] || die "could not find the latest mise release"
	if [[ -x $mise ]] && [[ $("$mise" --version) == "${tag#v} "* ]]; then
		return
	fi
	tmp=$(mktemp -d)
	curl -fsSL -o "$tmp/mise-$tag-linux-$arch" "https://github.com/jdx/mise/releases/download/$tag/mise-$tag-linux-$arch"
	curl -fsSL -o "$tmp/SHASUMS256.asc" "https://github.com/jdx/mise/releases/download/$tag/SHASUMS256.asc"
	gpgv --keyring "$repo/mise-release-key.gpg" --output "$tmp/SHASUMS256.txt" "$tmp/SHASUMS256.asc" \
		|| die "signature check of mise $tag failed"
	grep " \./mise-$tag-linux-$arch\$" "$tmp/SHASUMS256.txt" | sed 's| \./| |' | (cd "$tmp" && sha256sum --quiet -c -) \
		|| die "checksum of mise $tag does not match"
	install -D -m 0755 "$tmp/mise-$tag-linux-$arch" "$mise"
	echo "installed mise $tag"
}

# Releases of our own tools must carry GitHub build attestations. mise verifies an
# attestation when one exists, but installs an asset without one silently, so a
# swapped asset would go through: require one for every asset of the release mise
# is about to install, before it installs anything.
attested_repos=(mgit-at/ppgen mgit-at/cert-viewer)

check_attestations() {
	local slug version
	for slug in "${attested_repos[@]}"; do
		version=$("$mise" latest "github:$slug") || die "mise latest github:$slug failed"
		# nothing eligible yet (e.g. minimum_release_age): mise won't install anything either
		[[ -n $version ]] || continue
		python3 - "$slug" "v$version" <<'EOF' || die "github:$slug $version: release assets without build attestation, not installing"
import json, sys, urllib.error, urllib.request

slug, tag = sys.argv[1:3]
api = "https://api.github.com/repos/" + slug


def get(url, missing_ok=False):
    try:
        with urllib.request.urlopen(url, timeout=30) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        # the attestation API answers 404 for a digest without attestations
        if missing_ok and e.code == 404:
            return {}
        sys.exit(f"{url}: HTTP {e.code}")


assets = get(f"{api}/releases/tags/{tag}")["assets"]
if not assets:
    sys.exit(f"{slug} {tag}: release has no assets")
missing = []
for a in assets:
    digest = a.get("digest") or ""
    if not digest.startswith("sha256:") or not get(f"{api}/attestations/{digest}", missing_ok=True).get("attestations"):
        missing.append(a["name"])
for name in missing:
    print(f"{slug} {tag}: no attestation for {name}", file=sys.stderr)
sys.exit(1 if missing else 0)
EOF
	done
}

install_tools() {
	install_mise
	check_attestations
	# A copy, not a symlink: sandboxes that may read ~/.config/mise then need no access to this repo
	mkdir -p "$HOME/.config/mise/conf.d"
	cp --remove-destination "$repo/mgit.toml" "$HOME/.config/mise/conf.d/mgit.toml"
	"$mise" install -y
}

case ${1:-install} in
	install)
		verify_commit HEAD
		install_tools
		;;
	update)
		git -C "$repo" fetch -q origin main
		verify_commit origin/main
		git -C "$repo" merge -q --ff-only origin/main
		exec "$repo/install.sh" upgrade
		;;
	upgrade)
		verify_commit HEAD
		install_tools
		"$mise" upgrade -y
		"$mise" prune -y
		;;
	*) die "usage: $0 [install|update]" ;;
esac
