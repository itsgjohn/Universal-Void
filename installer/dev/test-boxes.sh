#!/bin/sh
# test-boxes.sh: an end-to-end test of boxes with real images and rootless
# Podman. It makes cli, gui and vm boxes, runs commands in them, exports a
# command, checks ports on the host's network and on the boxes network,
# upgrades a box and removes everything. Run it as an ordinary user after
# boxes is installed (sh system/boxes/install.sh); it changes your Podman
# containers and ~/.config/boxes, so run it on a test machine (CI).
#   BOXES   the boxes command (default: boxes)
# The commands run inside boxes are quoted on purpose: they expand there.
# shellcheck disable=SC2016
set -u

B=${BOXES:-boxes}
passed=0
failed=0
ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { failed=$((failed + 1)); echo "FAIL $1"; }

# check NAME COMMAND...: runs the command, ok when it exits 0.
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

# serve BOX PORT: a tiny server in BOX answering "pong".
serve() {
    podman exec -d "$1" socat TCP-LISTEN:"$2",fork,reuseaddr SYSTEM:'echo pong'
}

# ask HOST PORT [BOX]: connects (from the host, or from BOX) and prints the
# answer; tries for up to 10 seconds while the server starts.
ask() {
    i=0
    while [ "$i" -lt 10 ]; do
        if [ $# -ge 3 ]; then
            r=$("$B" run "$3" socat -T3 - TCP:"$1":"$2" </dev/null 2>/dev/null) || r=
        else
            r=$(socat -T3 - TCP:"$1":"$2" </dev/null 2>/dev/null) || r=
        fi
        if [ -n "$r" ]; then
            echo "$r"
            return 0
        fi
        sleep 1
        i=$((i + 1))
    done
    return 1
}

echo "== boxes $(command -v "$B")"
"$B" templates

# --- making boxes from the three templates ---------------------------------
check "make cli box" "$B" cli c1
check "make gui box" "$B" gui g1
check "make vm box" "$B" vm v1
expect "list shows the boxes" c1 "$B" list
expect "list shows the gui box" g1 "$B" list
expect "list shows the vm box" v1 "$B" list

# --- running commands in them ----------------------------------------------
expect "cli: runs a command" hello "$B" run c1 echo hello
expect "cli: sees the host at /run/host" packages "$B" run c1 sh -c 'test -d /run/host/usr && echo packages'
expect "cli: same user inside" "$(id -un)" "$B" run c1 id -un
expect "gui: runs a command" hello "$B" run g1 echo hello
expect "gui: sees /media/USER" media "$B" run g1 sh -c "test -d /media/$(id -un) && echo media"
expect "gui: does not see the host" hidden "$B" run g1 sh -c 'test -d /run/host/usr || echo hidden'
expect "vm: runs a command" hello "$B" run v1 echo hello
expect "vm: has the vm command" /usr/local/bin/vm "$B" run v1 sh -c 'command -v vm'
expect "vm: has /dev/kvm" kvm "$B" run v1 sh -c 'test -e /dev/kvm && echo kvm'
check "vm: vm list works" "$B" run v1 vm list
expect "cli: has the on-host helper" /usr/local/bin/on-host "$B" run c1 sh -c 'command -v on-host'
expect "the image has the terminal tools" ok "$B" run c1 sh -c 'for c in fish tmux hx yazi rg fd fzf zoxide bat eza; do command -v $c >/dev/null || { echo "missing $c"; exit 1; }; done; echo ok'

# --- export-bin ------------------------------------------------------------
check "export-bin rg from cli" "$B" export-bin c1 rg
expect "the exported rg runs on the host" ripgrep "$HOME/.local/bin/rg" --version
check "unexport rg" "$B" unexport c1 rg
if [ -e "$HOME/.local/bin/rg" ]; then bad "unexport left ~/.local/bin/rg"; else ok "unexport removed ~/.local/bin/rg"; fi

# --- ports on the host's network -------------------------------------------
check "cli: start a server on 18080" serve c1 18080
expect "host reaches the cli box's port" pong ask 127.0.0.1 18080
expect "gui box reaches the cli box's port" pong ask 127.0.0.1 18080 g1

# --- ports on the boxes network --------------------------------------------
mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/boxes/templates"
printf '%s\n' '# test: a box on the private boxes network' 'network = boxes' \
    >"${XDG_CONFIG_HOME:-$HOME/.config}/boxes/templates/net.box"
check "make a boxes-network box with -p 18081:8080" "$B" net n1 -p 18081:8080
check "make a second boxes-network box" "$B" net n2
check "n1: start a server on 8080" serve n1 8080
expect "host reaches n1's published port" pong ask 127.0.0.1 18081
expect "n2 reaches n1 by name" pong ask n1 8080 n2

# --- upgrade, start, rm ----------------------------------------------------
check "upgrade n1" "$B" upgrade n1
check "n1: start the server again" serve n1 8080
expect "n1 keeps its published port after upgrade" pong ask 127.0.0.1 18081
check "boxes start" "$B" start
check "remove every box" "$B" rm c1 g1 v1 n1 n2
expect "list is empty" empty sh -c "$B list | sed 1d | grep -q . || echo empty"

echo "boxes end-to-end: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
