# تدقيق النشر والاعتمادية (Deployment Reliability & Reproducibility)

**التطبيق:** `iwigdcyaxy0yhn8mcesnm4k6` — `frappe_docker_erp_next:main-gp4uceehmahncvyslshrqetn`
**البيئة:** مشروع `mbyusm93riie7bturw3syif3` / env `yjv8nc9or0qapm4lnhmbqmgq` / سيرفر `objo3n6txwl3re0cwm7q34av` (`root@vmi3470828`)
**المستودع:** `mahmoudfathy557/frappe_docker_erp_next` @ `main` — آخر commit منشور `7f27516`
**الموقع:** https://erpnext.masary.tech — الحالة `running:healthy`, `restart_count: 0`
**تاريخ التدقيق:** 2026-12-03 — قراءة فقط، ولا أي mutation اتنفذت.

---

## 1. الخلاصة في 4 سطور

النشر شغّال ومستقر، والصورة بتحمل `ksa_compliance` + assets + اللوجو + `server_script_enabled` من الـ build نفسه (إثبات من داخل الكونتينر، مش تخمين). الـ auto-deploy من GitHub شغّال فعليًا (`is_webhook: true` في آخر 3 deploys). المشكلة الحقيقية مش في النشر — في **الرجوع**: مفيش rollback images، مفيش نسخ احتياطي على الإطلاق (حتى المحلي فاضي)، ومفيش خطوة `bench migrate` في أي مكان. يعني أول ترقية جادة أو أول deploy بايظ = إصلاح للأمام تحت ضغط، ومفيش شبكة أمان للداتا.

---

## 2. حالة التشغيل الحقيقية — ✅ Verified (`docker ps -a`, host shell)

| # | Container | الحالة | الصورة |
|---|---|---|---|
| 1 | `…-backend-1` | Up 2h (healthy) | `erpnext-zatca:v16.61.0` |
| 2 | `…-frontend-1` | Up 2h (healthy) | `erpnext-zatca:v16.61.0` |
| 3 | `…-websocket-1` | Up 2h (healthy) | `erpnext-zatca:v16.61.0` |
| 4 | `…-scheduler-1` | Up 2h (healthy) | `erpnext-zatca:v16.61.0` |
| 5 | `…-queue-long-1` | Up 2h (healthy) | `erpnext-zatca:v16.61.0` |
| 6 | `…-queue-short-1` | Up 2h (healthy) | `erpnext-zatca:v16.61.0` |
| 7 | `…-db-1` | Up 2h (healthy) | `erpnext-zatca-db:v11.8` |
| 8 | `…-redis-cache-1` | Up 2h (healthy) | `erpnext-zatca-redis:v6.2-alpine` |
| 9 | `…-redis-queue-1` | Up 2h (healthy) | `erpnext-zatca-redis:v6.2-alpine` |
| — | `…-configurator-1` | Exited (0) | one-shot، متوقع |
| — | `…-create-site-1` | Exited (0) | one-shot، متوقع |

**Volumes** (`docker volume ls` + `docker inspect .Mounts`):
- `…_sites` → `/home/frappe/frappe-bench/sites` (backend/frontend/queues/scheduler/websocket) ✅
- `…_logs` → `/home/frappe/frappe-bench/logs` ✅
- `…_db-data` → `/var/lib/mysql` (db) ✅
- `…_redis-queue-data` → `/data` (redis-queue) ✅

**الصور:** كلها مبنية محليًا على السيرفر، مفيش digest من registry:
`erpnext-zatca:v16.61.0` = `0dd19f67532b`، 7.71GB، اتبنت من 5 ساعات · `erpnext-zatca-db:v11.8` = `4c43aaa7fb47` · `erpnext-zatca-redis:v6.2-alpine` = `2e72f6b4a0a3`.
**القرص:** `/dev/sda1` 193G، مستخدم 84G (44%)، متاح 110G ✅

---

## 3. الـ Compose والصورة

**9 خدمات long-running** كلها عليها `restart: unless-stopped` + `healthcheck` (backend/frontend بـ curl على `/api/method/ping`، queue/scheduler/websocket بـ `/proc/1/cmdline` و`/dev/tcp`). `configurator` و`create-site` بـ `restart: "no"` وده صح لأنهما one-shot. ✅ Verified (`pwd.yml` + live status).

**backend command** (سطر 29–34):
```
(bench --site frontend list-apps | grep -qx ksa_compliance || bench --site frontend install-app ksa_compliance || true);
bench set-config -g server_script_enabled true;
exec /usr/local/bin/start.sh
```
✅ `server_script_enabled` موجود فعلًا في الـ command، و`-g` (global) يعني في `common_site_config.json` → بيعيش مع الـ redeploy وفوليوم جديد.

**Dockerfile:** `FROM frappe/erpnext:v16.61.0` ← `bench get-app --branch master …ksa_compliance.git` ← copy `zatca-icon.svg` لـ `apps/ksa_compliance/ksa_compliance/public/images/` ← `rm -rf sites/assets && ln -s …/assets sites/assets` ← `bench build --app ksa_compliance` ← `test -f assets/…/zatca-icon.svg` (يفشل الـ build لو الـ asset مش موجود) ← patch لـ nginx template بحاجز `grep -qF` يفشل لو upstream غيّر السطر. ✅ Verified (`Dockerfile` + commit `493183d`).

كل الخدمات `pull_policy: never` — مقصود عشان Coolify ما يحاولش يعمل pull لصور محلية.

---

## 4. إثبات الاستمرارية (مش تعديلات يدوية على الكونتينر) — ✅ Verified

من **داخل** `…-backend-1` (نفس الصورة اللي شغالة الآن):

```
$ ls -l /home/frappe/frappe-bench/assets/ksa_compliance/images/
-rw-r--r-- 1 frappe root   5460 Dec  2 16:13 lavaloon_logo.png
-rw-r--r-- 1 root   root 162256 Dec  2 16:12 zatca-icon.svg
$ grep server_script_enabled sites/common_site_config.json
 "server_script_enabled": true,
$ ls apps
erpnext  frappe  ksa_compliance
$ cat apps/ksa_compliance/.git/HEAD
ref: refs/heads/master
$ ls -ld sites/assets
lrwxrwxrwx … sites/assets -> /home/frappe/frappe-bench/assets
```

**ليه ده إثبات وليس ملاحظة:**
1. `zatca-icon.svg` حجمه **162256 بايت** = حجم `zatca-icon.svg` في المستودع بالظبط، ومالكه `root:root` و`mtime 16:12` = وقت الـ build (مش وقت تشغيل الكونتينر 21:08)، ومكانه `apps/…/public/images` جوه الصورة. لو كان نسخ يدوي جوّه الكونتينر كان هيبقى `frappe` وبتاريخ تشغيل.
2. `lavaloon_logo.png` (5460، `frappe:root`، 16:13) ناتج `bench build --app ksa_compliance` جوّه الـ build.
3. `sites/assets` **symlink** لـ `/home/frappe/frappe-bench/assets` — السبب إن `sites/` فوليوم، فأي assets تتبني جوه `sites/assets` تختفي مع كل deploy. الحل ده في الصورة، فالنتيجة نفسها كل مرة.
4. `server_script_enabled` جاي من `bench set-config -g` في الـ command، مش من تعديل site config يدوي.
5. الـ commits اللي عملت ده: `f0c1839` (custom image + logo)، `80e84fd` (assets in image + restart policies)، `493183d` (Origin patch)، `7f27516` (server_script_enabled). الـ working tree نضيف (`main...origin/main`)، مفيش ملفات محلية غير مدفوعة.

النتيجة: **إعادة نفس الـ deploy من نفس الـ commit بتنتج نفس الحالة** — إلا نقطة `ksa_compliance` من `master` (بند D-D4).

---

## 5. الـ Pipeline

| البند | الحالة |
|---|---|
| المصدر | GitHub App `mahmoudfathy557-github` (`app_id 4417889`، installation `149661610`) ✅ |
| المستودع/الفرع | `mahmoudfathy557/frappe_docker_erp_next` / `main`، `git_commit_sha: HEAD` ✅ |
| Auto-deploy | `is_webhook: true` في آخر 3 deploys ✅ |
| آخر deploy | `mpbghwz8bmbtyxklmxncsurd` @ `7f27516` — 21:05:49Z → 21:08:12Z = **143 ثانية** |
| مدد سابقة | 100s (`09fe87c`) · 109s (`c38488d`) · 106s (`493183d`) · 120s (`4dd83d4`) — ثابتة، مفيش تذبذب |
| Rollback في Coolify | `list_rollback_images` → `{current: null, images: []}` — **مفيش ولا صورة واحدة** ❌ |
| CI للنشر | workflows الـ repo هي بتاعة upstream (بناء/نشر صور على Docker Hub)، مش مستخدمة. الصورة تُبنى على نفس سيرفر الإنتاج |

**الرجوع عمليًا:** `git revert` + push (auto-deploy، ~2.5 دقيقة) أو إعادة نشر commit قديم من واجهة Coolify. لكن أي migration اتنفذت على الـ DB مش بترجع مع الكود.

---

## 6. الأسرار (أسماء فقط، ولا قيمة اتقرأت)

**Coolify env keys:** `SERVICE_URL_FRONTEND`, `SERVICE_FQDN_FRONTEND` (+ نسختين `is_preview`) — مفيش أسرار، كله متولّد تلقائي. ✅

**موجود في git (مشكلة):**
- `pwd.yml`: `MYSQL_ROOT_PASSWORD: admin`, `MARIADB_ROOT_PASSWORD: admin`, `create-site --admin-password=admin --db-root-password=admin`
- `README.md`: `Administrator` / `admin`
- `example.env`: `DB_PASSWORD=123` (ده sample من upstream، مش مستخدم)

مفيش tokens/API keys/private keys في المستودع. `.env` في `.gitignore` ✅. مفيش ملف `.env` متعقّب.
تخفيف الخطر: `db` مش منشور على الهوست (شبكة `frappe_network` داخلية فقط) — الخطر يظهر لأي container على نفس الشبكة أو أي وصول shell للسيرفر.

---

## 7. جدول العيوب

| ID | الخطورة | العيب | الدليل |
|---|---|---|---|
| D-D1 | **P0** | مفيش نسخ احتياطي على الإطلاق: `sites/frontend/private/backups` فاضي (4.0K)، مفيش scheduled task في Coolify، الـ cron على الهوست بياخد `/root/hrms-masary` بس (مشروع تاني)، ومفيش off-site | ✅ Verified (host `ls`/`du`, `list_scheduled_tasks` = `[]`) |
| D-D2 | **P0** | مفيش rollback: `list_rollback_images` = `current: null, images: []`، لأن الـ tag ثابت `erpnext-zatca:v16.61.0` وكل rebuild يستبدل نفس الصورة | ✅ Verified (Coolify API) |
| D-D3 | **P0** | مفيش `bench --site frontend migrate` في أي مكان (لا في `pwd.yml` ولا pre/post deployment command). أي ترقية لـ ERPNext أو `ksa_compliance` هتسيب schema قديم مع كود جديد | ✅ Verified (`pwd.yml` كامل + `get_application`: `pre_deployment_command: null`) |
| D-D4 | P1 | `bench get-app --branch master` — `master` مش pinned؛ نفس الـ commit ينتج كود مختلف كل build. الحالي: `refs/heads/master` | ✅ Verified (Dockerfile + `.git/HEAD` داخل الكونتينر) |
| D-D5 | P1 | كلمات سر DB root والأدمن `admin` مكتوبة في `pwd.yml` ومتعقّبة في git | ✅ Verified (`pwd.yml:26,98`) |
| D-D6 | P1 | سيرفر واحد لكل حاجة، ومشترك مع workloads تانية (`coolify`, `supabase-*` ×12, `hermes-agent`, `hrms` restarting) — منافسة CPU/RAM/قرص ومخاطر تحديث مشترك | ✅ Verified (`docker ps` على الهوست) |
| D-D7 | P1 | `install-app ksa_compliance \|\| true` — لو التثبيت فشل الـ deploy يفضل "أخضر" والموقع بدون ZATCA | ✅ Verified (`pwd.yml:32`) |
| D-D8 | P2 | الدومين وtraefik labels hardcoded في `pwd.yml` (`erpnext.masary.tech` + اسم شبكة الـ app uuid) — سايت/بيئة تانية = نسخة من الملف بتعديل يدوي | ✅ Verified (`pwd.yml:132-142`) |
| D-D9 | P2 | الـ build على سيرفر الإنتاج: صورة 7.71GB تُبنى في نفس المكان، `docker_cleanup` عند 80% يوميًا 00:00 — ممكن يمسح طبقات/صور أثناء أو بعد deploy | ✅ Verified (`get_server.settings`) |
| D-D10 | P2 | `create-site` بينشئ الموقع بـ `admin/admin` بدون إجبار تغيير كلمة السر؛ لو الفوليوم ضاع، الموقع يرجع بنفس الباسورد | ✅ Verified (`pwd.yml:98`) |
| D-D11 | P2 | `pull_policy: never` + `FROM frappe/erpnext:v16.61.0` بـ tag بدون digest → البيز امتدادية drift لو الـ tag اتحرك، ومافيش تحديث أمني للـ base إلا rebuild يدوي | ✅ Verified |
| D-D12 | P3 | الهوست متأخر: 66 تحديث OS معلّق، Traefik 3.6.25 (المتاح 3.8، minor upgrade)، Docker 29.6.2 | ✅ Verified (`get_server.patch_check_result` / `traefik_outdated_info`) |
| D-D13 | P3 | webhook URL الخاص بالـ GitHub App لم أتحقق منه (خارج أدوات التدقيق) — لو مربوط بـ IP، بيتكسر لو الـ IP اتغير | 👁 Observed (غير مُتحقَّق) |

---

## 8. الخطوات اليدوية المتبقية (كل واحدة = احتمال خطأ بشري)

1. **تغيير الدومين** = تعديل 6 labels في `pwd.yml` + `FRAPPE_SITE_NAME_HEADER`/الـ site name يدويًا.
2. **الترقية**: bump `FROM` في `Dockerfile` + bump `image:` في `pwd.yml` (مكانين) + `bench migrate` يدوي في shell.
3. **`bench build` / `bench migrate` بعد أي تعديل على app** — مفيش آلية.
4. **تثبيت `ksa_compliance`** على سايت جديد: بيتنفذ في الـ command بس، والفشل مكتوم (D-D7).
5. **نسخ احتياطي**: مفيش — لازم يدوي (`bench backup --with-files` + نسخ خارج السيرفر).
6. **باسورد Administrator** بعد أول إنشاء سايت.
7. **تحديث `zatca-icon.svg`**: الملف بيتنسخ بـ `COPY` من المستودع (الـ app upstream مش بيشحنه) — تحديث اللوجو = commit + deploy.
8. **إضافة أي خدمة/سايت تاني** = تحرير compose مش parametrized.

---

## 9. نقاط الفشل الواحدة (SPOF)

1. **سيرفر واحد** (`vmi3470828`) لكل حاجة: app + DB + Redis + build + proxy + Coolify نفسها + workloads تانية. سقوطه = سقوط كل عميل.
2. **مفيش أي نسخة احتياطية** (D-D1): ضياع `db-data` أو `sites` = ضياع الشركة/الفواتير/إعدادات ZATCA نهائيًا. مفيش حتى dump محلي.
3. **مفيش rollback** (D-D2): أي deploy سيئ = إصلاح للأمام، ووقت التوقف = مدة كتابة الإصلاح + 2.5 دقيقة build، مش 30 ثانية.
4. **بناء الصورة على الإنتاج** (D-D9): build 7.7GB بينافس الموقع على الـ CPU/IO، وفشل build = deploy متوقف (الكونتينرات القديمة تفضل شغالة، وده الحاجة الوحيدة الحلوة هنا).
5. **مصدر الـ app مش pinned** (D-D4) + **GitHub كطرف خارجي في الـ build**: لو GitHub واقع/الـ branch اتغير، الناتج مختلف أو الـ build يفشل.
6. **DB root password ثابت** (D-D5): أي وصول للسيرفر أو لشبكة `frappe_network` = وصول كامل للداتا.
7. **الـ `sites` volume بدون backup + symlink assets**: لو حد شغّل `rm -rf sites/assets` يدوي (بدل ما يعمل symlink) الـ assets تختفي من كل الكونتينرات.

**اللي بيحصل على فوليوم جديد (fresh volume):**
- `sites` فاضي + `db-data` فاضي: `configurator` يكتب `apps.txt` + `common_site_config.json` → `create-site` ينشئ سايت باسم `frontend` بـ `admin/admin` ويثبت `erpnext` → `backend` يثبت `ksa_compliance` ويضبط `server_script_enabled`. النتيجة موقع شغّال فاضي تمامًا (مفيش شركة، مستخدمين، إعدادات ZATCA، Server Scripts).
- `db-data` موجود + `sites` ضاع: `create-site` هيحاول ينشئ سايت على DB فيه جداول بالفعل → فشل/تعارض، والموقع واقع.
- `sites` موجود + `db-data` ضاع: الموقع بيشاور على DB فاضي → الموقع واقع كليًا (وده السيناريو اللي مفيش Recovery منه غير restore).

---

## 10. مسار الترقية الآمن (مقترح، بدون تنفيذ)

**قبل أي ترقية:**
1. `bench --site frontend backup --with-files` + `mysqldump` + `docker run --rm -v …_sites:/sites … tar` → نسخهم **خارج السيرفر** (S3/جهاز تاني). بدون ده مفيش ترقية.
2. Pin كل حاجة: `FROM frappe/erpnext@sha256:770bfbdc…`، و`bench get-app --branch <tag or sha>` لـ `ksa_compliance`، وtag للصورة `erpnext-zatca:v16.61.0-zatca-<sha>` بدل tag ثابت (يفتح rollback + يمنع استبدال الصورة).
3. bump الإصدار في مكانين + tag جديد، deploy، ثم `bench --site frontend migrate` + `bench build` قبل تحويل الترافيك (أو pre-deployment command في Coolify).
4. Smoke test بعد النشر: `ping`، login، ZATCA Business Settings، submit فاتورة (لأن `server_script_enabled` بيمسك أي server script).
5. إضافة step دائم idempotent في `backend` command: `bench --site frontend migrate --skip-search-index` قبل `start.sh` — يحل D-D3 نهائيًا (مع الانتباه إنه يطوّل زمن الـ start).

**المشكلة الحالية:** كل ده مش موجود، وأول ترقية هتكون خطوة أولى بدون شبكة أمان.
