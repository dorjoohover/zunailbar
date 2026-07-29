#!/usr/bin/env bash
# docker compose-оор ажиллаж буй Postgres-г зөв бэкапладаг script.
#
# Яагаад ингэж хийдэг вэ:
#   - `docker compose exec` container ДОТОР нь pg_dump ажиллуулдаг тул
#     Postgres хувилбар (client/server) үргэлж таарч байна — хувилбарын
#     зөрүүнээс болж унших боломжгүй dump үүсэхээс сэргийлнэ.
#   - Custom format (`-Fc`): compressed, сонгомол хүснэгт сэргээх
#     боломжтой, мөн `--no-owner --no-acl`-той хослуулбал өөр орчинд
#     (өөр role нэртэй) сэргээхэд хялбар.
#   - Гаралт нь HOST дээр (`backups/`) хадгалагдана — container унтарсан ч
#     backup алдагдахгүй.
#
# Ашиглах:
#   ./scripts/backup-db.sh
#
# Сэргээхдээ (жишээ, шинэ/хоосон db руу):
#   docker compose exec -T postgres pg_restore --no-owner --no-acl \
#     -U "$DB_USER" -d <target-db> < backups/<file>.dump

set -euo pipefail
cd "$(dirname "$0")/.."

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

DB_USER="${DB_USER:-zunailbar}"
DB_NAME="${DB_NAME:-zu-nailbar}"
BACKUP_DIR="backups"
KEEP_DAYS="${BACKUP_KEEP_DAYS:-14}"

mkdir -p "$BACKUP_DIR"

STAMP=$(date +%Y%m%d_%H%M%S)
OUT="$BACKUP_DIR/${DB_NAME}_${STAMP}.dump"

echo "→ Backup хийж байна: \"$DB_NAME\" → $OUT"
docker compose exec -T postgres pg_dump -U "$DB_USER" -d "$DB_NAME" -Fc --no-owner --no-acl > "$OUT"

SIZE=$(du -h "$OUT" | cut -f1)
echo "✓ Дууслаа: $OUT ($SIZE)"

# ${KEEP_DAYS}-с хуучин backup-уудыг цэвэрлэнэ (диск дүүрэхээс сэргийлнэ).
find "$BACKUP_DIR" -name "${DB_NAME}_*.dump" -mtime "+${KEEP_DAYS}" -delete 2>/dev/null || true
