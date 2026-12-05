#!/bin/sh
# Konteyner ishga tushganda: statik fayllar, barcha sxemalar migratsiyasi (public + har do'kon), gunicorn.
set -e
python manage.py collectstatic --noinput --verbosity 0
python manage.py migrate_shops
# Yangi do'kon ochish (sxema + jadvallar) bir necha soniya-daqiqa olishi mumkin — timeout katta
exec gunicorn config.wsgi:application \
  --bind 0.0.0.0:8000 \
  --workers "${GUNICORN_WORKERS:-3}" \
  --timeout "${GUNICORN_TIMEOUT:-180}" \
  --access-logfile -
