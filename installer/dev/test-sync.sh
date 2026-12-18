#!/bin/sh
# shellcheck disable=SC2016 # the sh -c checks expand $1 in the child shell
# Tests void-sync on a fake Void system in a scratch folder (--root), with
# stand-ins for xbps, usermod and podman on PATH. Checks that a dry run
# changes nothing, that answering no changes nothing, that --yes brings the
# system up to date (keeping replaced files as .bak), and that a second run
# finds nothing to change.
#   sh dev/test-sync.sh          uses sh
#   SH=dash sh dev/test-sync.sh  uses another shell
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
SH=${SH:-sh}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

passed=0
failed=0
check() { # check <name> <command>...
	name=$1
	shift
	if "$@"; then
		passed=$((passed + 1))
	else
		failed=$((failed + 1))
		echo "FAIL: $name"
	fi
}

# --- Stand-ins -----------------------------------------------------------------
fake=$tmp/fake
bin=$tmp/bin
mkdir -p "$fake" "$bin"
export FAKE="$fake"
cat >"$bin/xbps-query" <<'EOF'
#!/bin/sh
[ "$1" = -r ] && shift 2
if [ "$1" = -R ]; then
	! grep -qxF "$2" "$FAKE/unavailable"
else
	grep -qxF "$1" "$FAKE/installed"
fi
EOF
cat >"$bin/xbps-install" <<'EOF'
#!/bin/sh
[ "$1" = -r ] && shift 2
[ "$1" = -S ] && exit 0
[ "$1" = -y ] && shift
echo "install $*" >>"$FAKE/log"
for p; do echo "$p"; done >>"$FAKE/installed"
EOF
cat >"$bin/xbps-remove" <<'EOF'
#!/bin/sh
[ "$1" = -r ] && shift 2
[ "$1" = -y ] && shift
echo "remove $*" >>"$FAKE/log"
for p; do grep -vxF "$p" "$FAKE/installed" >"$FAKE/i"; mv "$FAKE/i" "$FAKE/installed"; done
EOF
cat >"$bin/usermod" <<'EOF'
#!/bin/sh
r=
[ "$1" = -R ] && { r=$2; shift 2; }
case $1 in
-aG)
	for g in $(echo "$2" | tr , ' '); do
		awk -F: -v OFS=: -v g="$g" -v u="$3" '$1 == g { $4 = $4 ($4 == "" ? "" : ",") u } { print }' \
			"$r/etc/group" >"$r/etc/group.new"
		mv "$r/etc/group.new" "$r/etc/group"
	done
	;;
-s)
	awk -F: -v OFS=: -v s="$2" -v u="$3" '$1 == u { $7 = s } { print }' "$r/etc/passwd" >"$r/etc/passwd.new"
	mv "$r/etc/passwd.new" "$r/etc/passwd"
	;;
esac
echo "usermod $*" >>"$FAKE/log"
EOF
cat >"$bin/podman" <<'EOF'
#!/bin/sh
store=$2
shift 2
case $1 in
image) [ -f "$store/pulled" ] && grep -qxF "$3" "$store/pulled" ;;
pull) echo "$2" >>"$store/pulled"; echo "pull $2" >>"$FAKE/log" ;;
*) exit 1 ;;
esac
EOF
chmod 755 "$bin"/*
PATH=$bin:$PATH
export PATH

# --- A fake Void system ----------------------------------------------------------
R=$tmp/root
mkdir -p "$R/etc/runit/runsvdir/default" "$R/etc/mango" "$R/usr/bin" "$R/etc/fonts" \
	"$R/home/alice/.config/mango"
for sv in dbus elogind polkitd usbmuxd udevd NetworkManager agetty-tty1; do mkdir -p "$R/etc/sv/$sv"; done
ln -s /etc/sv/agetty-tty1 "$R/etc/runit/runsvdir/default/agetty-tty1"
echo 'ID="void"' >"$R/etc/os-release"
printf '%s\n' 'root:x:0:0:root:/root:/bin/sh' 'alice:x:1000:1000:Alice:/home/alice:/bin/bash' \
	'nobody:x:99:99:Unprivileged User:/dev/null:/bin/false' >"$R/etc/passwd"
printf '%s\n' 'root:x:0:' 'wheel:x:4:alice' 'audio:x:12:' 'video:x:13:' 'input:x:24:' 'kvm:x:24:' \
	'alice:x:1000:' >"$R/etc/group"
printf '%s\n' /bin/sh /bin/bash >"$R/etc/shells"
printf '%s\n' 'bind=SUPER,Return,spawn,foot' 'bind=SUPER,d,spawn,rofi -show drun' >"$R/etc/mango/config.conf"
echo 'bind=SUPER,Return,spawn,foot' >"$R/home/alice/.config/mango/config.conf"
echo '<fontconfig/>' >"$R/etc/fonts/local.conf"
: >"$R/usr/bin/sudo"
printf '%s\n' base-system dash foot git tmux >"$fake/installed"
echo noctalia >"$fake/unavailable"

tree() { (cd "$R" && find . -exec ls -ld {} + | awk '{ print $1, $5, $NF }' | sort && find . -type f -exec cksum {} + | sort) }
sync() { "$SH" "$root/void-sync" --root "$R" --user alice "$@" 2>&1; }

# --- A dry run changes nothing -------------------------------------------------
before=$(tree)
st=0
out=$(sync --dry-run) || st=$?
check "dry run succeeds" [ "$st" = 0 ]
check "dry run changes nothing" [ "$(tree)" = "$before" ]
check "dry run counts changes" sh -c 'case $1 in *"changes would be made"*) ! case $1 in *"done: 0 changes"*) true ;; *) false ;; esac ;; *) false ;; esac' sh "$out"
check "dry run shows the fonts diff" sh -c 'case $1 in *"replace: /etc/fonts/local.conf"*) true ;; *) false ;; esac' sh "$out"
check "dry run never asks to install fish" sh -c 'case $1 in *" fish"*) false ;; *) true ;; esac' sh "$(printf '%s\n' "$out" | grep missing: || true)"

# --- Answering no changes nothing ------------------------------------------------
yes n 2>/dev/null | head -n 200 >"$tmp/no" || true
st=0
out=$(VOID_SYNC_TTY=$tmp/no sync) || st=$?
check "all no: succeeds ($st)" [ "$st" = 0 ]
check "all no: 0 changes" sh -c 'case $1 in *"done: 0 changes"*) true ;; *) false ;; esac' sh "$out"
rm -f "$R/var/log/void-sync.log"
rmdir "$R/var/log" "$R/var" 2>/dev/null || true
check "all no: nothing changed" [ "$(tree)" = "$before" ]

# --- --yes brings it up to date --------------------------------------------------
st=0
out=$(sync --yes) || st=$?
check "yes: succeeds ($st)" [ "$st" = 0 ]
[ "$st" = 0 ] || printf '%s\n' "$out" | tail -n 20
inst() { grep -qxF "$1" "$fake/installed"; }
check "packages installed" inst mangowc
check "kernel left alone" sh -c '! grep -qxF linux "$1"' sh "$fake/installed"
check "fish not installed" sh -c '! grep -qxF fish "$1"' sh "$fake/installed"
check "unavailable package skipped with a warning" sh -c 'case $1 in *"skipped: noctalia"*) true ;; *) false ;; esac' sh "$out"
check "void-session installed, mode 755" [ "$(stat -c %a "$R/usr/bin/void-session")" = 755 ]
check "polkit rule mode 644" [ "$(stat -c %a "$R/etc/polkit-1/rules.d/50-void-automount.rules")" = 644 ]
check "fonts replaced, old one kept as .bak" sh -c 'cmp -s "$1/etc/fonts/local.conf" "$2" && [ "$(cat "$1/etc/fonts/local.conf.bak")" = "<fontconfig/>" ]' sh "$R" "$root/system/files/etc/fonts/local.conf"
check "fixes left alone (default no)" [ ! -e "$R/usr/libexec/elogind/elogind.wrapper" ]
check "installer-only files left out" [ ! -e "$R/usr/bin/firmware-prune" ]
check "void-session in /etc/shells" grep -qxF /usr/bin/void-session "$R/etc/shells"
check "services on" sh -c 'for s in dbus elogind polkitd usbmuxd udevd zram; do [ "$(readlink "$1/$s")" = "/etc/sv/$s" ] || exit 1; done' sh "$R/etc/runit/runsvdir/default"
check "NetworkManager left as it is" [ ! -e "$R/etc/runit/runsvdir/default/NetworkManager" ]
check "sudo rule, mode 440" sh -c '[ "$(cat "$1")" = "%wheel ALL=(ALL:ALL) ALL" ] && [ "$(stat -c %a "$1")" = 440 ]' sh "$R/etc/sudoers.d/wheel"
check "boxes installed" [ -x "$R/usr/local/bin/boxes" ]
check "boxes.conf written" grep -q 'Default' "$R/etc/boxes/boxes.conf"
check "shared image store" grep -q 'additionalimagestores = \["/usr/lib/containers/storage"\]' "$R/etc/containers/storage.conf"
check "image pulled" grep -q 'pull ghcr.io/itsgjohn/podman-image' "$fake/log"
check "Mango system config" sh -c 'grep -qxF "bind=SUPER,Return,spawn,foot -e void-term" "$1" && grep -qxF "exec_once=noctalia" "$1" && grep -q "noctalia msg panel-toggle launcher" "$1"' sh "$R/etc/mango/config.conf"
check "Mango user config left alone (default no)" [ "$(cat "$R/home/alice/.config/mango/config.conf")" = 'bind=SUPER,Return,spawn,foot' ]
check "groups added, never wheel twice" sh -c 'grep -qx "audio:x:12:alice" "$1" && grep -qx "kvm:x:24:alice" "$1" && grep -qx "wheel:x:4:alice" "$1"' sh "$R/etc/group"
check "login shell" grep -qx 'alice:x:1000:1000:Alice:/home/alice:/usr/bin/void-session' "$R/etc/passwd"
check "subuid range" grep -qx 'alice:100000:65536' "$R/etc/subuid"
check "old host tools kept (default no)" inst tmux
check "log written" grep -q 'done:' "$R/var/log/void-sync.log"

# --- A second run changes nothing ------------------------------------------------
after=$(tree)
st=0
out=$(sync --yes) || st=$?
check "second run succeeds" [ "$st" = 0 ]
check "second run: 0 changes" sh -c 'case $1 in *"done: 0 changes"*) true ;; *) false ;; esac' sh "$out"
[ "$st" = 0 ] && case $out in *"done: 0 changes"*) ;; *) printf '%s\n' "$out" | grep -v '^\[sync\] ?' | tail -n 30 ;; esac
check "second run: no new files" [ "$(tree | grep -v void-sync.log)" = "$(printf '%s\n' "$after" | grep -v void-sync.log)" ]

# --- Not Void ------------------------------------------------------------------
echo 'ID=arch' >"$R/etc/os-release"
st=0
out=$(sync --dry-run) || st=$?
check "refuses a system that is not Void" [ "$st" != 0 ]

echo "$SH: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
