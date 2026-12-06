FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app

# Faqat ishga tushirish bog'liqliklari (pytest va boshqa dev paketlar — requirements-dev.txt)
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Ilova root bo'lmagan `app` foydalanuvchisi nomidan ishlaydi: entrypoint volume egasini
# to'g'rilagach huquqlarni tushiradi (setpriv — util-linux, slim image'da bor)
RUN useradd --system --uid 10001 --home-dir /app app

COPY . .
RUN chmod +x deploy-entrypoint.sh && mkdir -p /app/staticfiles && chown app:app /app/staticfiles

EXPOSE 8000
ENTRYPOINT ["./deploy-entrypoint.sh"]
