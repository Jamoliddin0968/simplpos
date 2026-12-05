#!/bin/sh
# Har 24 soatda butun bazani (public + barcha do'kon sxemalari) siqib saqlaydi, eski nusxalarni o'chiradi.
set -e
while true; do
  file="/backups/pos-$(date +%Y%m%d-%H%M).sql.gz"
  if pg_dump --no-owner | gzip > "$file.tmp"; then
    mv "$file.tmp" "$file"
    echo "Zaxira: $file"
  else
    rm -f "$file.tmp"
    echo "Zaxira XATO" >&2
  fi
  find /backups -name 'pos-*.sql.gz' -mtime +"${KEEP_DAYS:-14}" -delete
  sleep 86400
done
