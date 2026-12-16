#!/bin/sh
# install.sh - install boxes and its templates (POSIX sh)
#
#   sh install.sh [--prefix /usr/local] [--destdir DIR]
#
# Puts:  <prefix>/bin/boxes
#        <prefix>/share/boxes/{boxes.conf,templates/*.box,helpers/*}
# and makes /etc/boxes/templates for system-wide templates.
# Pick the images by writing /etc/boxes/boxes.conf (see README.md).
set -eu

prefix=/usr/local
destdir=''
while [ $# -gt 0 ]; do
  case $1 in
    --prefix)  [ $# -ge 2 ] || { echo "install.sh: --prefix needs a folder" >&2; exit 1; }; prefix=$2; shift 2 ;;
    --destdir) [ $# -ge 2 ] || { echo "install.sh: --destdir needs a folder" >&2; exit 1; }; destdir=$2; shift 2 ;;
    *) echo "usage: sh install.sh [--prefix /usr/local] [--destdir DIR]" >&2; exit 1 ;;
  esac
done

src=$(cd "$(dirname "$0")" && pwd -P)
bin=$destdir$prefix/bin
share=$destdir$prefix/share/boxes

mkdir -p "$bin" "$share/templates" "$share/helpers" "$destdir/etc/boxes/templates"

cp "$src/boxes" "$bin/boxes"
chmod 755 "$bin/boxes"
cp "$src/boxes.conf" "$share/boxes.conf"
chmod 644 "$share/boxes.conf"
for f in "$src"/templates/*.box; do
  cp "$f" "$share/templates/"
  chmod 644 "$share/templates/${f##*/}"
done
for f in "$src"/helpers/*; do
  cp "$f" "$share/helpers/"
  chmod 755 "$share/helpers/${f##*/}"
done

echo "installed boxes to $bin/boxes and $share"
