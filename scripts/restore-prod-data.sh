#!/usr/bin/env bash
# Бодит (амьдрал дээрх) өгөгдлийг pg_dumpall cluster dump файлаас
# docker-compose-оор ажиллаж буй Postgres руу оруулна.
#
# Юу хийдэг вэ:
#   1. Dump файл дотор буй roles (dorjoo, hover_poker, paybot, postgres) болон
#      "zun" нэртэй database-г (schema + өгөгдөл хамт) шинэ, тусдаа
#      database болгож дотогш оруулна — одоо байгаа "zu-nailbar"-д
#      ХАМГИЙН АНХ ХҮРЭХГҮЙ (аюулгүй, revert хийх боломжтой).
#   2. backend container-г зогсооно (идэвхтэй холболт байхгүй болгоно).
#   3. Одоогийн "zu-nailbar" (migration-той, гэхдээ өгөгдөлгүй/тест) db-г
#      "zu-nailbar_empty" болгож нэрийг нь өөрчилнө (устгахгүй, нөөцөд үлдэнэ).
#   4. Шинээр орж ирсэн "zun" database-г "zu-nailbar" болгож нэрлэнэ.
#   5. backend/migrations/*.sql бүгдийг дахин ажиллуулж (channel багана,
#      огноон дээр суурилсан schedule зэрэг шинэ өөрчлөлтүүдийг) бодит
#      өгөгдөл дээр гүйцээнэ. Зарим migration аль хэдийн prod дээр байгаа
#      (жишээ cost_categories, dashboard_snapshots) тул "already exists"
#      алдаа хэвлэгдэж болзошгүй ч ЭНЭ НОРМАЛ — тухайн migration-г алгасаад
#      цааш үргэлжилнэ (ON_ERROR_STOP ашиглаагүй тул script зогсохгүй).
#      Зөвхөн ХАМГИЙН СҮҮЛИЙН хоёр migration (channel, schedules_date_based)
#      бол бодит шинэ өөрчлөлт тул тэдгээрийн алдааг АНХААРАЛТАЙ уншина уу.
#   6. backend-г дахин асаана.
#
# Ашиглах:
#   ./scripts/restore-prod-data.sh backup/zu-nailbar.sql
#
# Шаардлага: docker compose-ийн postgres service ажиллаж байх ёстой.

set -euo pipefail
cd "$(dirname "$0")/.."

DUMP_FILE="${1:?Ашиглах: ./scripts/restore-prod-data.sh /path/to/dump-file}"
if [ ! -f "$DUMP_FILE" ]; then
  echo "Dump файл олдсонгүй: $DUMP_FILE" >&2
  exit 1
fi

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

DB_USER="${DB_USER:-zunailbar}"
DB_NAME="${DB_NAME:-zu-nailbar}"
SRC_DB="zun"

echo "→ (1/5) Dump-ыг оруулж байна (roles + \"$SRC_DB\" database)..."
docker compose exec -T postgres psql -U "$DB_USER" -d postgres < "$DUMP_FILE"

echo "→ (2/5) backend-г зогсоож байна (холболт чөлөөлөх)..."
docker compose stop backend >/dev/null 2>&1 || true

echo "→ (3/5) Одоогийн \"$DB_NAME\"-г нөөцөд авч, шинэ өгөгдлийг оронд нь тавьж байна..."
docker compose exec -T postgres psql -U "$DB_USER" -d postgres -v ON_ERROR_STOP=1 \
  -c "ALTER DATABASE \"$DB_NAME\" RENAME TO \"${DB_NAME}_empty\";"
docker compose exec -T postgres psql -U "$DB_USER" -d postgres -v ON_ERROR_STOP=1 \
  -c "ALTER DATABASE \"$SRC_DB\" RENAME TO \"$DB_NAME\";"

echo "→ (4/5) Migrations-г бодит өгөгдөл дээр ажиллуулж байна (already exists — хэвийн)..."
for f in backend/migrations/*.sql; do
  echo "  → $f"
  docker compose exec -T postgres psql -U "$DB_USER" -d "$DB_NAME" < "$f" || true
done

echo "→ (5/5) backend-г дахин асааж байна..."
docker compose up -d backend

echo "✓ Сэргээлт дууслаа."
echo "  Хуучин (хоосон) db нөөцөд: \"${DB_NAME}_empty\" — бүх зүйл зөв бол дараа нь:"
echo "    docker compose exec postgres psql -U \"$DB_USER\" -d postgres -c 'DROP DATABASE \"${DB_NAME}_empty\";'"
