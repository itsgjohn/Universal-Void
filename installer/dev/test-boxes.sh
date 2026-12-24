#!/bin/sh
# test-boxes.sh: an end-to-end test of boxes (system/boxes/boxes) with real
# images and rootless Podman, as an ordinary user on a prepared host (see
# .github/workflows/test-boxes.yml for the preparation: boxes installed,
# / shared, user_allow_other, dotfiles in /usr/local/share/dotfiles, the boxes
# account and group, doas). It changes your Podman containers, ~/.boxes,
# ~/.config and ~/.local, so run it on a test machine (CI).
#   BOXES        the boxes command (default: boxes)
#   TEST_SHARED  1 to test shared boxes (you must be in the boxes group)
#   TEST_KVM     1 to expect /dev/kvm in the vm box
#   TEST_DRI     1 to expect /dev/dri/renderD128 (a GPU render node) in the
#                gui and vm boxes
# The commands run inside boxes are quoted on purpose: they expand there.
# shellcheck disable=SC2016
set -u

B=${BOXES:-boxes}
DOT=${BOXES_DOTFILES:-/usr/local/share/dotfiles}
DATA=$HOME/.boxes
passed=0
failed=0
ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { failed=$((failed + 1)); echo "FAIL $1"; }

# check NAME COMMAND...: ok when the command exits 0.
check() {
    name=$1
    shift
    if out=$("$@" 2>&1); then
        ok "$name"
    else
        bad "$name"
        printf '%s\n' "$out" | sed 's/^/     | /'
    fi
}

# fails NAME COMMAND...: ok when the command fails.
fails() {
    name=$1
    shift
    if out=$("$@" 2>&1); then
        bad "$name (it worked)"
        printf '%s\n' "$out" | sed 's/^/     | /'
    else
        ok "$name"
    fi
}

# expect NAME WANT COMMAND...: ok when the output holds WANT.
expect() {
    name=$1 want=$2
    shift 2
    out=$("$@" 2>&1) || true
    case $out in
    *"$want"*) ok "$name" ;;
    *)
        bad "$name (wanted '$want')"
        printf '%s\n' "$out" | sed 's/^/     | /'
        ;;
    esac
}

# lacks NAME UNWANTED COMMAND...: ok when the output does not hold UNWANTED.
lacks() {
    name=$1 unwanted=$2
    shift 2
    out=$("$@" 2>&1) || true
    case $out in
    *"$unwanted"*)
        bad "$name (got '$unwanted')"
        printf '%s\n' "$out" | sed 's/^/     | /'
        ;;
    *) ok "$name" ;;
    esac
}

# file_is NAME FILE WANT: ok when FILE holds exactly WANT.
file_is() {
    if [ -f "$2" ] && [ "$(cat "$2")" = "$3" ]; then ok "$1"; else bad "$1 ($2: $(cat "$2" 2>&1))"; fi
}

# suite BOX: prints ok when the box has the tool suite's commands.
suite() {
    "$B" run "$1" sh -c 'for c in fish tmux fzf rg; do command -v $c >/dev/null || { echo "missing $c"; exit 1; }; done; echo ok'
}

me=$(id -un)
echo "== boxes $(command -v "$B") as $me, in $(id -Gn)"
for t in cli gui vm desktop; do
    expect "templates lists $t" "$t" "$B" templates
done

# Your own settings: the middle layer over the system's dotfiles.
mkdir -p "$HOME/.config/demo" "$HOME/.local/bin"
echo mine >"$HOME/.config/demo/b"

# --- a cli box: your real home, layers, sudo, the tool suite ----------------
check "make cli box c1" "$B" create cli c1
check "exists c1" "$B" exists c1
fails "exists nothing" "$B" exists no-such-box
expect "list shows c1" c1 "$B" list
expect "c1: same user inside" "$me" "$B" run c1 id -un
expect "c1: HOME is the same path" "$HOME" "$B" run c1 sh -c 'echo $HOME'
expect "c1: ~/.local/bin comes first on PATH" "PATH=$HOME/.local/bin:" "$B" run c1 sh -c 'echo PATH=$PATH'
check "c1: sudo without a password" "$B" run c1 sudo -n true
expect "c1: has the tool suite" ok suite c1
expect "c1: the dotfiles are the bottom layer" sys "$B" run c1 cat "$HOME/.config/demo/a"
expect "c1: your ~/.config wins over the dotfiles" mine "$B" run c1 cat "$HOME/.config/demo/b"
check "c1: writes a setting" "$B" run c1 sh -c 'echo box >"$HOME/.config/demo/c"'
file_is "c1: the setting lands in its own layer" "$DATA/c1/config/upper/demo/c" box
if [ ! -e "$HOME/.config/demo/c" ]; then ok "c1: your ~/.config is untouched"; else bad "c1: wrote into your ~/.config"; fi
if [ ! -e "$DOT/.config/demo/c" ]; then ok "c1: the dotfiles are untouched"; else bad "c1: wrote into the dotfiles"; fi
check "c1: writes in its home" "$B" run c1 sh -c 'echo hi >"$HOME/in-c1"'
file_is "c1: its home is your real home" "$HOME/in-c1" hi
expect "c1: fonts are mounted read-only" ro "$B" run c1 sh -c 'grep " /usr/local/share/fonts " /proc/self/mounts'
expect "c1: runs in the folder you are in" /tmp sh -c "cd /tmp && $B run c1 pwd"
code=0
"$B" run c1 sh -c 'exit 7' || code=$?
if [ "$code" = 7 ]; then ok "c1: the exit code comes back"; else bad "c1: exit code $code, wanted 7"; fi

# --- stop, start, a dead layer -----------------------------------------------
check "stop c1" "$B" stop c1
if ! grep -q " $DATA/c1/config/merged " /proc/self/mounts; then ok "stop unmounts the layers"; else bad "stop left the layers mounted"; fi
check "start c1" "$B" start c1
expect "the layers are back after start" box "$B" run c1 cat "$HOME/.config/demo/c"
pkill -f "fuse-overlayfs.*$DATA/c1/config/upper" || true
sleep 1
expect "a dead layer is mounted again" box "$B" run c1 cat "$HOME/.config/demo/c"

# --- export-bin ---------------------------------------------------------------
check "export-bin rg from c1" "$B" export-bin c1 rg
expect "the exported rg runs on the host" ripgrep "$HOME/.local/bin/rg" --version
check "unexport rg" "$B" unexport c1 rg
if [ ! -e "$HOME/.local/bin/rg" ]; then ok "unexport removed ~/.local/bin/rg"; else bad "unexport left ~/.local/bin/rg"; fi

# --- upgrade keeps the box's files --------------------------------------------
check "upgrade c1" "$B" upgrade c1
expect "c1 keeps its settings after upgrade" box "$B" run c1 cat "$HOME/.config/demo/c"
expect "c1 still has your home after upgrade" hi "$B" run c1 cat "$HOME/in-c1"
rm -f "$HOME/in-c1"

# --- gui and vm ---------------------------------------------------------------
check "make gui box g1" "$B" gui g1
check "g1: sees your real home" "$B" run g1 test -f "$HOME/.config/demo/b"
check "g1: sees /media" "$B" run g1 test -d /media
expect "g1: gets the session's runtime folder" "$XDG_RUNTIME_DIR" "$B" run g1 sh -c 'echo $XDG_RUNTIME_DIR'
check "make vm box v1" "$B" vm v1
expect "v1: has the vm command" /usr/local/bin/vm "$B" run v1 sh -c 'command -v vm'
if [ "${TEST_KVM:-0}" = 1 ]; then
    check "v1: has /dev/kvm" "$B" run v1 test -c /dev/kvm
fi
check "v1: vm list works" "$B" run v1 vm list
check "v1: QEMU has the GPU-backed screen (virtio-vga-gl)" "$B" run v1 sh -c 'qemu-system-x86_64 -device help | grep -q "\"virtio-vga-gl\""'
check "v1: QEMU has the OpenGL display" "$B" run v1 sh -c 'ls /usr/lib64/qemu/ui-opengl.so'
if [ "${TEST_DRI:-0}" = 1 ]; then
    check "g1: has the GPU (/dev/dri/renderD128)" "$B" run g1 test -c /dev/dri/renderD128
    check "v1: has the GPU (/dev/dri/renderD128, from gui)" "$B" run v1 test -c /dev/dri/renderD128
    check "c1 (cli) has no GPU" "$B" run c1 sh -c '! test -e /dev/dri'
    # Real QEMU, a render node but no working GPU or screen: the GPU try
    # fails at start, vm says so and tries the CPU-drawn screen.
    check "v1: make a vm" "$B" run v1 vm create gt --disk 1G
    expect "v1: vm falls back when the GPU can't start" "did not start with the GPU" \
        "$B" run v1 env WAYLAND_DISPLAY=none-here vm start gt
    lacks "v1: --gpu off doesn't try the GPU" "GPU" "$B" run v1 env WAYLAND_DISPLAY=none-here vm start gt --gpu off
    "$B" run v1 vm stop gt >/dev/null 2>&1 || true
fi

# --- boxes from inside a box --------------------------------------------------
check "start the helpers" "$B" start
expect "g1: boxes list from inside" c1 "$B" run g1 boxes list
expect "g1: runs a command in c1" "$me" "$B" run g1 boxes run c1 id -un
code=0
"$B" run g1 boxes run c1 sh -c 'exit 5' || code=$?
if [ "$code" = 5 ]; then ok "g1: the exit code of c1 comes back"; else bad "g1: exit code $code, wanted 5"; fi
expect "c1 (no session) can't reach the host" "can't reach boxes" "$B" run c1 boxes list

# --- the desktop box and its keys ---------------------------------------------
check "make desktop box d1" "$B" desktop d1
expect "d1: gets /dev/input" /dev/input "$B" run d1 sh -c 'grep " /dev/input" /proc/self/mounts'
expect "d1: points Podman at the host's socket" "unix://$XDG_RUNTIME_DIR/podman/podman.sock" "$B" run d1 sh -c 'echo $CONTAINER_HOST'
check "d1: the host's Podman socket is there" "$B" run d1 test -S "$XDG_RUNTIME_DIR/podman/podman.sock"

T=$HOME/.config/boxes/templates
mkdir -p "$T"
printf '%s\n' 'from = desktop' >"$T/mydesk.box"
expect "a template of yours drops the desktop keys" "desktop settings" "$B" create mydesk md1
lacks "md1: no /dev/input" /dev/input "$B" run md1 sh -c 'grep " /dev/input" /proc/self/mounts'
printf '%s\n' 'from = cli' 'input = yes' 'seat = yes' >"$T/sneaky.box"
expect "input in a template of yours is ignored" "works only in root's templates" "$B" create sneaky sk1
lacks "sk1: no /dev/input" /dev/input "$B" run sk1 sh -c 'grep " /dev/input" /proc/self/mounts'
printf '%s\n' 'network = none' >"$T/cli.box"
expect "your cli.box can't replace root's" "unused" "$B" templates
rm -f "$T/cli.box"

# --- the tool suite on other distributions ------------------------------------
for img in debian:bookworm-slim fedora:latest archlinux:latest alpine:latest; do
    n=$(echo "$img" | sed 's/[:.]/-/g')
    printf '%s\n' "image = docker.io/library/$img" 'network = host' >"$T/$n.box"
    check "$img: make a box with the suite" "$B" create "$n" "s-$n"
    expect "$img: the box has the suite" ok suite "s-$n"
done
n=debian-bookworm-slim
before=$(podman images -q --filter reference='localhost/boxes-suite' | sort -u | wc -l)
check "a second debian box reuses the suite layer" "$B" create "$n" s2-debian
after=$(podman images -q --filter reference='localhost/boxes-suite' | sort -u | wc -l)
if [ "$before" = "$after" ]; then ok "no second suite layer was built"; else bad "a second suite layer was built ($before -> $after)"; fi
check "suite=no makes a plain box" "$B" create "$n" plain --suite=no
fails "the plain box has no tmux" "$B" run plain sh -c 'command -v tmux'
check "defaults=no skips the dotfiles" "$B" create cli nodef --defaults=no
fails "nodef: no dotfiles layer" "$B" run nodef test -e "$HOME/.config/demo/a"

# --- shared boxes ---------------------------------------------------------------
if [ "${TEST_SHARED:-0}" = 1 ]; then
    check "make shared cli box sh1" "$B" create cli sh1 --shared
    expect "list shows sh1 as shared" shared sh -c "$B list | grep sh1"
    expect "sh1 runs as the boxes account" boxes "$B" run sh1 id -un
    fails "the desktop box can't be shared" "$B" create desktop shd --shared
    check "stop sh1" "$B" stop sh1
    check "start sh1" "$B" start sh1
    check "remove sh1" "$B" rm --purge sh1
    fails "sh1 is gone" "$B" exists sh1
    fails "doas runs nothing else as boxes" doas -n -u boxes /bin/sh -c true
fi

# --- rm keeps files, --purge deletes them -------------------------------------
check "rm g1 (files kept)" "$B" rm g1
if [ -d "$DATA/g1" ]; then ok "rm keeps ~/.boxes/g1"; else bad "rm deleted ~/.boxes/g1"; fi
check "remove every box" "$B" rm --purge c1 g1 v1 d1 md1 sk1 s-debian-bookworm-slim s-fedora-latest \
    s-archlinux-latest s-alpine-latest s2-debian plain nodef
for b in c1 g1 d1 nodef; do
    if [ ! -e "$DATA/$b" ]; then ok "--purge deleted ~/.boxes/$b"; else bad "--purge left ~/.boxes/$b"; fi
done
expect "list is empty" empty sh -c "$B list | sed 1d | grep -q . || echo empty"
if ! grep -q " $DATA/" /proc/self/mounts; then ok "no layer is left mounted"; else bad "layers are left mounted"; fi

echo "boxes end-to-end: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
