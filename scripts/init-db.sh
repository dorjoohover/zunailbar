#!/usr/bin/env bash
# Postgres container-т schema.sql болон migrations/*.sql-г зөв дараалалтай
# (эхлээд schema.sql, дараа нь бүх migration) нэг дор ажиллуулна.
#
# Ашиглах: ./scripts/init-db.sh
# Шаардлага: docker compose-ийн postgres service аль хэдийн ажиллаж байх ёстой
# (`docker compose up -d postgres`).

set -euo pipefail
cd "$(dirname "$0")/.."

# .env-ээс DB_USER/DB_NAME-ийг автоматаар уншина (тэдгээрийг гараар export
# хийх шаардлагагүй болгоно — .env өөрчлөгдвөл энэ script автоматаар дагана).
if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

DB_USER="${DB_USER:-zunailbar}"
DB_NAME="${DB_NAME:-zunailbar}"

echo "→ backend/db/schema.sql"
docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" < backend/db/schema.sql

for f in backend/migrations/*.sql; do
  echo "→ $f"
  docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -f "/dev/stdin" < "$f"
done

echo "✓ DB init done."
