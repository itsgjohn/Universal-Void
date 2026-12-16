#!/bin/sh
# get-boxes-image.sh [OUT]: makes OUT (default build/system), a copy of
# system/ (which already holds boxes, in system/boxes/) with the default boxes
# image added, so an offline install can preload it:
#   OUT/images/podman-image.oci.tar the default image, saved as one file
#   OUT/images/podman-image.ref     its name
# Then: python3 installer/iso/build-iso.py --system OUT
# Run it from the repository root. Needs skopeo. When the image cannot be
# saved, OUT is made without it and the ISO is built all the same.
#   BOXES_IMAGE  default ghcr.io/itsgjohn/podman-image:test (for now)
#   REGISTRY_USER, REGISTRY_TOKEN  sign in to the registry (optional)
set -eu

out=${1:-build/system}
# TEST-TAGS: back to :latest before merging.
image=${BOXES_IMAGE:-ghcr.io/itsgjohn/podman-image:test}

[ -f system/packages.txt ] || {
    echo "get-boxes-image.sh: run it from the repository root" >&2
    exit 1
}
command -v skopeo >/dev/null || {
    echo "get-boxes-image.sh: skopeo is not installed" >&2
    exit 1
}

rm -rf "$out"
mkdir -p "$out"
cp -R system/. "$out/"

echo "get-boxes-image.sh: saving $image"
mkdir -p "$out/images"
set -- copy --quiet
if [ -n "${REGISTRY_USER:-}" ] && [ -n "${REGISTRY_TOKEN:-}" ]; then
    set -- "$@" --src-creds "$REGISTRY_USER:$REGISTRY_TOKEN"
fi
if ! skopeo "$@" "docker://$image" "oci-archive:$out/images/podman-image.oci.tar:$image"; then
    # No image yet (for example, not published): build the ISO without it.
    # Installs then download the image the first time boxes is used.
    rm -rf "$out/images"
    echo "get-boxes-image.sh: could not save $image; the ISO carries no boxes image" >&2
    exit 0
fi
printf '%s\n' "$image" >"$out/images/podman-image.ref"
echo "get-boxes-image.sh: $out ready ($(du -sh "$out/images/podman-image.oci.tar" | cut -f1) image)"
