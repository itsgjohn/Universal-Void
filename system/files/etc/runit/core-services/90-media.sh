# shellcheck shell=sh
# 90-media.sh: sourced by runit at boot (stage 1). Drives and phones of the
# person logged in appear under /media/<user>, also inside running boxes:
#   - / is made a shared mount (without systemd it is private), so a disk
#     mounted later shows up in boxes that already run
#   - udisks mounts drives under /run/media/<user>; /media is a bind of
#     /run/media that shares new mounts, so they show in both places
#   - /run/media/<user> belongs to its person (mode 0700), so void-automount
#     can mount phones in it too
# An account made after this boot gets its folder at the next boot; until
# then udisks makes one for drives (root's, so phones are skipped).

if command -v msg >/dev/null 2>&1; then
    msg "Preparing /media for drives and phones..."
fi
mount --make-rshared /
mkdir -p /run/media /media
if ! mountpoint -q /run/media; then
    mount --bind /run/media /run/media
fi
mount --make-shared /run/media
if ! mountpoint -q /media; then
    mount --bind /run/media /media
fi
while IFS=: read -r _m_name _m_pw _m_uid _m_gid _m_rest; do
    case $_m_uid in
    '' | *[!0-9]*) continue ;;
    esac
    [ "$_m_uid" -ge 1000 ] && [ "$_m_uid" -lt 60000 ] || continue
    mkdir -p "/run/media/$_m_name"
    chown "$_m_uid:$_m_gid" "/run/media/$_m_name"
    chmod 0700 "/run/media/$_m_name"
done </etc/passwd
unset _m_name _m_pw _m_uid _m_gid _m_rest
