#!/bin/sh
# install.sh - installs boxes, its templates and helpers (POSIX sh)
#
#   sh install.sh [--destdir DIR]
#
# Puts:  /usr/local/bin/boxes
#        /usr/local/share/boxes/helpers/*
#        /etc/boxes/boxes.conf, /etc/boxes/templates/*.box  (root's, read-only)
# An /etc/boxes/boxes.conf that is there already is kept.
set -eu

destdir=''
while [ $# -gt 0 ]; do
  case $1 in
    --destdir) [ $# -ge 2 ] || { echo "install.sh: --destdir needs a folder" >&2; exit 1; }; destdir=$2; shift 2 ;;
    *) echo "usage: sh install.sh [--destdir DIR]" >&2; exit 1 ;;
  esac
done

src=$(cd "$(dirname "$0")" && pwd -P)
bin=$destdir/usr/local/bin
helpers=$destdir/usr/local/share/boxes/helpers
etc=$destdir/etc/boxes

mkdir -p "$bin" "$helpers" "$etc/templates"
install -m 0755 "$src/boxes" "$bin/boxes"
for f in "$src"/helpers/*; do install -m 0755 "$f" "$helpers/${f##*/}"; done
for f in "$src"/templates/*.box; do install -m 0644 "$f" "$etc/templates/${f##*/}"; done
if [ ! -f "$etc/boxes.conf" ]; then install -m 0644 "$src/boxes.conf" "$etc/boxes.conf"; fi
if [ "$(id -u)" = 0 ]; then
  chown -R 0:0 "$etc" "$bin/boxes" "$helpers"
fi
chmod 0755 "$etc" "$etc/templates"
echo "installed boxes: $bin/boxes, $helpers, $etc"
