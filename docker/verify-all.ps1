# Expense Tracker - Full Stack Verification (Docker containers only)
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File "F:\Placement Prep\Projects\Expense Tracker\verify-all.ps1"

$ErrorActionPreference = 'Continue'
$root = if ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { 'F:\Placement Prep\Projects\Expense Tracker' }
Set-Location $root

$script:failures = 0
function Check([string]$name, [bool]$ok, [string]$detail = '') {
    if ($ok) {
        Write-Host "[PASS] $name" -ForegroundColor Green
        if ($detail) { Write-Host "       $detail" -ForegroundColor Gray }
    } else {
        $script:failures++
        Write-Host "[FAIL] $name" -ForegroundColor Red
        if ($detail) { Write-Host "       $detail" -ForegroundColor Yellow }
    }
}

function Read-EnvValue([string]$key) {
    $line = Get-Content "$root\.env" | Where-Object { $_ -match "^$key=" } | Select-Object -First 1
    if (-not $line) { return $null }
    return ($line -replace "^$key=", '').Trim() -replace "^\uFEFF", ''
}

Write-Host "`n================ 1) DOCKER CONTAINERS ================" -ForegroundColor Cyan
docker info --format '{{.ServerVersion}}' 2>$null | Out-Null
Check "Docker daemon reachable" ($LASTEXITCODE -eq 0)

$expected = @(
    'expense-postgres', 'expense-zookeeper', 'expense-kafka',
    'expense-authservice', 'expense-userservice',
    'expense-expenseservice', 'expense-dsservice'
)
$ps = docker ps --format '{{.Names}}|{{.Status}}' 2>$null
foreach ($c in $expected) {
    $row = $ps | Where-Object { $_ -like "$c|*" }
    Check "Container $c running" ($null -ne $row) ($row -replace '\|', ' : ')
}

Write-Host "`n================ 2) POSTGRESQL DATABASES ================" -ForegroundColor Cyan
$dbpwd = Read-EnvValue 'DB_PASSWORD'
$expectedDbTables = @{
    authservice    = @('role', 'users', 'tokens', 'user_roles')
    userservice    = @('user_info')
    expenseservice = @('expenses')
}
$dbs = docker exec -e PGPASSWORD="$dbpwd" expense-postgres psql -U postgres -d postgres -tAc "SELECT datname FROM pg_database WHERE datname LIKE '%service%' ORDER BY datname;" 2>$null
foreach ($db in $expectedDbTables.Keys) {
    Check "Database $db exists" ($dbs -contains $db)
    $tables = docker exec -e PGPASSWORD="$dbpwd" expense-postgres psql -U postgres -d $db -tAc "SELECT tablename FROM pg_tables WHERE schemaname='public';" 2>$null
    foreach ($t in $expectedDbTables[$db]) {
        Check "  Table $db.$t exists" ($tables -contains $t)
    }
}

Write-Host "`n================ 3) KAFKA TOPICS ================" -ForegroundColor Cyan
$topics = docker exec expense-kafka kafka-topics --bootstrap-server kafka:29092 --list 2>$null
foreach ($topic in @('user.created.v1', 'expense_service')) {
    Check "Topic $topic exists" ($topics -contains $topic)
}

Write-Host "`n================ 4) SERVICE ENDPOINTS ================" -ForegroundColor Cyan
$authCode = curl.exe -s -o NUL -w '%{http_code}' --noproxy '*' http://localhost:8080/
Check "Auth service (8080) responds" ($authCode -eq '403') "HTTP $authCode (403 = Spring Security on '/', expected)"
$userCode = curl.exe -s -o NUL -w '%{http_code}' --noproxy '*' http://localhost:8081/api/v1/users
Check "User service (8081) responds" ($userCode -eq '200') "HTTP $userCode"
$dsHealth = (curl.exe -s --noproxy '*' http://localhost:8000/health) -join ' '
Check "dsService (8000) healthy" ($dsHealth -match '"ok"') $dsHealth
$expCode = curl.exe -s -o NUL -w '%{http_code}' --noproxy '*' 'http://localhost:9820/expense/v1/getExpense?user_id=check'
Check "Expense service (9820) responds" ($expCode -eq '200') "HTTP $expCode"

Write-Host "`n================ 5) END-TO-END FLOW (VIA CONTAINERS) ================" -ForegroundColor Cyan
$u = "verify_" + (Get-Random -Maximum 999999)
$signupFile = Join-Path $env:TEMP "verify-signup.json"
$smsFile    = Join-Path $env:TEMP "verify-sms.json"

$signup = '{"username":"' + $u + '","password":"Pass@12345","first_name":"Verify","last_name":"Docker","email":"' + $u + '@example.com","phone_number":9876543210}'
[System.IO.File]::WriteAllText($signupFile, $signup, (New-Object System.Text.UTF8Encoding($false)))
$signupResp = curl.exe -s --noproxy '*' -X POST http://localhost:8080/auth/v1/signup -H "Content-Type: application/json" --data-binary "@$signupFile"
$uid = $null
$accessToken = $null
try {
    $signupObj = $signupResp | ConvertFrom-Json
    $uid = $signupObj.userId
    $accessToken = $signupObj.accessToken
} catch {}
Check "Signup -> authservice (8080)" ([bool]$uid) "username=$u userId=$uid"

if ($uid) {
    $ping = curl.exe -s --noproxy '*' -H "Authorization: Bearer $accessToken" http://localhost:8080/auth/v1/ping
    Check "Auth /auth/v1/ping -> userId" ($ping -eq $uid) $ping
    Start-Sleep -Seconds 4
    $userResp = curl.exe -s --noproxy '*' "http://localhost:8081/api/v1/users/$uid"
    $userOk = $false
    try { $userOk = ((($userResp | ConvertFrom-Json).email) -eq "$u@example.com") } catch {}
    Check "Kafka user.created.v1 -> userservice (8081)" $userOk $userResp

    $sms = '{"message":"INR 294.99 spent on ICICI Bank Card XX7003 on 23-Apr-24 at TW Coffee Kora.","user_id":"' + $uid + '"}'
    [System.IO.File]::WriteAllText($smsFile, $sms, (New-Object System.Text.UTF8Encoding($false)))
    $dsResp = curl.exe -s --noproxy '*' -X POST http://localhost:8000/v1/ds/message -H "Content-Type: application/json" --data-binary "@$smsFile"
    $dsOk = $false
    try {
        $d = $dsResp | ConvertFrom-Json
        $dsOk = ($d.amount -eq '294.99' -and $d.merchant -eq 'TW Coffee Kora' -and $d.currency -eq 'INR')
    } catch {}
    Check "SMS -> Groq extraction (8000)" $dsOk ($dsResp -replace '\s+', ' ')

    Start-Sleep -Seconds 5
    $expResp = curl.exe -s --noproxy '*' "http://localhost:9820/expense/v1/getExpense?user_id=$uid"
    $expOk = $false
    try {
        $list = @($expResp | ConvertFrom-Json)
        $expOk = ($list.Count -ge 1 -and [double]$list[0].amount -eq 294.99 -and $list[0].merchant -eq 'TW Coffee Kora' -and $list[0].currency -eq 'INR')
    } catch {}
    Check "Kafka expense_service -> expenseservice (9820)" $expOk ($expResp -replace '\s+', ' ')
}

Write-Host "`n================ 6) DATABASE ROW COUNTS ================" -ForegroundColor Cyan
foreach ($q in @(
    'SELECT count(*) FROM users;|authservice',
    'SELECT count(*) FROM user_info;|userservice',
    'SELECT count(*) FROM expenses;|expenseservice'
)) {
    $sql, $db = $q -split '\|'
    $count = docker exec -e PGPASSWORD="$dbpwd" expense-postgres psql -U postgres -d $db -tAc $sql 2>$null
    Write-Host ("  {0,-16} : {1}" -f $db, $count.Trim())
}

Write-Host "`n================ RESULT ================" -ForegroundColor Cyan
if ($script:failures -eq 0) {
    Write-Host "ALL CHECKS PASSED - every service is running inside Docker and the full flow works." -ForegroundColor Green
    exit 0
} else {
    Write-Host "$($script:failures) CHECK(S) FAILED - check 'docker logs <container>' for details." -ForegroundColor Red
    exit 1
}
