#!/bin/bash
set -euo pipefail
umask 077
cd -- "$(dirname -- "$0")"
: "${LOGOS_BACKUP_RECIPIENT:?Set the age public recipient}"
: "${LOGOS_BACKUP_REMOTE:?Set the off-host rclone destination}"
: "${RCLONE_CONFIG:?Set the path to the restricted rclone configuration}"
[[ $LOGOS_BACKUP_REMOTE =~ ^[A-Za-z0-9_-]+:.+ ]] || {
  echo "Configure a named rclone remote with an off-host path." >&2
  exit 1
}
dir=${LOGOS_BACKUP_DIR:-/var/backups/logos}
install -d -m 700 "$dir"
tmp=$(mktemp -d "$dir/.backup.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
name="logos-$(date -u +%Y%m%dT%H%M%SZ).dump.age"
compose() { docker compose --env-file .env --env-file images.env "$@"; }
compose exec -T db pg_dump -U logos -d logos -Fc |
  age --recipient "$LOGOS_BACKUP_RECIPIENT" --output "$tmp/$name"
destination="${LOGOS_BACKUP_REMOTE%/}/$name"
rclone copyto --immutable "$tmp/$name" "$destination"
rclone cat "$destination" | cmp - "$tmp/$name"
mv "$tmp/$name" "$dir/$name"
find "$dir" -name 'logos-*.dump.age' -type f -mtime +7 -delete
echo "Verified off-host backup $name"
if [[ -n ${LOGOS_BACKUP_HEARTBEAT_URL:-} ]]; then
  # Read the private monitor URL on stdin so it stays out of process listings.
  valid_url='^https://[^[:space:][:cntrl:]"\\]+$'
  if [[ ! $LOGOS_BACKUP_HEARTBEAT_URL =~ $valid_url ]]; then
    echo "Invalid HTTPS backup monitor URL." >&2
    exit 1
  fi
  if ! status=$(printf 'url = "%s"\n' "$LOGOS_BACKUP_HEARTBEAT_URL" |
    curl --disable --config - --proto '=https' --silent --output /dev/null \
      --max-time 10 --retry 2 --retry-max-time 30 --write-out '%{http_code}') ||
    [[ $status != 2[0-9][0-9] ]]; then
    echo "The verified backup could not be acknowledged by the monitor." >&2
    exit 1
  fi
fi
