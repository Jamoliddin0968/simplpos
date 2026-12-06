#!/bin/sh
# Konteyner ishga tushganda: statik fayllar, barcha sxemalar migratsiyasi (public + har do'kon), gunicorn.
set -e

# Root sifatida boshlansa: avvalgi (root nomidan yaratilgan) volume egasini to'g'rilab,
# qolgan hamma narsani root bo'lmagan `app` foydalanuvchisi nomidan ishga tushiradi.
if [ "$(id -u)" = "0" ]; then
  chown -R app:app /app/staticfiles
  exec setpriv --reuid=app --regid=app --init-groups "$0" "$@"
fi

python manage.py collectstatic --noinput --verbosity 0
python manage.py migrate_shops
# Yangi do'kon ochish (sxema + jadvallar) bir necha soniya-daqiqa olishi mumkin — timeout katta
exec gunicorn config.wsgi:application \
  --bind 0.0.0.0:8000 \
  --workers "${GUNICORN_WORKERS:-3}" \
  --timeout "${GUNICORN_TIMEOUT:-180}" \
  --access-logfile -
