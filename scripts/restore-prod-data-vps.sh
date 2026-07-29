#!/usr/bin/env bash
# VPS дээр АЛЬ ХЭДИЙН native (Docker-гүй) ажиллаж буй Postgres дотор буй
# хуучин "zunailbar" database-ийг docker-compose-оор ажиллаж буй шинэ
# Postgres container руу шилжүүлнэ.
#
# Юу хийдэг вэ:
#   1. Host дээрх native postgres-с (`sudo -u postgres pg_dump`) хуучин
#      database-г custom-format dump болгож авна (--no-owner --no-acl тул
#      docker container доторх roles(zunailbar)-той таарахгүй байх асуудал
#      огт гарахгүй).
#   2. Dump-ыг `zu-postgres` container руу хуулж, ШИНЭ, тусдаа database
#      болгож pg_restore хийнэ (одоо байгаа "zu-nailbar"-д ХАМГИЙН АНХ
#      хүрэхгүй — аюулгүй, revert хийх боломжтой).
#   3. backend-г зогсооно.
#   4. Одоогийн "zu-nailbar" (migration-той, гэхдээ өгөгдөлгүй/тест) db-г
#      "zu-nailbar_empty" болгоно (устгахгүй, нөөцөд үлдэнэ).
#   5. Шинээр орж ирсэн db-г "zu-nailbar" болгож нэрлэнэ.
#   6. backend/migrations/*.sql-г дахин ажиллуулж (channel багана, огноон
#      дээр суурилсан schedule гэх мэт) бодит өгөгдөл дээр гүйцээнэ.
#      Зарим migration аль хэдийн байгаа тул "already exists" гарч болзошгүй
#      — ЭНЭ НОРМАЛ (ON_ERROR_STOP ашиглаагүй тул зогсохгүй).
#   7. backend-г дахин асаана.
#
# Ашиглах (энэ script-ийг docker compose ажиллаж буй ХАМАГ VPS дээр,
# zu-platform repo-ийн root-с ажиллуулна):
#   sudo ./scripts/restore-prod-data-vps.sh zunailbar
#
# Шаардлага:
#   - docker compose-ийн postgres service ажиллаж байх ёстой.
#   - native postgres-руу `sudo -u postgres psql` хандах эрхтэй байх ёстой.

set -euo pipefail
cd "$(dirname "$0")/.."

SRC_DB="${1:?Ашиглах: sudo ./scripts/restore-prod-data-vps.sh <native-db-нэр>}"
TMP_DB="${SRC_DB}_incoming"

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

DB_USER="${DB_USER:-zunailbar}"
DB_NAME="${DB_NAME:-zu-nailbar}"
DUMP_PATH="/tmp/${SRC_DB}_$(date +%Y%m%d%H%M%S).dump"

echo "→ (1/7) Native postgres-с \"$SRC_DB\"-г dump хийж байна..."
sudo -u postgres pg_dump -Fc --no-owner --no-acl -d "$SRC_DB" -f "$DUMP_PATH"

echo "→ (2/7) Dump-ыг zu-postgres container руу хуулж байна..."
docker compose cp "$DUMP_PATH" postgres:/tmp/incoming.dump

echo "→ (3/7) Container дотор шинэ түр db (\"$TMP_DB\") үүсгэж, сэргээж байна..."
docker compose exec -T postgres psql -U "$DB_USER" -d postgres -v ON_ERROR_STOP=1 \
  -c "DROP DATABASE IF EXISTS \"$TMP_DB\";"
docker compose exec -T postgres psql -U "$DB_USER" -d postgres -v ON_ERROR_STOP=1 \
  -c "CREATE DATABASE \"$TMP_DB\";"
docker compose exec -T postgres pg_restore --no-owner --no-acl \
  -U "$DB_USER" -d "$TMP_DB" /tmp/incoming.dump || true
# ^ pg_restore зарим "does not exist" төрлийн warning өгч болзошгүй ч
#   (жишээ COMMENT ON EXTENSION) ихэвчлэн үл хортой тул script зогсохгүй.

echo "→ (4/7) backend-г зогсоож байна..."
docker compose stop backend >/dev/null 2>&1 || true

echo "→ (5/7) Одоогийн \"$DB_NAME\"-г нөөцөд авч, шинэ өгөгдлийг оронд нь тавьж байна..."
docker compose exec -T postgres psql -U "$DB_USER" -d postgres -v ON_ERROR_STOP=1 \
  -c "ALTER DATABASE \"$DB_NAME\" RENAME TO \"${DB_NAME}_empty\";"
docker compose exec -T postgres psql -U "$DB_USER" -d postgres -v ON_ERROR_STOP=1 \
  -c "ALTER DATABASE \"$TMP_DB\" RENAME TO \"$DB_NAME\";"

echo "→ (6/7) Migrations-г бодит өгөгдөл дээр ажиллуулж байна (already exists — хэвийн)..."
for f in backend/migrations/*.sql; do
  echo "  → $f"
  docker compose exec -T postgres psql -U "$DB_USER" -d "$DB_NAME" < "$f" || true
done

echo "→ (7/7) backend-г дахин асааж байна..."
docker compose up -d backend

echo "✓ Сэргээлт дууслаа."
echo "  Хуучин (хоосон) db нөөцөд: \"${DB_NAME}_empty\" — бүх зүйл зөв бол дараа нь:"
echo "    docker compose exec postgres psql -U \"$DB_USER\" -d postgres -c 'DROP DATABASE \"${DB_NAME}_empty\";'"
echo "  Host дээрх dump файлыг устгаж болно: rm \"$DUMP_PATH\""
