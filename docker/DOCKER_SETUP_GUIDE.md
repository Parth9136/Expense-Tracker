# Expense Tracker — Docker Stack & Android App Guide

Everything below is **already created, running, and verified** on this machine at `F:\Placement Prep\Projects\Expense Tracker`.

---

## 1. Architecture & folder layout

You have **5 independent Git repositories** checked out side-by-side inside `F:\Placement Prep\Projects\Expense Tracker\`:

| Local folder | GitHub repo (`Parth9136`) | Service |
|---|---|---|
| `Expense-Tracker` | `https://github.com/Parth9136/Expense-Tracker` | Spring Boot **authservice** (port 8080) |
| `userService` (inner `userService/userService` is the Gradle project) | `https://github.com/Parth9136/userService` | Spring Boot **userservice** (port 8081) |
| `expenseService` | `https://github.com/Parth9136/expenseService` | Spring Boot **expenseservice** (port 9820) |
| `dsService` | `https://github.com/Parth9136/dsService` | Python Flask **dsService** (Groq + Kafka, port 8000) |
| `expenseFrontend` | `https://github.com/Parth9136/expenseFrontend` | React Native Android app (`expensetrackerapp`) |

The **parent folder** `F:\Placement Prep\Projects\Expense Tracker` holds the orchestration files (it is intentionally **not** a git repo and holds `.env`, which is git-ignored):

```
F:\Placement Prep\Projects\Expense Tracker\
├── docker-compose.yml          # 7-container stack (ZooKeeper + Kafka 3.6 + Postgres 16 + 4 services)
├── Dockerfile.auth             # copies Expense-Tracker/build/libs/Expense-Tracker-1.0-SNAPSHOT.jar
├── Dockerfile.user-service     # copies userService/userService/build/libs/userService-0.0.1-SNAPSHOT.jar
├── Dockerfile.expense-service  # multi-stage: builds JAR inside Docker (gradle:8.14.3-jdk21)
├── init-databases.sql          # creates authservice, userservice, expenseservice DBs
├── setup-docker.ps1
├── verify-all.ps1              # automated backend E2E verification (containers, DBs, topics, Groq->Kafka->DB)
├── verify-app.ps1              # verify-all + Metro 8082 bundle compile + emulator checks + UI checklist
├── .env                        # REAL SECRETS — git-ignored, never commit this
├── .env.example                # safe template — committed
└── DOCKER_SETUP_GUIDE.md       # this guide
```

> A version-controlled copy of these parent orchestration files is also kept inside the `Expense-Tracker` repo under `docker/`. If you ever restore onto a **new** machine, clone the 5 repos side-by-side, then copy `Expense-Tracker/docker/*` up into that parent folder. On **this** machine they are already in the parent folder, so edit and run them directly there.

---

## 2. Running containers (7 total)

| Container | Host port | Role |
|---|---|---|
| `expense-postgres` | `5435` → `5432` | PostgreSQL 16 server hosting 3 separate databases |
| `expense-zookeeper` | `2181` | ZooKeeper for Kafka |
| `expense-kafka` | `9092` (host), `29092` (internal) | Kafka broker (`confluentinc/cp-kafka:7.6.1`) |
| `expense-authservice` | `8080` | Auth service (JWT login, refresh, signup, `/ping`) |
| `expense-userservice` | `8081` | User profile service (consumes `user.created.v1`) |
| `expense-expenseservice` | `9820` | Expenses, financial profiles, bill splits, repayments |
| `expense-dsservice` | `8000` | Groq SMS parser + AI budget planner + Kafka producer |

### Three separate PostgreSQL databases (visible in `\l` or pgAdmin)

Connect with host `localhost`, port **`5435`** (avoids conflict with local Postgres on 5432), user `postgres`, password = `POSTGRES_PASSWORD` from `.env`.

| Database | Tables (created/updated automatically by `ddl-auto: update` or JPA) |
|---|---|
| `authservice` | `users`, `role`, `user_roles`, `tokens` |
| `userservice` | `user_info` |
| `expenseservice` | `expenses`, `financial_profiles`, `split_bills`, `split_participants` |

`dsService` is **stateless** (no DB). Services communicate via Kafka:
- `user.created.v1`: signup → authservice saves user & publishes → userservice inserts `user_info`.
- `expense_service`: `POST /v1/ds/message` (or live SMS in app) → dsService extracts with Groq → publishes to Kafka → expenseservice consumes, dedupes by `external_id`, auto-settles friend splits on credit SMS, and saves the expense.

---

## 3. API contracts (preserved & extended)

### `dsService` (port 8000, no JWT needed)
- **`POST /v1/ds/message`**
  - Request: `{"message": "...", "user_id": "...", "external_id": "optional", "timestamp": 1767020000000}` (`timestamp` epoch ms is optional; defaults to now in IST).
  - Success 200: publishes to Kafka and returns JSON with **top-level strings** `"amount": "294.99"`, `"merchant": "TW Coffee Kora"`, `"currency": "INR"`, plus `"category"`, `"platform"`, `"transaction_type"` (`debit` or `credit`).
  - Non-transaction / no-amount SMS (e.g. OTP, promo, or our own reminder texts): **HTTP 400** JSON `{"error": "..."}` — nothing is sent to Kafka.
  - Kafka publish failure: **HTTP 503**.
- **`POST /v1/ds/budget/parse`** — `{ "text": "60k rent 15k parents 20k car 10 lakh before next birthday", "birthday": "08-15" }` → income, rent, family support, goal name/amount/target date.
- **`POST /v1/ds/budget/plan`** — `{ "profile": {...}, "expenses": [...] }` → deterministic budget math (`monthly_spend_budget`, `daily_budget`, `goal_monthly_required`, `goal_feasible`, starter 40% / 20% savings fallback when the goal is too aggressive) + **protected essentials** (commute like Rapido, office meals, groceries never cut) + Groq AI coaching / `protected_essentials` / savings tips / weekend game plan. Has a deterministic fallback if Groq fails.

### `expenseservice` (port 9820, JWT Bearer required)
Access tokens expire in **60 seconds** (`JWT_ACCESS_TOKEN_EXPIRATION_MS=60000`); the app's `authFetch` (`src/app/api/http.ts`) silently calls `POST /auth/v1/refreshToken` and retries automatically.

- `GET /expense/v1/getExpense?user_id=<uid>` — list user expenses (`external_id` is user-scoped for app SMS).
- `POST /expense/v1/addExpense` — manual add expense (debit or credit).
- `DELETE /expense/v1/deleteExpense?user_id=<uid>&external_id=<extId>` — delete one expense.
- `GET /expense/v1/profile?user_id=<uid>` (404 when not set yet) and `POST /expense/v1/profile` — save income, fixed costs, goal, birthday, `onboarding_completed`.
- Splits (`/expense/v1/splits`): `GET /?user_id=`, `POST /` (supports `bill_date`, `due_days`, `split_with_self`, custom or equal shares), `GET /due?user_id=`, `GET /summary?user_id=`, `POST /reminder-sent`, `POST /repay`, `GET /preview-message`, `DELETE /{billId}?user_id=`.
- **Credit auto-settlement**: when a credit SMS arrives (not salary/payroll), `ExpenseServiceImpl.autoSettleFromCredit` matches sender/merchant tokens to friend names (or unique exact amount) and marks the friend paid automatically.

### AI Planner budget math (shared by backend & app)
- `goal_monthly_required = goal_amount / (days_left / 30.44)`
- `goal_feasible = goal_monthly_required <= disposable` (where `disposable = income - fixed costs`)
- `planned_monthly_savings` = `goal_monthly_required` if feasible, else 40% of disposable (20% if no goal)
- `monthly_spend_budget = max(0, disposable - planned_monthly_savings)`, `daily_budget = monthly_spend_budget / days_in_month`

---

## 4. Daily run commands (Docker + emulator + app)

### A. Backend in Docker
```powershell
cd "F:\Placement Prep\Projects\Expense Tracker"

# First time / fresh checkout: copy template and edit values
Copy-Item .env.example .env

docker compose up -d --build

# Rebuild ONLY a service after editing code:
# - dsService (Python changes, no local build needed):
docker compose up -d --build dsservice
# - expenseService (multi-stage Dockerfile compiles inside Docker, no local JAR needed):
docker compose up -d --build expenseservice
# - authservice / userservice (Dockerfile copies pre-built JAR -> run bootJar FIRST with JDK 21):
cd "F:\Placement Prep\Projects\Expense Tracker\Expense-Tracker"
.\gradlew.bat bootJar
cd "F:\Placement Prep\Projects\Expense Tracker"
docker compose up -d --build authservice
# (for userService: cd userService\userService; .\gradlew.bat bootJar, then docker compose up -d --build userservice)

# Status & logs
docker compose ps
docker logs -f expense-dsservice
docker logs -f expense-expenseservice

# Stop (keeps DB data) / wipe data
docker compose down
docker compose down -v
```

### B. Run the Android app (IntelliJ / Android Studio / terminal)
**Important version rules (learned from real builds on this machine):**
- **Metro port must be `8082`** because port `8081` is used by `expense-userservice`. Bundle URL in debug builds is `index.bundle` — never press `i` in Metro.
- **JDK for Android Gradle build must be JDK 17** (full JDK with `jlink.exe`), e.g. Temurin 17 at `C:\Users\hp\.gradle\jdks\eclipse_adoptium-17-amd64-windows\jdk-17.0.21.1+2`. Android Studio's JBR (Java 25) breaks Gradle 8.5; PyCharm's JBR lacks `jlink`. (`gradle-wrapper.properties` in `expenseFrontend/android` is pinned to `gradle-8.5-bin.zip` for this reason.)
- **Backend Java toolchain (auth & userService) is Java 21** (`languageVersion = JavaLanguageVersion.of(21)` in `build.gradle`). In IntelliJ, set Gradle JVM to 21 for `Expense-Tracker` and `userService` (or run `.\gradlew.bat bootJar` from a terminal with JDK 21). Running services in Docker is recommended so IntelliJ and Docker never fight over ports.

**Terminal 1 — start Metro (keep it running):**
```powershell
$env:ANDROID_HOME = "D:\Android\Sdk"
$env:TEMP = $env:TMP = "C:\Users\hp\AppData\Local\Temp\opencode"
cd "F:\Placement Prep\Projects\Expense Tracker\expenseFrontend"
npx react-native start --port 8082
```

**Terminal 2 — build & install APK on running emulator (`emulator-5554`):**
```powershell
$env:ANDROID_HOME = "D:\Android\Sdk"
$env:ANDROID_SDK_ROOT = "D:\Android\Sdk"
$env:JAVA_HOME = "C:\Users\hp\.gradle\jdks\eclipse_adoptium-17-amd64-windows\jdk-17.0.21.1+2"
$env:Path = "$env:JAVA_HOME\bin;$env:ANDROID_HOME\platform-tools;$env:ANDROID_HOME\emulator;$env:Path"
$env:TEMP = $env:TMP = "C:\Users\hp\AppData\Local\Temp\opencode"

adb devices
adb reverse tcp:8082 tcp:8082

cd "F:\Placement Prep\Projects\Expense Tracker\expenseFrontend"
npx react-native run-android --port 8082
```

App base URLs are in `expenseFrontend/src/app/api/config.ts` (`http://10.0.2.2:<port>`). `10.0.2.2` is the emulator's alias to the Windows host's `localhost`. For a **physical phone** on the same Wi-Fi, change `10.0.2.2` to your PC's LAN IPv4 (and allow ports 8080, 8081, 8000, 9820, 8082 in Windows Firewall).

SMS permissions (`RECEIVE_SMS`, `READ_SMS`, `SEND_SMS`) are requested on app start; you can also grant them manually:
```powershell
adb shell pm grant com.expensetrackerapp android.permission.RECEIVE_SMS
adb shell pm grant com.expensetrackerapp android.permission.READ_SMS
adb shell pm grant com.expensetrackerapp android.permission.SEND_SMS
```

---

## 5. Testing SMS tracking, reminders, and repayments on the emulator

### Simulate an incoming bank/UPI SMS (triggers the real Android SMS broadcast receiver)
```powershell
& "D:\Android\Sdk\platform-tools\adb.exe" emu sms send 9876543210 "Dear Customer, Rs.499.00 debited from PhonePe linked ICICI A/c XX4321 on 29-12-2026 at Zomato. UPI Ref 419999888777 - ICICI Bank"
```
Within ~5–8 seconds Groq parses it → dsService publishes to Kafka → expenseservice saves it → Home updates automatically (`Spent this month`, recent spends, `Payment Apps` totals). Credit SMS (e.g. `Rs.1000.00 credited ... by UPI from RAHUL`) is shown as `Received: ₹1,000` (never counted as spend) and **auto-marks matching friend Rahul's split as PAID**.

You can also test via API directly (backdating supported):
```powershell
$body = @{
  message = "INR 294.99 spent on ICICI Bank Card XX7003 at TW Coffee Kora."
  user_id = "<your userId from Profile>"
  external_id = "test_$(Get-Date -UFormat %s)"
} | ConvertTo-Json -Compress
$bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
Invoke-RestMethod -Uri "http://localhost:8000/v1/ds/message" -Method Post -ContentType "application/json; charset=utf-8" -Body $bytes
```

### Group splits & automatic reminders (how to test without waiting a week)
1. In **Splits → New split**, create a bill with a friend and their phone number (on an emulator, `15555215554` is the emulator's own virtual number — SMS sent to it loops back into the emulator inbox so you can read it in the Messages app!).
2. **Safety guard (3 layers, verified live):** reminder SMS contains `u still need to pay` and `- ExpenseTracker`, which is filtered out by `App.tsx`, `PlatformsScreen.tsx`, and dsService `messageUtil` — so reminders **never** get ingested as your own expenses.
3. Due period defaults to **7 days** (`due_days`). When `dueDate <= today` and amount is unpaid, opening/refocusing **Splits** auto-sends a reminder SMS (max **once per 24 hours** per friend, tracked in AsyncStorage `autoReminderLog_<userId>`) saying:
   `Hi <name>, u still need to pay <owner> Rs.<amount> for <title>. Please pay via UPI when you get a chance. - ExpenseTracker`
   - Toggle automatic reminders on/off in **Profile → Auto-remind friends after 1 week** (persisted in AsyncStorage `autoRemindEnabled`).
   - Manual `SMS` button works anytime and updates `reminder_count` / `last_reminder_at`.
4. To test overdue logic immediately via SQL (backdate `due_date` 5 days into the past, then leave and re-open Splits):
   ```powershell
   docker exec expense-postgres psql -U postgres -d expenseservice -c "UPDATE split_participants SET due_date = CURRENT_DATE - 5 WHERE friend_name = 'Amit';"
   ```
5. **Repayments:** friends can repay by sending a credit SMS (auto-settled), or you can tap **Received** → enter amount → **Confirm received** (supports partial payments → status `PARTIAL`). All repayments show in the **Repayments (n)** tab.

---

## 6. Verification scripts

Run from the parent folder `F:\Placement Prep\Projects\Expense Tracker`:

```powershell
# Backend only (containers, 3 DBs + tables, Kafka topics, signup->user Kafka, SMS->Groq->Kafka->expense DB)
.\verify-all.ps1

# Backend + Metro on 8082 + JS bundle compile + emulator checks + manual UI checklist
.\verify-app.ps1
```

---

## 7. Secrets & rotating `.env` / Groq key

- `.env` is **git-ignored** in every repo and in the parent folder (`.gitignore`). Only `.env.example` (placeholders) is committed. `.env` values are injected into containers as environment variables — **never baked into Docker images**.
- **Strongly recommended rotation (do this before sharing repos or demoing publicly):**
  1. Generate a new Groq API key at https://console.groq.com/keys and put it in `GROQ_API_KEY=` in `F:\Placement Prep\Projects\Expense Tracker\.env`. Also update `dsService/.env` if you ever run `dsService` outside Docker.
  2. Set a strong new `POSTGRES_PASSWORD` and `DB_PASSWORD` in `.env` — **note:** Postgres only sets its password on first volume init. On an existing `postgres-data` volume, either also run:
     ```powershell
     docker exec expense-postgres psql -U postgres -c "ALTER USER postgres WITH PASSWORD 'YourNewStrongPassword';"
     ```
     before recreating containers, OR reset data with `docker compose down -v` and `docker compose up -d --build` (warning: `down -v` wipes all accounts, expenses, profiles, and splits).
  3. Generate a new 64-byte base64 `JWT_SECRET`:
     ```powershell
     $b = New-Object byte[] 64; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b)
     ```
  4. Apply env changes to running containers:
     ```powershell
     docker compose up -d --force-recreate authservice userservice expenseservice dsservice postgres
     ```
     (If `JWT_SECRET` changes, everyone is simply logged out and logs in again.)

---

## 8. Feature map (mobile app)

| Tab / Screen | What it does |
|---|---|
| **Login / SignUp** | Friendly validation messages, demo-account fill chip, auto-refresh tokens, silent session restore via `/auth/v1/ping`. |
| **Onboarding** | Asks monthly income, rent, family support, other fixed costs, goal & target date, birthday. One-tap **AI fill** (`60k + Car` chip + Groq) fills all fields. New users land here automatically after signup. |
| **Home** | Real monthly spend (debits only), `Left to spend`, monthly limit, `Daily budget`, `Received` (credits), Fixed costs & Goal cards, friend-due reminder card (`Send SMS now` / `Open Splits`), quick actions (`Split a bill`, `AI Budget Plan`, `Add Expense` modal, `Payment Apps`), platform spend summary, recent transactions, top-right **Calendar** icon & **Profile** avatar. |
| **Spending Calendar** | Color-coded month grid: **black `#18181B`** = no spend, **green `#16A34A`** = moderate (≤ daily budget), **red `#DC2626`** = overspent (> daily budget), light grey `#F3F4F6` = future days. Tap a day to see exact spend vs daily budget and that day's transactions. Legend counts included. |
| **AI Planner** | Goal feasibility (`On track` / `Needs tweak`), monthly amount required for goal vs starter savings, flexible monthly budget (`monthly_spend_budget`) and daily/weekly limits, Groq AI narrative, **protected essentials never cut** (Rapido/Metro commute, basic meals, groceries), personalized savings ideas, and a **weekend game plan** that cuts discretionary/weekend spending instead of essentials. |
| **Splits** | Create group bills with equal or custom shares (and `split with self`), 7-day default due period (or `1 day`, etc.), per-friend status (`PENDING` / `PARTIAL` / `OVERDUE` / `PAID`), manual **SMS** via Android `SmsManager`, **WhatsApp**, **Share**, **SMS preview**, automatic 1-week reminders with 24h anti-spam throttle, **Received** manual repayment (full/partial), and **Repayments (n)** history inside the app. |
| **Payment Apps** | Platform cards across PhonePe, Paytm, Google Pay, BHIM, Amazon Pay, Credit Card, ICICI, HDFC, SBI, Bank (tap card to filter its transactions), `Everything` / `Money out` / `Money in` chips, **Scan inbox SMS** with duplicate & reminder filtering, and **Paste SMS & test AI parser** (sample chips + live Groq parse → saved to timeline). |
| **Profile** | Avatar initials, name/email/phone/User ID from account & profile services, `Auto-remind friends after 1 week` switch (persisted), shortcuts to Onboarding / Calendar / Splits / Payment Apps, and **Log out** (confirmation → clears session → resets to Login). |
