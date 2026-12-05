# 1) React panelini yig'ish
FROM node:20-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
# API bitta domenda: /api/v1 (CORS kerak emas)
ENV VITE_API_URL=/api/v1
RUN npm run build

# 2) Caddy: panelni beradi, /api va /admin ni backend'ga uzatadi, HTTPS sertifikatini o'zi oladi
FROM caddy:2-alpine
COPY --from=build /app/dist /srv/app
COPY Caddyfile /etc/caddy/Caddyfile
