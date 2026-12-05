# SimplPOS Website

Отдельное приложение React + Vite с Ant Design. Русская версия открывается по `/`, узбекская по `/uz/`. Тексты и цены находятся в `src/copy.json` и `src/main.jsx`.

## Локальный запуск

1. Запустите Django на `127.0.0.1:8000` с настройками из `backend/README.md` и выполните `python manage.py migrate`.
2. В каталоге `website` выполните `npm ci` и `npm run dev`.
3. Откройте `http://localhost:5174/`. Vite перенаправляет `/api` в локальный Django.

## Развёртывание

Выполните `npm ci` и `npm run build`. Загрузите содержимое `dist/` на статический хостинг, который отдаёт `index.html` в каталогах. При публикации сайта на отдельном домене есть два варианта подключения API.

- Задайте `VITE_API_ORIGIN=https://api.example.com` при сборке и добавьте точный HTTPS origin сайта в `CORS_ALLOWED_ORIGINS` Django.
- Оставьте `VITE_API_ORIGIN` пустым и настройте проксирование `/api/` с домена сайта в Django.

Форма отправляет JSON на `POST /api/v1/demo-requests/`. Заявки хранятся в Django и доступны сотрудникам с соответствующими правами по адресу `/admin/core/demorequest/`.
