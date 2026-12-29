# Docker Stack & Verification Scripts (canonical copies)

These files run the full Expense Tracker stack (PostgreSQL 16 + ZooKeeper + Kafka + authservice + userservice + expenseservice + dsService) plus automated verification.

## Canonical runnable location

`docker-compose.yml` uses relative build contexts (`./Expense-Tracker/...`, `./userService/userService/...`, `./expenseService/...`, `./dsService`). So the **runnable location** is the parent folder that contains all 5 sibling repos side-by-side (on the original machine this is `F:\Placement Prep\Projects\Expense Tracker`):

```
Expense Tracker/                  <-- parent folder (NOT a git repo; holds your git-ignored .env)
  Expense-Tracker/                (authservice repo)
  userService/                    (userservice repo)
  expenseService/                 (expenseService repo)
  dsService/                      (dsService repo)
  expenseFrontend/                (Android app repo)
  docker-compose.yml              <-- copied here from Expense-Tracker/docker/
  Dockerfile.*
  init-databases.sql
  .env                            <-- copy from .env.example and fill in secrets
  verify-all.ps1
  verify-app.ps1
  DOCKER_SETUP_GUIDE.md
```

## Restore onto a fresh machine

```powershell
# From inside your chosen parent folder (e.g. mkdir Expense-Tracker-Workspace; cd Expense-Tracker-Workspace)
git clone https://github.com/Parth9136/Expense-Tracker.git
git clone https://github.com/Parth9136/userService.git
git clone https://github.com/Parth9136/expenseService.git
git clone https://github.com/Parth9136/dsService.git
git clone https://github.com/Parth9136/expenseFrontend.git

Copy-Item .\Expense-Tracker\docker\* -Destination . -Recurse -Force
Copy-Item .env.example .env   # then edit .env with your POSTGRES_PASSWORD, DB_PASSWORD, JWT_SECRET, GROQ_API_KEY

# Build auth & user JARs (Java 21 toolchain; inner path for userService)
cd Expense-Tracker; .\gradlew.bat bootJar; cd ..
cd userService\userService; .\gradlew.bat bootJar; cd ..\..

docker compose up -d --build
.\verify-all.ps1
```

See `DOCKER_SETUP_GUIDE.md` for full mobile/Android emulator setup, SMS testing, budget math, splits/reminders, and secret rotation.
