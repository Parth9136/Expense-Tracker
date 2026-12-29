$ErrorActionPreference = "Stop"
$root = "F:\Placement Prep\Projects\Expense Tracker"
Set-Location $root

function Write-File([string]$path, [string]$content) {
    [System.IO.File]::WriteAllText($path, $content, (New-Object System.Text.UTF8Encoding($false)))
}

# Keep the original Kafka-only compose as a backup (only once)
if ((Test-Path "$root\docker-compose.yml") -and -not (Test-Path "$root\docker-compose.kraft.yml")) {
    Copy-Item "$root\docker-compose.yml" "$root\docker-compose.kraft.yml"
}

Write-File "$root\Dockerfile.auth" @'
FROM eclipse-temurin:21-jre

WORKDIR /app
COPY Expense-Tracker/build/libs/Expense-Tracker-1.0-SNAPSHOT.jar /app/auth-service.jar

EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/auth-service.jar"]
'@

Write-File "$root\Dockerfile.user-service" @'
FROM eclipse-temurin:21-jre

WORKDIR /app
COPY userService/userService/build/libs/userService-0.0.1-SNAPSHOT.jar /app/user-service.jar

EXPOSE 8081
ENTRYPOINT ["java", "-jar", "/app/user-service.jar"]
'@

Write-File "$root\init-databases.sql" @'
-- Runs once when the PostgreSQL data volume is first created.
-- Each microservice gets its own database; they communicate ONLY via Kafka events.
CREATE DATABASE authservice;
CREATE DATABASE userservice;
'@

Write-File "$root\docker-compose.yml" @'
name: expense-tracker

services:
  # ---------- PostgreSQL 16 ----------
  postgres:
    image: postgres:16
    container_name: expense-postgres
    restart: unless-stopped
    environment:
      POSTGRES_DB: ${POSTGRES_DB:-postgres}
      POSTGRES_USER: ${POSTGRES_USER:-postgres}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
    ports:
      - "${POSTGRES_PORT:-5435}:5432"
    volumes:
      - postgres-data:/var/lib/postgresql/data
      - ./init-databases.sql:/docker-entrypoint-initdb.d/01-create-databases.sql:ro
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER:-postgres} -d ${POSTGRES_DB:-postgres}"]
      interval: 5s
      timeout: 5s
      retries: 10

  # ---------- ZooKeeper (required by Kafka 3.x / Confluent 7.6.1) ----------
  zookeeper:
    image: confluentinc/cp-zookeeper:7.6.1
    container_name: expense-zookeeper
    restart: unless-stopped
    environment:
      ZOOKEEPER_CLIENT_PORT: 2181
      ZOOKEEPER_TICK_TIME: 2000
    ports:
      - "2181:2181"
    volumes:
      - zookeeper-data:/var/lib/zookeeper/data
      - zookeeper-datalog:/var/lib/zookeeper/log

  # ---------- Kafka (broker) ----------
  kafka:
    image: confluentinc/cp-kafka:7.6.1
    container_name: expense-kafka
    restart: unless-stopped
    depends_on:
      - zookeeper
    ports:
      - "9092:9092"          # host / Postman / console scripts -> localhost:9092
    environment:
      KAFKA_BROKER_ID: 1
      KAFKA_ZOOKEEPER_CONNECT: zookeeper:2181
      KAFKA_LISTENERS: INTERNAL://0.0.0.0:29092,EXTERNAL://0.0.0.0:9092
      KAFKA_ADVERTISED_LISTENERS: INTERNAL://kafka:29092,EXTERNAL://localhost:9092
      KAFKA_LISTENER_SECURITY_PROTOCOL_MAP: INTERNAL:PLAINTEXT,EXTERNAL:PLAINTEXT
      KAFKA_INTER_BROKER_LISTENER_NAME: INTERNAL
      KAFKA_OFFSETS_TOPIC_REPLICATION_FACTOR: 1
      KAFKA_TRANSACTION_STATE_LOG_REPLICATION_FACTOR: 1
      KAFKA_TRANSACTION_STATE_LOG_MIN_ISR: 1
      KAFKA_GROUP_INITIAL_REBALANCE_DELAY_MS: 0
      KAFKA_AUTO_CREATE_TOPICS_ENABLE: "true"
    volumes:
      - kafka-data:/var/lib/kafka/data
    healthcheck:
      test: ["CMD-SHELL", "kafka-topics --bootstrap-server kafka:29092 --list >/dev/null 2>&1"]
      interval: 10s
      timeout: 5s
      retries: 12
      start_period: 15s

  # ---------- Auth service (port 8080) ----------
  authservice:
    build:
      context: .
      dockerfile: Dockerfile.auth
    image: expense-tracker-auth:latest
    container_name: expense-authservice
    restart: unless-stopped
    depends_on:
      postgres:
        condition: service_healthy
      kafka:
        condition: service_healthy
    ports:
      - "8080:8080"
    environment:
      DB_HOST: postgres
      DB_PORT: "5432"
      DB_NAME: authservice
      DB_USERNAME: ${POSTGRES_USER:-postgres}
      DB_PASSWORD: ${DB_PASSWORD}
      JWT_SECRET: ${JWT_SECRET}
      JWT_ACCESS_TOKEN_EXPIRATION_MS: ${JWT_ACCESS_TOKEN_EXPIRATION_MS:-60000}
      JWT_REFRESH_TOKEN_EXPIRATION_MS: ${JWT_REFRESH_TOKEN_EXPIRATION_MS:-600000}
      KAFKA_HOST: kafka
      KAFKA_PORT: "29092"
      KAFKA_TOPIC_USER_CREATED: ${KAFKA_TOPIC_USER_CREATED:-user.created.v1}
    healthcheck:
      test: ["CMD-SHELL", "bash -c 'echo > /dev/tcp/127.0.0.1/8080'"]
      interval: 5s
      timeout: 3s
      retries: 20
      start_period: 15s

  # ---------- User service (port 8081) ----------
  userservice:
    build:
      context: .
      dockerfile: Dockerfile.user-service
    image: expense-tracker-user:latest
    container_name: expense-userservice
    restart: unless-stopped
    depends_on:
      postgres:
        condition: service_healthy
      kafka:
        condition: service_healthy
      authservice:
        condition: service_healthy
    ports:
      - "8081:8081"
    environment:
      DB_HOST: postgres
      DB_PORT: "5432"
      DB_NAME: userservice
      DB_USERNAME: ${POSTGRES_USER:-postgres}
      DB_PASSWORD: ${DB_PASSWORD}
      KAFKA_HOST: kafka
      KAFKA_PORT: "29092"
      KAFKA_TOPIC_USER_CREATED: ${KAFKA_TOPIC_USER_CREATED:-user.created.v1}
      KAFKA_TOPIC_PROFILE_EVENTS: ${KAFKA_TOPIC_PROFILE_EVENTS:-user.profile.events.v1}

volumes:
  postgres-data:
  zookeeper-data:
  zookeeper-datalog:
  kafka-data:
'@

Write-File "$root\.env.example" @'
POSTGRES_DB=postgres
POSTGRES_USER=postgres
POSTGRES_PASSWORD=change_me
DB_PASSWORD=change_me
POSTGRES_PORT=5435
JWT_SECRET=replace_with_64_byte_base64_secret
JWT_ACCESS_TOKEN_EXPIRATION_MS=60000
JWT_REFRESH_TOKEN_EXPIRATION_MS=600000
KAFKA_TOPIC_USER_CREATED=user.created.v1
KAFKA_TOPIC_PROFILE_EVENTS=user.profile.events.v1
'@

Write-File "$root\.gitignore" @'
# Secrets — never commit
.env
**/.env

# Nested repos + local files
Expense-Tracker/
userService/
userService.zip
docker-compose.yml.txt

# Docker / logs
*.log
.idea/
'@

# Create .env automatically only if it does not already exist (never overwrites your secrets)
if (-not (Test-Path "$root\.env")) {
    $secret = [Convert]::ToBase64String([byte[]](1..64 | ForEach-Object { Get-Random -Maximum 256 }))
    @(
        "POSTGRES_DB=postgres",
        "POSTGRES_USER=postgres",
        "POSTGRES_PASSWORD=admin",
        "DB_PASSWORD=admin",
        "POSTGRES_PORT=5435",
        "JWT_SECRET=$secret",
        "JWT_ACCESS_TOKEN_EXPIRATION_MS=60000",
        "JWT_REFRESH_TOKEN_EXPIRATION_MS=600000",
        "KAFKA_TOPIC_USER_CREATED=user.created.v1",
        "KAFKA_TOPIC_PROFILE_EVENTS=user.profile.events.v1"
    ) -join "`n" | ForEach-Object { Write-File "$root\.env" ($_ + "`n") }
    Write-Host "Created .env with a generated JWT_SECRET and DB_PASSWORD=admin" -ForegroundColor Yellow
} else {
    Write-Host "Existing .env kept untouched (your secrets are safe)." -ForegroundColor Green
}

Write-Host "`n>>> Building images and starting all 5 containers..." -ForegroundColor Cyan
docker compose up -d --build
if ($LASTEXITCODE -ne 0) { throw "docker compose up failed" }

Write-Host "`n>>> Container status:" -ForegroundColor Cyan
docker compose ps --format "table {{.Name}}`t{{.Status}}`t{{.Ports}}"

$dbPass = ((Get-Content "$root\.env" | Where-Object { $_ -match '^DB_PASSWORD=' } | Select-Object -First 1) -replace '^DB_PASSWORD=', '').Trim()
Write-Host "`n>>> Databases in PostgreSQL:" -ForegroundColor Cyan
docker exec -e "PGPASSWORD=$dbPass" expense-postgres psql -U postgres -d postgres -c "\l"
Write-Host ">>> Tables in authservice:" -ForegroundColor Cyan
docker exec -e "PGPASSWORD=$dbPass" expense-postgres psql -U postgres -d authservice -c "\dt"
Write-Host ">>> Tables in userservice:" -ForegroundColor Cyan
docker exec -e "PGPASSWORD=$dbPass" expense-postgres psql -U postgres -d userservice -c "\dt"
Write-Host "`nDONE. pgAdmin: http://localhost:5050 -> Host: host.docker.internal, Port: 5435, User: postgres, Password: <DB_PASSWORD from .env>" -ForegroundColor Green
