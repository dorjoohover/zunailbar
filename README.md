# Zu platform (rebuilt)

`backend` (NestJS API), `admin`, `artist`, `web` (3 Next.js apps) + Postgres,
Docker Compose-оор нэг дор ажилладаг, Traefik-ээр route хийгдэж автомат SSL авдаг
болгосон хувилбар. Эх сурвалж: `../backend`, `../admin`, `../artist`, `../web`.

## Юу өөрчлөгдсөн

1. **Docker**: 4 апп тус бүрдээ production-ready multi-stage Dockerfile
   (`backend`: Nest build + prune, `admin/artist/web`: Next.js `output: standalone`).
2. **docker-compose.yml**: Traefik (авто Let's Encrypt SSL) + Postgres 17 +
   4 апп + Watchtower, бүгд нэг сервер дээр `docker compose up -d --build`-ээр
   ажиллана. Watchtower нь ghcr.io дээр шинэ зураг гарахыг (5 минут тутам)
   хянаад, `com.centurylabs.watchtower.enable=true` label-тай 4 апп
   container-г автоматаар pull+restart хийнэ (postgres/traefik-г хөндөхгүй —
   тэдгээрийг гараар шинэчилнэ).
3. **GitHub Actions** — 3 тусдаа workflow, дараалж ажилладаг:
   1. `ci.yml`: push/PR бүрд backend lint+test+build, 3 Next.js апп build шалгана.
   2. `build-and-push.yml`: CI амжилттай дуусмагц (зөвхөн `main`) 4 Docker
      зургийг (`backend`, `admin`, `artist`, `web`) build хийж `ghcr.io`-руу
      push хийнэ (`:latest` болон `:<commit-sha>` tag-тай).
   3. `deploy.yml`: push хийгдмэгц серверт SSH-ээр холбогдож зөвхөн
      `git pull` + `docker compose pull` + `docker compose up -d` хийнэ —
      **серверт өөрөө build хийхгүй**, зөвхөн ghcr.io-с бэлэн зургийг татна.
4. **Аюулгүй байдал**: JWT secret hardcode ('secretKey') байсныг `JWT_SECRET`
   env болгосон; admin app-ийн API base URL localhost:5050-д hardcode хийгдсэн
   байсныг (artist app-тай адил) env-based болгосон.
5. **Цагийн хуваарь (schedules)**: доор дэлгэрэнгүй.

## Цагийн хуваарийн шинэ систем (schedules)

**Хуучин байдал**: `schedules` хүснэгт нь артист тус бүрийн 7 хоногийн өдөр
(`index`, 0=Даваа...6=Ням) дээр **мөнхийн нэг template** хадгалдаг байсан —
өөрөөр хэлбэл өнгөрсөн долоо хоног, ирэх долоо хоног гэсэн ялгаа огт байхгүй,
long хэзээ ч давтагддаг ижил хуваарь. `availability_slots`/
`availability_service_slots` VIEW нь `app_config.availability_days`-аар
тодорхойлогдсон цонхыг (өнөөдрөөс хойш N хоног) энэ template-ээс `generate_series`-ээр
tvsвшу гаргадаг байсан — өөрөөр хэлбэл "N хоногийн rolling window" механизм
аль хэдийн байсан, гэхдээ *долоо хоног бүрийг ялгаатай тохируулах боломжгүй* байсан.

**Шинэ байдал**:

- `schedules` хүснэгтэд `date` (бодит огноо), `is_generated` (autoматаар
  хуулагдсан эсэх), `source_schedule_id` (хуулбарласан эх мөр) багана нэмэгдсэн.
  Migration: `backend/migrations/2026_07_26_schedules_date_based.sql`
  (хуучин `index`-based өгөгдлийг "энэ долоо хоног" гэж backfill хийдэг).
- Admin `POST /schedule/week`-ээр артист тус бүрийн бодит долоо хоногийг
  (7 өдөр, өдөр тус бүрд цаг + сонголтоор өөр салбар) тавьж өгнө.
- `ScheduleService.ensureAvailabilityWindow()` (`src/app/schedule/schedule.service.ts`):
  өдөр бүр шөнө дунд (`TasksService` cron) болон долоо хоног тавих бүрд ажиллаж,
  `[өнөөдөр, өнөөдөр+availability_days]` цонхны дотор мөргүй үлдсэн огноо
  бүрийг **өмнөх долоо хоногийн ижил гарагаас** (олдохгүй бол цааш хайж) хуулж
  `is_generated=true` гэж тэмдэглэнэ. Admin-ийн гараар тавьсан мөрийг хэзээ ч
  дарж бичихгүй.
- Admin шинэ долоо хоног тавихад, түүнээс хойших **зөвхөн автоматаар
  үүсгэгдсэн** ирээдүйн мөрүүд цэвэрлэгдэж, шинэ эх сурвалжаас дахин
  тооцоологдоно (админы өмнө нь тусад нь тавьсан ирээдүйн долоо хоногуудыг
  хөндөхгүй).
- **Салбар солих**: `schedules.branch_id`-г тухайн долоо хоногт л дангаар нь
  өөрчилж болно; `availability_slots` VIEW одоо
  `COALESCE(schedules.branch_id, users.branch_id)`-г ашигладаг болсон
  (өмнө нь зөвхөн artist-ийн үндсэн `users.branch_id`-г ашигладаг байсан тул
  `schedules.branch_id`-г өөрчилсөн ч бодит боломжид нөлөөлдөггүй байсан — үүнийг
  мөн засав).
- **Захиалгатай (orders) холболт**: `order.dao.ts`-ийн `getShiftBoundaries()`
  одоо `schedules.date`-аар шууд join хийнэ (`weekday_index`-ээр биш).
  `availability_slots`/`availability_service_slots` VIEW-ийн гаралтын багана
  (branch_id, artist_id, date, start_time, finish_time, ...) өөрчлөгдөөгүй тул
  `order.dao.ts`-ийн бусад query (getSlotsUnified, isArtistAvailableOnDate)
  өөрчлөлтгүй хэвээр зөв ажиллана.
- Admin `POST /schedule/generate`-ээр гар аргаар шууд дахин generate хийлгэж
  болно (жишээ нь `availability_days` config-ыг өөрчилсний дараа шууд effect
  авахуулах бол).

### Admin frontend-т хэрэгтэй дараагийн алхам

Backend API бэлэн боловч admin/artist фронтэндэд "долоо хоног тохируулах" UI
(`POST /schedule/week` дуудах хуудас) хараахан байхгүй тул нэмж хөгжүүлэх
шаардлагатай.

## Локал ажиллуулах

```bash
cp .env.example .env
cp backend/.env.example backend/.env      # QPAY/SMS/email гэх мэт бодит нууц үгсээ бөглөнө
docker compose up -d --build
docker compose exec -T postgres psql -U dorjoo -d zunailbar < backend/db/schema.sql
for f in backend/migrations/*.sql; do docker compose exec -T postgres psql -U zunailbar -d zunailbar -f "/dev/stdin" < "$f"; done
```

## Серверт deploy хийх (GitHub Actions)

Repo Settings → Secrets → Actions дотор дараах secret-үүдийг нэмнэ (зөвхөн
эдгээр л хэрэгтэй — GHCR-руу push/pull хийхэд нэмэлт secret шаардлагагүй,
`GITHUB_TOKEN`-г Actions автоматаар өгдөг):

| Secret | Тайлбар |
|---|---|
| `DEPLOY_HOST` | Серверийн IP/hostname |
| `DEPLOY_USER` | SSH хэрэглэгч |
| `DEPLOY_SSH_KEY` | Private SSH key (`~/.ssh/id_ed25519`-ийн агуулга) |
| `DEPLOY_PATH` | Серверт repo clone хийгдсэн зам (жишээ: `/opt/zu-platform`) |

Repo Settings → Actions → General → **Workflow permissions**-г
**"Read and write permissions"** болгож тохируулах шаардлагатай — эс тэгвэл
`build-and-push.yml`-ийн `GITHUB_TOKEN` ghcr.io-руу push хийх эрхгүй байна.

Серверт нэг удаа гараар бэлдэх зүйлс:
1. Repo-г `DEPLOY_PATH`-д clone хийх.
2. `.env` болон `backend/.env`-ийг бодит утгаараа бөглөх (`.env`-ийн
   `IMAGE_PREFIX`-г `ghcr.io/<github хэрэглэгч/орг>/<repo-нэр>` — жижиг
   үсгээр бичих ёстой — гэж зөв тохируулах).
3. **Watchtower-т зориулж** GHCR руу нэг удаа гараар нэвтрэх (энэ нь
   `~/.docker/config.json` үүсгэнэ, watchtower үүнийг унших ёстой):
   ```bash
   docker login ghcr.io -u <github-хэрэглэгч> -p <PAT эсвэл GITHUB_TOKEN>
   ```
   Дараа нь `.env`-ийн `DOCKER_CONFIG_DIR`-г энэ хэрэглэгчийн `~/.docker`
   замтай тааруулна (жишээ: root-оор хийсэн бол `/root/.docker`).
   ⚠️ Энэ алхмыг watchtower асаахаас ӨМНӨ хийх ёстой — эс тэгвэл Docker
   байхгүй `config.json` файлын оронд хоосон ФОЛДЕР үүсгэчихнэ.
4. Нэг удаа гараар шалгах: `docker compose up -d --build` (локал build-аар).

Үүний дараа `main`-д push хийх бүрт: CI → build-and-push (ghcr.io-руу зураг
push) → deploy (сервер дээр `git pull` + `docker compose pull` + `up -d`)
гэсэн дараалалаар автоматаар явна. Хэрэв ghcr.io дээрх package **private**
байвал анхны удаад л сервер дээр гараар нэвтрэх шаардлагагүй — deploy.yml
өөрөө `GITHUB_TOKEN`-ээр `docker login ghcr.io` хийдэг.

## Домэйн

`docker-compose.yml`-д `zunailbar.mn`, `api.zunailbar.mn`, `admin.zunailbar.mn`,
`artist.zunailbar.mn` ашигласан (одоо байгаа frontend код дотор ижил домэйн
аль хэдийн байгаа тул тааруулсан). `.env`-д өөр домэйн ашиглах бол
`DOMAIN`-г солиод болно.

## Мэдэгдэж буй хязгаарлалт

- Backend: `npx tsc --noEmit` болон бүтэн `nest build` (dist emit) энэ орчинд
  амжилттай шалгагдсан.
- Frontend (admin/artist/web): код/config зөв боловч энэ ажлын орчинд Google
  Fonts CDN (`next/font/google`) руу гадаад сүлжээ хаалттай тул бүтэн
  `next build`-ийг эцсээр нь шалгах боломжгүй байсан. Docker/CI орчинд
  энгийн интернэттэй тул асуудалгүй ажиллах ёстой, гэхдээ анхны deploy хийхдээ
  баталгаажуулж үзэхийг зөвлөж байна.
