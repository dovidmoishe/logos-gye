#!/bin/bash
set -euo pipefail
umask 077
cd -- "$(dirname -- "$0")"
psql() {
  docker compose --env-file .env --env-file images.env exec -T db \
    psql -U logos -d logos -X -v ON_ERROR_STOP=1 "$@"
}

case "${1:-}" in
  export)
    [[ $# == 3 && $2 =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || exit 2
    # Opening with noclobber also gives the operator a fresh mode-600 file.
    set -o noclobber
    psql --csv -v cutoff="$2" > "$3" <<'SQL'
SELECT email FROM waitlist
WHERE joined_at <= :'cutoff'::timestamptz AND joined_at >= now() - interval '1 year'
ORDER BY email;
SQL
    ;;
  remove)
    [[ $# == 1 ]] || exit 2
    IFS= read -r email
    [[ -n $email && ${#email} -le 254 ]] || exit 2
    email_hex=$(printf '%s' "$email" | od -An -v -tx1 | tr -d '[:space:]')
    printf "DELETE FROM waitlist WHERE email = lower(trim(convert_from(decode('%s', 'hex'), 'UTF8')));\n" "$email_hex" | psql
    ;;
  clear-notified)
    [[ $# == 2 && $2 =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || exit 2
    psql -v cutoff="$2" <<'SQL'
DELETE FROM waitlist WHERE joined_at <= :'cutoff'::timestamptz;
SQL
    ;;
  *)
    echo "Usage: $0 export UTC_CUTOFF CSV_PATH | remove < VERIFIED_EMAIL_FILE | clear-notified UTC_CUTOFF" >&2
    exit 2
    ;;
esac
