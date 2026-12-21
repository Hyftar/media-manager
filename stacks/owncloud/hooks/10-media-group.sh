# Sourced as root by the image's `server` script, right before Apache starts.
#
# Apache drops to www-data and resets its supplementary groups from
# /etc/group, losing the media group that `group_add` gives the container. Put
# www-data in that group so the web UI can open /mnt/intake and /mnt/media.
# The server script runs with `set -eo pipefail`, and getent exits 2 when the
# group doesn't exist yet: don't let that abort the container start.
media_group=$(getent group "${MEDIA_GID}" | cut -d: -f1) || true
if [[ -z "${media_group}" ]]; then
  groupadd --gid "${MEDIA_GID}" media
  media_group=media
fi
usermod --append --groups "${media_group}" www-data
unset media_group
