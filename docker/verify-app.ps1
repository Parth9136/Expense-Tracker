# Expense Tracker - COMPLETE APP verification (backend + mobile + emulator)
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File "F:\Placement Prep\Projects\Expense Tracker\verify-app.ps1"

$ErrorActionPreference = 'Continue'
$root = if ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { 'F:\Placement Prep\Projects\Expense Tracker' }
$adb = 'D:\Android\Sdk\platform-tools\adb.exe'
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

Write-Host "`n================ 1) BACKEND (Docker E2E) ================" -ForegroundColor Cyan
& "$root\verify-all.ps1"
Check "Backend verify-all.ps1 passed" ($LASTEXITCODE -eq 0)

Write-Host "`n================ 2) METRO DEV SERVER (port 8082) ================" -ForegroundColor Cyan
try {
    $status = (Invoke-WebRequest -Uri 'http://127.0.0.1:8082/status' -UseBasicParsing -TimeoutSec 5).Content
    if ($status -is [byte[]]) { $status = [System.Text.Encoding]::UTF8.GetString($status) }
    Check "Metro responding on 8082" ($status -match 'packager-status:running') $status
} catch {
    Check "Metro responding on 8082" $false 'Start Terminal 1: npx react-native start --port 8082'
}
try {
    $bundle = Invoke-WebRequest -Uri 'http://127.0.0.1:8082/index.bundle?platform=android&dev=true&minify=false&runModule=true' -UseBasicParsing -TimeoutSec 180
    Check "JS bundle compiles cleanly" ($bundle.StatusCode -eq 200) "$($bundle.RawContentLength) bytes"
} catch {
    Check "JS bundle compiles cleanly" $false $_.Exception.Message
}

Write-Host "`n================ 3) ANDROID DEVICE / APP ================" -ForegroundColor Cyan
$devices = (& $adb devices 2>$null) -join "`n"
$deviceOnline = $devices -match 'emulator-\d+\s+device|\w+\s+device'
Check "Android device connected" $deviceOnline ($devices -replace "`n", ' | ')
if ($deviceOnline) {
    $reverse = (& $adb reverse --list 2>$null) -join ' | '
    Check "adb reverse tcp:8082" ($reverse -match 'tcp:8082') $reverse
    $apkPath = (& $adb shell pm path com.expensetrackerapp 2>$null) -join ' '
    Check "ExpenseTracker APK installed" ($apkPath -match 'base.apk') $apkPath

    & $adb shell uiautomator dump /sdcard/ui.xml 2>$null | Out-Null
    $ui = (& $adb shell cat /sdcard/ui.xml 2>$null) -join ' '
    $texts = ([regex]::Matches($ui, 'text="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) -join ', '
    Check "App screen is responsive" (-not [string]::IsNullOrWhiteSpace($texts)) $texts
}

Write-Host "`n================ 4) MANUAL UI CHECKLIST ================" -ForegroundColor Cyan
Write-Host @'
 0. Emulator setup (do once per emulator boot):
      & "D:\Android\Sdk\platform-tools\adb.exe" reverse tcp:8082 tcp:8082
      (Metro must be running: cd expenseFrontend; npx react-native start --port 8082)
      Never press "i" in Metro (there is no iOS target on Windows).

 1. Login screen:
      - Tap Login with empty fields  -> "User Name is required..." validation
      - Short password               -> friendly inline + alert validation
      - Wrong password               -> "Incorrect User Name or Password..."
      - Demo chip "parthdemo / abcPass@1234 (tap to fill)" auto-fills credentials.

 2. Goto Signup -> new account (try a fresh username):
      - Short password (<6)          -> "Password is too short..."
      - Valid signup                 -> opens Onboarding (name prefilled).

 3. Onboarding (income, fixed costs, goal):
      - Type "60k + Car" or tap the "60k + Car" chip + birthday (e.g. 08-15)
        -> "AI fill" calls Groq (/v1/ds/budget/parse) and fills income 60000,
           rent 15000, parents 20000, goal Car Rs.10,00,000 by next birthday.
      - Save -> goes to Home and opens AI Planner with a live Groq AI plan.

 4. Home screen:
      - Shows "Spent this month", "Left to spend: Rs...", "Limit Rs...",
        "Daily budget: Rs.../day", "Received: Rs..." (credits never count as spend),
        Fixed costs / Goal cards, friend-due reminder card, and quick-action tiles.
      - Tap top-right calendar icon ("Open spending calendar") -> Spending Calendar:
          black (#18181B) = no spend, green (#16A34A) = within daily target,
          red (#DC2626) = spent too much; tap a day for exact breakdown.

 5. AI Planner (bottom tab "AI Planner"):
      - Shows goal feasibility ("Needs tweak" / "On track"), fixed costs,
        starter savings, flexible monthly budget, Groq AI summary, protected
        essentials (commute like Rapido/Metro, office meals, groceries never cut),
        personalized ways to save, and weekend game plan.

 6. Splits (bottom tab "Splits"):
      - "New split": title, total, friends, custom shares or equal split, due days.
      - Tap "SMS" next to a friend -> sends real SMS via SmsManager
        ("Hi <name>, u still need to pay ... Rs.<amt> for <title>..."),
        sets reminder_count, and does NOT loop back into your expenses.
      - Overdue dues auto-send reminders on Splits focus (max once per 24h/person;
        can be switched off in Profile -> "Auto-remind friends after 1 week").
      - "Received" -> "Confirm received" records manual full/partial repayment.
      - "Repayments (n)" tab shows repayments received inside the app.

 7. Payment Apps (bottom tab "Payment Apps"):
      - Platform cards (PhonePe, Paytm, Google Pay, BHIM, Amazon Pay, ICICI, HDFC...)
        filter transactions; chips filter Everything / Money out / Money in.
      - "Scan inbox SMS" imports only un-imported bank/UPI SMS (skips reminder
        messages and messages already captured live).
      - "Paste SMS & test AI parser": tap a sample chip or paste any bank SMS
        -> "Parse & add transaction" shows Groq result and saves it via Kafka.

 8. Real SMS simulation via emulator (works without opening the app too):
      & "D:\Android\Sdk\platform-tools\adb.exe" emu sms send 9876543210 "Dear Customer, Rs.499.00 debited from ICICI Bank A/c XX1234 on 29-12-2026 to ZOMATO UPI Ref 412345678901 - ICICI Bank"
      Within ~5-8 seconds the expense is parsed by Groq, saved via Kafka, and
      Home updates automatically (expensesUpdated event).

 9. Profile (Home top-right avatar):
      - Shows avatar initials, full name, email, phone, user ID, working
        auto-remind switch, shortcuts to Onboarding / Calendar / Splits / Payment Apps.
      - "Log out" -> "LOG OUT" in dialog -> returns to Login (no auto-login bounce).
'@

Write-Host "`n================ RESULT ================" -ForegroundColor Cyan
if ($script:failures -eq 0) {
    Write-Host 'ALL AUTOMATED CHECKS PASSED - now run the UI checklist above.' -ForegroundColor Green
    exit 0
} else {
    Write-Host "$($script:failures) CHECK(S) FAILED - see details above." -ForegroundColor Red
    exit 1
}
