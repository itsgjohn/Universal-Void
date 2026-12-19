#!/bin/sh
# get-boxes-image.sh [OUT]: makes OUT (default build/system), a copy of
# system/ (which already holds boxes, in system/boxes/) with the boxes images
# added, so an offline install can preload them:
#   OUT/images/oci   the base and desktop images, in one OCI layout (they
#                    share their layers, so the desktop image costs little)
#   OUT/images/refs  "<ref in the layout> <image name>" lines
# Run it from the repository root. Needs skopeo. An image that cannot be saved
# is left out, and the ISO is built all the same.
#   BOXES_IMAGE          default ghcr.io/itsgjohn/podman-image:test (for now)
#   BOXES_DESKTOP_IMAGE  default the same with -desktop added to its tag
#   REGISTRY_USER, REGISTRY_TOKEN  sign in to the registry (optional)
set -eu

out=${1:-build/system}
# TEST-TAGS: back to :latest and :desktop before merging.
image=${BOXES_IMAGE:-ghcr.io/itsgjohn/podman-image:test}
desktop=${BOXES_DESKTOP_IMAGE:-$image-desktop}

[ -f system/packages.txt ] || {
	echo "get-boxes-image.sh: run it from the repository root" >&2
	exit 1
}
command -v skopeo >/dev/null || {
	echo "get-boxes-image.sh: skopeo is not installed" >&2
	exit 1
}

rm -rf "$out"
mkdir -p "$out/images"
cp -R system/. "$out/"

# save <ref> <image>: copies the image into the layout under ref.
save() {
	echo "get-boxes-image.sh: saving $2"
	set -- "$1" "$2" copy --quiet
	if [ -n "${REGISTRY_USER:-}" ] && [ -n "${REGISTRY_TOKEN:-}" ]; then
		set -- "$@" --src-creds "$REGISTRY_USER:$REGISTRY_TOKEN"
	fi
	ref=$1
	name=$2
	shift 2
	if skopeo "$@" "docker://$name" "oci:$out/images/oci:$ref"; then
		printf '%s %s\n' "$ref" "$name" >>"$out/images/refs"
	else
		# Not published yet, for one: installs download it when boxes needs it.
		echo "get-boxes-image.sh: could not save $name; the ISO goes without it" >&2
	fi
}

save base "$image"
save desktop "$desktop"
if [ ! -s "$out/images/refs" ]; then
	rm -rf "$out/images"
	echo "get-boxes-image.sh: $out ready, with no boxes image"
	exit 0
fi
echo "get-boxes-image.sh: $out ready ($(du -sh "$out/images" | cut -f1) of images)"
