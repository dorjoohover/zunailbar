# Zu platform (rebuilt)

`backend` (NestJS API), `admin`, `artist`, `web` (3 Next.js apps) + Postgres,
Docker Compose-оор нэг дор ажилладаг, Traefik-ээр route хийгдэж автомат SSL авдаг
болгосон хувилбар. Эх сурвалж: `../backend`, `../admin`, `../artist`, `../web`.

## Юу өөрчлөгдсөн

1. **Docker**: 4 апп тус бүрдээ production-ready multi-stage Dockerfile
   (`backend`: Nest build + prune, `admin/artist/web`: Next.js `output: standalone`).
2. **docker-compose.yml**: Traefik (авто Let's Encrypt SSL) + Postgres 16 + 4 апп,
   бүгд нэг сервер дээр `docker compose up -d --build`-ээр ажиллана.
3. **GitHub Actions** (`.github/workflows/deploy.yml`): push бүрд backend
   lint+test+build, 3 Next.js апп build шалгана; `main`-д push хийхэд SSH-аар
   серверт автоматаар deploy хийнэ.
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

Repo Settings → Secrets → Actions дотор дараах secret-үүдийг нэмнэ:

| Secret | Тайлбар |
|---|---|
| `DEPLOY_HOST` | Серверийн IP/hostname |
| `DEPLOY_USER` | SSH хэрэглэгч |
| `DEPLOY_SSH_KEY` | Private SSH key (`~/.ssh/id_ed25519`-ийн агуулга) |
| `DEPLOY_PATH` | Серверт repo clone хийгдсэн зам (жишээ: `/opt/zu-platform`) |

Серверт нэг удаа гараар бэлдэх зүйлс: repo-г `DEPLOY_PATH`-д clone хийх,
`.env` болон `backend/.env`-ийг бодит утгаараа бөглөх, `docker compose up -d --build`
нэг удаа гараар ажиллуулж шалгах. Үүний дараа `main`-д push хийх бүрт CI
автоматаар шинэчилнэ.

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
