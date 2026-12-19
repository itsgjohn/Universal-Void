#!/bin/sh
# build-iso.sh [--system DIR]: builds the installer's live ISO,
# build/universal-installer.iso. Run it from the repository root (the folder
# holding installer/ and system/). Needs zig, git, and docker or podman.
#
#   --system DIR   the system files to put on the ISO (default system/; the
#                  CI uses build/system from get-boxes-image.sh, which adds
#                  the boxes images)
#
# The steps:
#   1. Compile the installer (Zig, ReleaseSafe).
#   2. Put the payload together in build/payload/universal: the installer,
#      backend/ with the system files as backend/setup, the licences, and a
#      copy of the dotfiles (setup/dotfiles.bundle, from DOTFILES_URL).
#   3. In an alpine:3.25 container, alpine/alpine-build.sh runs Alpine's
#      mkimage with our profile: a live system that starts the installer,
#      and a package repository with everything the installed system needs.
#
# DOTFILES_URL      the dotfiles to copy (default github.com/itsgjohn/dotfiles)
# CONTAINER_ENGINE  docker or podman (default: docker if installed)
# VOID_BUILD_DIR    another build folder (default build/)
set -eu

system=system
while [ $# -gt 0 ]; do
	case $1 in
	--system)
		system=${2:?--system needs a folder}
		shift 2
		;;
	*)
		sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//' >&2
		exit 2
		;;
	esac
done

say() { echo "build-iso: $*"; }
die() {
	echo "build-iso: $*" >&2
	exit 1
}

[ -f installer/build.zig ] || die "run it from the repository root"
[ -f "$system/packages.txt" ] || die "no system files in $system"
build=${VOID_BUILD_DIR:-build}
dotfiles=${DOTFILES_URL:-https://github.com/itsgjohn/dotfiles}
engine=${CONTAINER_ENGINE:-}
if [ -z "$engine" ]; then
	if command -v docker >/dev/null; then engine=docker; else engine=podman; fi
fi
command -v "$engine" >/dev/null || die "neither docker nor podman is installed"
mkdir -p "$build"
build=$(CDPATH='' cd -- "$build" && pwd)

# 1. The installer.
say "compiling the installer (zig, ReleaseSafe)"
(cd installer && zig build -Doptimize=ReleaseSafe --cache-dir /tmp/zig-cache --prefix "$build/zig-out")

# 2. The payload.
say "putting the payload together"
payload=$build/payload/universal
rm -rf "$build/payload"
mkdir -p "$payload"
cp "$build/zig-out/bin/void-installer" "$payload/"
cp -R installer/backend "$payload/backend"
mkdir -p "$payload/backend/setup"
cp -R "$system/." "$payload/backend/setup/"
cp -R installer/LICENSE installer/NOTICE installer/licenses "$payload/"
chmod 0755 "$payload/void-installer" "$payload/backend/void-install-backend" \
	"$payload"/backend/hooks/*.sh

say "copying the dotfiles from $dotfiles"
mirror=$build/dotfiles.git
rm -rf "$mirror"
if git clone --quiet --mirror "$dotfiles" "$mirror" &&
	git -C "$mirror" bundle create "$payload/backend/setup/dotfiles.bundle" --all 2>/dev/null; then
	echo "$dotfiles" >"$payload/backend/setup/dotfiles.url"
else
	echo "build-iso: could not copy the dotfiles; offline installs go without them" >&2
fi
rm -rf "$mirror"

# 3. The ISO, in an Alpine container.
say "building the ISO in an alpine:3.25 container ($engine)"
"$engine" run --rm -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
	-v "$PWD:/src" -v "$build:/build" -w /src docker.io/library/alpine:3.25 \
	sh installer/iso/alpine/alpine-build.sh /build
[ -s "$build/universal-installer.iso" ] || die "no ISO was made"
say "done: $build/universal-installer.iso"
