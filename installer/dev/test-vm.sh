#!/bin/sh
# test-vm.sh: tests how `vm start` (system/boxes/helpers/vm) picks the guest's
# screen, with a fake QEMU, so no GPU, KVM or desktop is needed:
# the GPU-backed screen (virtio-vga-gl, gl=on) when the box can use the GPU,
# the CPU-drawn one (virtio-vga) when it can't or when QEMU stops with GL.
#   sh installer/dev/test-vm.sh
# Needs python3 (the fake QEMU opens its QMP socket with it) and qemu-img.
set -u
here=$(cd "$(dirname "$0")" && pwd)
VM=$here/../../system/boxes/helpers/vm
t=$(mktemp -d)
trap 'rm -rf "${t:?}"' EXIT INT TERM
passed=0 failed=0
ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { failed=$((failed + 1)); echo "FAIL $1"; printf '%s\n' "$2" | sed 's/^/     | /'; }

cat >"$t/qemu" <<'Q'
#!/bin/sh
case "$*" in
  *"-device help"*) echo 'name "virtio-vga", bus PCI'
                    [ "${FAKE_NO_GL:-0}" = 1 ] || echo 'name "virtio-vga-gl", bus PCI'; exit 0 ;;
  *"-display help"*) printf 'Available display backend types:\nnone\ngtk\n'; exit 0 ;;
esac
echo "$*" >>"$FAKE_LOG"
case "$*" in *gl=on*) if [ "${FAKE_GL_FAIL:-0}" = 1 ]; then echo "egl: no drm render node" >&2; exit 1; fi ;; esac
pid='' qmp=''
while [ $# -gt 0 ]; do
  case $1 in -pidfile) pid=$2; shift ;; -qmp) qmp=${2#unix:}; qmp=${qmp%%,*}; shift ;; esac
  shift
done
echo $$ >"$pid"
python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$qmp"
sleep 30
Q
chmod +x "$t/qemu"

export VM_DIR="$t/vms" VM_QEMU="$t/qemu" FAKE_LOG="$t/log" WAYLAND_DISPLAY=wayland-test
mkdir -p "$VM_DIR"
sh "$VM" create t --disk 1G >/dev/null 2>&1 || { echo "FAIL vm create"; exit 1; }

# case NAME WANT_IN_ARGS UNWANTED_IN_ARGS WANT_IN_OUTPUT ENV... -- ARGS...
case_() {
  name=$1 want=$2 unwanted=$3 say=$4; shift 4
  envs=''
  while [ "$1" != -- ]; do envs="$envs $1"; shift; done
  shift
  : >"$FAKE_LOG"
  # shellcheck disable=SC2086 # envs is a list of words
  out=$(env $envs sh "$VM" start t "$@" 2>&1)
  args=$(cat "$FAKE_LOG")
  sh "$VM" stop t --force >/dev/null 2>&1
  last=$(tail -n 1 "$FAKE_LOG")
  [ -n "$args" ] || last=''
  good=yes
  case $last in *"$want"*) ;; *) good=no ;; esac
  if [ -n "$unwanted" ]; then case $last in *"$unwanted"*) good=no ;; esac; fi
  case $out in *"$say"*) ;; *) good=no ;; esac
  if [ "$good" = yes ]; then ok "$name"; else bad "$name" "output: $out
qemu runs: $args"; fi
}

# vm looks for render nodes where VM_RENDER_NODES says; /dev/null is a
# character device anyone can open, so it stands in for one.
Y=VM_RENDER_NODES=/dev/null
N=VM_RENDER_NODES=/no/such/renderD128
case_ "GPU usable: virtio-vga-gl with gl=on" "-display gtk,gl=on -vga none -device virtio-vga-gl" "" \
  "draws with the GPU" "$Y" --
case_ "GL stops QEMU at start: falls back to virtio-vga" "-display gtk -device virtio-vga" "gl=on" \
  "did not start with the GPU" "$Y" FAKE_GL_FAIL=1 --
case_ "no render node: virtio-vga" "-display gtk -device virtio-vga" "gl=on" "in a window" "$N" --
case_ "QEMU without virtio-vga-gl: virtio-vga" "-display gtk -device virtio-vga" "gl=on" "in a window" \
  "$Y" FAKE_NO_GL=1 --
case_ "--gpu off: virtio-vga" "-display gtk -device virtio-vga" "gl=on" "in a window" "$Y" -- --gpu off
case_ "VM_GPU=off: virtio-vga" "-display gtk -device virtio-vga" "gl=on" "in a window" "$Y" VM_GPU=off --
case_ "headless: no window, no GPU" "-display none -device virtio-vga" "gl=on" "no window" "$Y" -- --headless
case_ "--gpu on, GL stops QEMU: no fallback, error" "gl=on" "" "did not start" "$Y" FAKE_GL_FAIL=1 -- --gpu on
case_ "--gpu on, no render node: refuses" "" "" "can't give 't' the GPU" "$N" -- --gpu on

out=$(sh "$VM" start t --gpu maybe 2>&1)
case $out in *"auto, on or off"*) ok "--gpu maybe is refused" ;; *) bad "--gpu maybe is refused" "$out" ;; esac

echo "passed $passed, failed $failed"
[ "$failed" = 0 ]
