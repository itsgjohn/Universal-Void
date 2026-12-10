#!/bin/sh
# Library for matching devices to kernel modules and modules to firmware files.
# Sourced by firmware-prune (and the live ISO's firmware loader); defines
# functions only, with no side effects. POSIX sh.
#
# ROOT is the system whose kernel modules and firmware are read ("" or "/" for
# the running one). The present hardware is always read from FW_SYSFS.
#   FW_SYSFS    sysfs root to read device modaliases from (default /sys)
#   FW_MODINFO  modinfo command (default modinfo); tests use a stub
# Module names are printed with "-" turned into "_", as the kernel does.

FW_SYSFS=${FW_SYSFS:-/sys}
FW_MODINFO=${FW_MODINFO:-modinfo}

# Awk functions shared by the awk programs below (each starts with
# awk "$_FW_AWK"'...'):
#   glob2re(g, tail)  anchored regex for the glob g (* ? [..] [!..]), with the
#                     regex TAIL (default none) before the final $
#   modname(p)        module name of a modules.dep style path or a name:
#                     directory, .ko suffix and trailing ":" removed, "-" -> "_"
#   via(n)            n with a leading directory symlink replaced by its
#                     target, until n exists or no prefix is a symlink; uses
#                     the globals have (existing paths) and link (path -> target)
_FW_AWK='
function glob2re(g, tail,   r, i, n, c, j) {
    r = "^"; n = length(g)
    for (i = 1; i <= n; i++) {
        c = substr(g, i, 1)
        if (c == "*") r = r ".*"
        else if (c == "?") r = r "."
        else if (c == "[" && (j = index(substr(g, i + 1), "]")) > 0) {
            c = substr(g, i + 1, j - 1)
            if (substr(c, 1, 1) == "!") c = "^" substr(c, 2)
            r = r "[" c "]"; i += j
        } else if (index("\\.+()^$|{}[]/", c)) r = r "\\" c
        else r = r c
    }
    return r tail "$"
}
function modname(p) {
    sub(/:$/, "", p); sub(/.*\//, "", p); sub(/\.ko.*/, "", p)
    gsub(/-/, "_", p)
    return p
}
function via(n,   g, k, a, i, pre, found) {
    for (g = 0; g < 8 && !(n in have); g++) {
        k = split(n, a, "/"); pre = ""; found = 0
        for (i = 1; i < k; i++) {
            pre = pre (i > 1 ? "/" : "") a[i]
            if (pre in link) { n = link[pre] substr(n, length(pre) + 1); found = 1; break }
        }
        if (!found) break
    }
    return n
}
'

# fw_dir ROOT: the firmware directory of ROOT.
fw_dir() {
    printf '%s/usr/lib/firmware\n' "${1%/}"
}

# fw_kernels ROOT: the kernel versions installed in ROOT that have a
# modules.alias, one per line.
fw_kernels() {
    for _d in "${1%/}"/usr/lib/modules/*/; do
        [ -f "${_d}modules.alias" ] || continue
        _d=${_d%/}
        printf '%s\n' "${_d##*/}"
    done
}

# fw_modaliases [BUS...]: modaliases of the devices present on these buses
# (default: pci usb), sorted and unique.
fw_modaliases() {
    [ $# -gt 0 ] || set -- pci usb
    for _bus; do
        for _f in "$FW_SYSFS/bus/$_bus/devices"/*/modalias; do
            [ -r "$_f" ] && cat "$_f"
        done
    done | sort -u
}

# fw_alias_files ROOT VER: the alias files of a kernel (modules.alias, and
# modules.builtin.alias if the kernel has one).
fw_alias_files() {
    _m=${1%/}/usr/lib/modules/$2
    for _f in "$_m/modules.alias" "$_m/modules.builtin.alias"; do
        [ -f "$_f" ] && printf '%s\n' "$_f"
    done
}

# fw_match ROOT VER: reads modaliases on stdin and prints the modules whose
# aliases (glob patterns) match any of them, sorted and unique.
fw_match() {
    # shellcheck disable=SC2046 # one path per line, no spaces
    awk "$_FW_AWK"'
    FILENAME == "-" {
        if ($0 == "") next
        b = $0; sub(/:.*/, "", b)
        nd[b]++; dev[b, nd[b]] = $0
        next
    }
    $1 == "alias" && NF >= 3 {
        b = $2; sub(/:.*/, "", b)
        if (!(b in nd)) next
        re = glob2re($2, "")
        for (i = 1; i <= nd[b]; i++)
            if (dev[b, i] ~ re) { print modname($3); break }
    }
    ' - $(fw_alias_files "$1" "$2") | sort -u
}

# fw_module_firmware ROOT VER: reads module names on stdin and prints the
# firmware names they declare (modinfo -F firmware), sorted and unique. Some
# names are glob patterns (e.g. ath11k/WCN6855/hw2.0/*).
fw_module_firmware() {
    xargs "$FW_MODINFO" -b "${1:-/}" -k "$2" -F firmware 2>/dev/null | sort -u
    return 0
}

# fw_tree ROOT: every file and symlink under ROOT's firmware directory, one
# per line as "f<TAB>path" or "l<TAB>path<TAB>target", paths relative to the
# firmware directory. Link targets are resolved to the same form (an absolute
# target outside /usr/lib/firmware is kept as it is).
fw_tree() {
    _fw=$(fw_dir "$1")
    [ -d "$_fw" ] || return 0
    (
        cd "$_fw" || exit 0
        find . -type f | awk '{ sub(/^\.\//, ""); print "f\t" $0 }'
        find . -type l | sed 's|^\./||' | while IFS= read -r _p; do
            printf 'l\t%s\t%s\n' "$_p" "$(readlink "$_p")"
        done
    ) | fw_links
}

# fw_links: reads fw_tree lines with raw link targets on stdin ("f<TAB>path",
# "l<TAB>path<TAB>readlink target") and prints them with each target resolved
# to a path relative to the firmware directory, sorted. Also used for the live
# ISO's firmware manifest, whose targets are absolute.
fw_links() {
    awk -F '\t' -v OFS='\t' '
    function clean(p,   n, a, i, out, k, s) {
        n = split(p, a, "/"); k = 0
        for (i = 1; i <= n; i++) {
            if (a[i] == "" || a[i] == ".") continue
            if (a[i] == "..") { if (k > 0) k--; continue }
            out[++k] = a[i]
        }
        s = ""
        for (i = 1; i <= k; i++) s = s (i > 1 ? "/" : "") out[i]
        return s
    }
    $1 == "f" { print "f", $2; next }
    $1 == "l" {
        t = $3
        if (substr(t, 1, 18) == "/usr/lib/firmware/") t = clean(substr(t, 19))
        else if (substr(t, 1, 1) != "/") {
            d = $2; if (!sub(/\/[^\/]*$/, "", d)) d = ""
            t = clean(d "/" t)
        }
        print "l", $2, t
    }' | sort
}

# fw_select TREE NAMES: the paths in TREE (fw_tree output, plus fw_gone
# entries) that the firmware names in the file NAMES refer to: the
# name itself, or with a .zst or .xz suffix, or every match of a glob name;
# then, transitively, the targets of selected symlinks. Names and targets are
# followed through directory symlinks (nvidia/ga103/gsp -> ../ga102/gsp).
# Sorted and unique.
fw_select() {
    awk -F '\t' "$_FW_AWK"'
    function pick(p) {
        p = via(p)
        while ((p in have) && !(p in sel)) {
            sel[p] = 1
            if (!(p in link)) break
            p = via(link[p])
        }
    }
    FNR == NR {
        have[$2] = 1; np++; path[np] = $2
        if ($3 != "") link[$2] = $3
        next
    }
    $0 == "" { next }
    /[*?]/ {
        re = glob2re(via($0), "(\\.zst|\\.xz)?")
        for (i = 1; i <= np; i++) if (path[i] ~ re) pick(path[i])
        next
    }
    { pick($0); pick($0 ".zst"); pick($0 ".xz") }
    END { for (p in sel) print p }
    ' "$1" "$2" | sort
}

# fw_dangling TREE DROP: the symlinks in TREE, not listed in the file DROP,
# that would dangle once the paths in DROP are deleted: a link to a dropped
# file (or to another such link), or to a directory whose files are all
# dropped. Sorted.
fw_dangling() {
    awk -F '\t' "$_FW_AWK"'
    FNR == NR {
        np++; path[np] = $2; have[$2] = 1
        if ($3 != "") link[$2] = $3
        next
    }
    { drop[$0] = 1 }
    END {
        do {
            more = 0
            for (l in link) {
                if (l in drop) continue
                t = via(link[l])
                if (t in have) dead = (t in drop)
                else {
                    any = 0; alive = 0
                    for (i = 1; i <= np && !alive; i++)
                        if (index(path[i], t "/") == 1) { any = 1; if (!(path[i] in drop)) alive = 1 }
                    dead = any && !alive
                }
                if (dead) { drop[l] = 1; out[l] = 1; more = 1 }
            }
        } while (more)
        for (l in out) print l
    }' "$1" "$2" | sort
}

# fw_pattern TREE: reads firmware paths on stdin and prints noextract lines
# (xbps.d(5)) matching exactly these paths (fnmatch special characters are
# escaped). A path that is a symlink in TREE also gets a comment line
# "#link<TAB>path<TAB>target", so fw_gone can still follow it once deleted.
fw_pattern() {
    awk -F '\t' '
    FNR == NR { if ($3 != "") link[$2] = $3; next }
    $0 == "" { next }
    {
        e = $0; gsub(/[][*?\\]/, "\\\\&", e)
        print "noextract=/usr/lib/firmware/" e
        if ($0 in link) print "#link\t" $0 "\t" link[$0]
    }' "$1" -
}

# fw_gone FILE: the firmware paths named by the noextract lines of FILE (a
# configuration written by fw_pattern), as fw_tree lines: "l<TAB>path<TAB>
# target" for symlinks, "g<TAB>path" for the rest.
fw_gone() {
    [ -f "$1" ] || return 0
    awk -F '\t' -v OFS='\t' '
    $1 == "#link" && NF == 3 { link[$2] = $3; next }
    substr($0, 1, 28) == "noextract=/usr/lib/firmware/" {
        p = substr($0, 29); gsub(/\\/, "\001", p); gsub(/\001\001/, "\\", p); gsub(/\001/, "", p)
        n++; path[n] = p
    }
    END {
        for (i = 1; i <= n; i++)
            if (path[i] in link) print "l", path[i], link[path[i]]
            else print "g", path[i]
    }' "$1"
}

# fw_whence ROOT: the firmware files linux-firmware's WHENCE file attributes
# to drivers, as "module<TAB>path" lines (paths relative to the firmware
# directory), sorted and unique. Every File:, RawFile: and Link: path (the
# link itself) goes under the Driver: names above it in its block; a Driver:
# line after files starts a new set. Driver names have "-" turned into "_"
# and "a/b" split into a and b; a name that is no module (e.g. "DFU") simply
# matches nothing. Prints nothing if ROOT has no WHENCE.
fw_whence() {
    _w=${1%/}/usr/share/licenses/linux-firmware/WHENCE
    [ -f "$_w" ] || return 0
    awk -v OFS='\t' '
    /^---------/ { nd = 0; files = 0; next }
    /^Driver:/ {
        if (files) { nd = 0; files = 0 }
        d = $2; gsub(/-/, "_", d)
        k = split(d, a, "/")
        for (i = 1; i <= k; i++) if (a[i] != "") drv[++nd] = a[i]
        next
    }
    /^(File|RawFile|Link):/ {
        p = $0; sub(/^[A-Za-z]*:[ \t]*/, "", p)
        if (substr($0, 1, 5) == "Link:") {
            sub(/[ \t]*->.*/, "", p)
            gsub(/\\\\/, "\001", p); gsub(/\\/, "", p); gsub(/\001/, "\\", p)
        } else {
            sub(/[ \t]+$/, "", p)
            if (p ~ /^".*"$/) p = substr(p, 2, length(p) - 2)
        }
        files++
        if (p != "") for (i = 1; i <= nd; i++) print drv[i], p
    }' "$_w" | LC_ALL=C sort -u
}

# fw_users ROOT VER: the reverse of modules.dep, transitive: "module<TAB>user"
# for every module and each module that needs it, directly or not, including
# the module itself (built-in modules too). Sorted and unique.
fw_users() {
    _m=${1%/}/usr/lib/modules/$2
    for _f in "$_m/modules.dep" "$_m/modules.builtin"; do
        [ -f "$_f" ] && cat "$_f"
    done | awk -v OFS='\t' "$_FW_AWK"'
    NF == 0 { next }
    {
        m = modname($1); mods[m] = 1
        for (i = 2; i <= NF; i++) dep[m, ++nd[m]] = modname($i)
    }
    END {
        for (m in mods) {
            split("", seen); seen[m] = 1; sp = 1; stack[1] = m
            print m, m
            while (sp > 0) {
                x = stack[sp--]
                for (i = 1; i <= nd[x]; i++) {
                    d = dep[x, i]
                    if (d in seen) continue
                    seen[d] = 1; stack[++sp] = d
                    print d, m
                }
            }
        }
    }' | sort -u
}

# fw_classify ROOT VER PRESENT: "module<TAB>keep" or "module<TAB>drop"
# for every module of a kernel (those of fw_users and of the alias files). PRESENT is a file of the modules of the devices present; the
# keep set is them, their dependencies and their users. A module is judged
# with its users (ath11k with ath11k_pci, btintel with btusb): it is "drop"
# only if that group has a PCI alias, and no USB or other (acpi, platform,
# of, sdio, i2c...) alias, and no module in the keep set. When unsure, keep.
fw_classify() {
    _cu=$(mktemp) || return 1
    fw_users "$1" "$2" >"$_cu"
    # shellcheck disable=SC2046 # one path per line, no spaces
    awk -F '[ \t]+' -v OFS='\t' -v pf="$3" -v uf="$_cu" "$_FW_AWK"'
    FILENAME == pf { if ($1 != "") pres[$1] = 1; next }
    FILENAME == uf {
        if (NF < 2) next
        known[$1] = 1; known[$2] = 1
        usr[$1, ++nu[$1]] = $2
        if ($2 in pres) inkeep[$1] = 1
        if ($1 in pres) inkeep[$2] = 1
        next
    }
    $1 == "alias" && NF >= 3 {
        m = modname($3); known[m] = 1
        if (substr($2, 1, 4) == "pci:") pci[m] = 1
        else other[m] = 1
    }
    END {
        for (m in pres) inkeep[m] = 1
        for (m in known) {
            keep = (m in inkeep) || (m in other); p = (m in pci)
            for (i = 1; i <= nu[m] && !keep; i++) {
                u = usr[m, i]
                if ((u in inkeep) || (u in other)) keep = 1
                if (u in pci) p = 1
            }
            print m, (keep || !p) ? "keep" : "drop"
        }
    }' "$3" "$_cu" $(fw_alias_files "$1" "$2") | sort
    rm -f "$_cu"
}

# fw_names ROOT VER PRESENT WHENCE: "keep<TAB>name" or "drop<TAB>name" for
# the firmware names of every module of a kernel, by its fw_classify class:
# those the module declares (fw_module_firmware) and those WHENCE gives its
# driver. WHENCE is a file of fw_whence output ("module<TAB>path"). A WHENCE
# driver that is no module prints nothing.
fw_names() {
    _nc=$(mktemp) || return 1
    fw_classify "$1" "$2" "$3" >"$_nc"
    for _k in keep drop; do
        awk -F '\t' -v k="$_k" '$2 == k { print $1 }' "$_nc" |
            fw_module_firmware "$1" "$2" | awk -v k="$_k" -v OFS='\t' '{ print k, $0 }'
    done
    awk -F '\t' -v OFS='\t' 'FNR == NR { c[$1] = $2; next } $1 in c { print c[$1], $2 }' "$_nc" "$4"
    rm -f "$_nc"
}

# fw_prune_plan ROOT OUTDIR: decides what firmware-prune does and writes the
# result as plain lists into OUTDIR (it must exist; the lists are also the
# scratch space). Changes nothing else. Returns 1 if ROOT has no kernel modules.
#   delete    files on disk to remove
#   restore   files pruned before that are wanted again (need a reinstall)
#   keep      files kept because a module that stays owns them
#   drop      every file the configuration lists (on disk or already gone)
#   patterns  the noextract lines for drop (empty when drop is empty)
#   tree      fw_tree of ROOT plus the files pruned before (type g)
#   on-disk   the files on disk
# Per kernel, fw_names classifies every module (fw_classify): "drop" only for
# a module that, with the modules using it, drives nothing but PCI devices
# and none of them is present. Its firmware names (those it declares, and
# those WHENCE gives its driver) are "drop" names; those of every other
# module are "keep" names. Files of no module (WHENCE drivers that are no
# module, files WHENCE does not list) are in neither, so they stay. A name
# kept by any kernel is kept.
fw_prune_plan() {
    _pr=${1%/}
    _po=$2
    _pk=$(fw_kernels "$_pr")
    [ -n "$_pk" ] || return 1
    fw_modaliases >"$_po/devices"
    fw_whence "$_pr" >"$_po/whence"
    : >"$_po/names"
    for _pv in $_pk; do
        fw_match "$_pr" "$_pv" <"$_po/devices" >"$_po/present"
        fw_names "$_pr" "$_pv" "$_po/present" "$_po/whence" >>"$_po/names"
    done
    awk -F '\t' '$1 == "keep" { print $2 }' "$_po/names" >"$_po/keep-names"
    awk -F '\t' '$1 == "drop" { print $2 }' "$_po/names" >"$_po/drop-names"

    # The files: those on disk, plus those pruned before (type g, gone).
    fw_tree "$_pr" >"$_po/tree"
    cut -f2 "$_po/tree" | sort >"$_po/on-disk"
    fw_gone "$_pr/etc/xbps.d/90-firmware-prune.conf" | sort -u |
        awk -F '\t' 'FNR == NR { d[$0] = 1; next } !($2 in d)' "$_po/on-disk" - >>"$_po/tree"

    fw_select "$_po/tree" "$_po/keep-names" >"$_po/keep"
    fw_select "$_po/tree" "$_po/drop-names" | comm -23 - "$_po/keep" >"$_po/drop0"

    # Symlinks to what is dropped would dangle: drop them too. The rest is kept.
    fw_dangling "$_po/tree" "$_po/drop0" | sort -u - "$_po/drop0" >"$_po/drop"
    cut -f2 "$_po/tree" | sort | comm -23 - "$_po/drop" >"$_po/kept-all"

    comm -12 "$_po/drop" "$_po/on-disk" >"$_po/delete"
    comm -23 "$_po/kept-all" "$_po/on-disk" >"$_po/restore"
    fw_pattern "$_po/tree" <"$_po/drop" >"$_po/patterns"
}
