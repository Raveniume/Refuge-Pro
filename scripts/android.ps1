#requires -Version 7.4
param(
    [ValidateSet('Start', 'Install', 'Verify', 'TestDevice')][string]$Action = 'Start',
    [string]$Apk,
    [string]$TestClass
)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$env:ANDROID_HOME = 'D:\Android\Sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_AVD_HOME = Join-Path $env:USERPROFILE '.android\avd'
$adb = Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe'
$emulator = Join-Path $env:ANDROID_HOME 'emulator\emulator.exe'
$avd = 'Shared_Pixel7_API35'
$serial = $null
$evidence = Join-Path $project 'qa\current'
New-Item -ItemType Directory -Force $evidence | Out-Null

function Invoke-Adb {
    & $adb -s $serial @args
    if ($LASTEXITCODE -ne 0) { throw "adb failed: $args" }
}

function Start-CheckedReview {
    $launch = Invoke-Adb shell am start -S -W -n com.refuge.next.compose/com.refuge.next.MainActivity
    $processId = (& $adb -s $serial shell pidof com.refuge.next.compose | Out-String).Trim()
    if ($processId -notmatch '^\d+$') { throw 'The optimized application exited during cold launch.' }
    $deadline = (Get-Date).AddSeconds(75)
    do {
        $mark = & $adb -s $serial logcat --pid=$processId -d -v raw 'RefugeStartup:I' '*:S' |
            Select-String '^processToContentMs=\d+$' | Select-Object -Last 1
        if ($mark) { $launch; $mark.Line; return }
        if (((& $adb -s $serial shell pidof com.refuge.next.compose | Out-String).Trim()) -ne $processId) {
            throw 'The optimized application exited before showing its first usable page.'
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw 'No usable hangar or sign-in frame was reported by the optimized application.'
}

if (!(Test-Path $adb) -or !(Test-Path $emulator)) { throw 'Shared Android SDK is missing: D:\Android\Sdk' }
$avdConfig = Join-Path $env:ANDROID_AVD_HOME "$avd.avd\config.ini"
if (!(Test-Path $avdConfig) -or (Get-Content $avdConfig) -notcontains 'hw.keyboard=yes') {
    throw 'The shared AVD must have hw.keyboard=yes. Enable its host keyboard and restart the existing device.'
}
$devices = & $adb devices
foreach ($line in $devices) {
    if ($line -match '^(emulator-\d+)\s+device\b') {
        $candidate = $Matches[1]
        $reportedAvd = (& $adb -s $candidate shell getprop ro.boot.qemu.avd_name | Out-String).Trim()
        if ($reportedAvd -ceq $avd -or (!$reportedAvd -and (& $adb -s $candidate emu avd name) -contains $avd)) {
            $serial = $candidate
            break
        }
    }
}
if (!$serial) {
    $serial = 'emulator-5554'
    if ($devices -match '^emulator-\d+\s+offline' -or $devices -match "^$serial\s") {
        throw "An emulator is offline or port 5554 is occupied. Check the running shared device."
    }
    if ((& $emulator -list-avds) -notcontains $avd) { throw "Shared AVD is missing: $avd. Do not create a temporary device." }
    Start-Process -FilePath $emulator -ArgumentList @('-avd', $avd, '-port', '5554', '-gpu', 'host', '-no-snapshot-load') -WindowStyle Hidden -RedirectStandardOutput (Join-Path $evidence 'emulator.log') -RedirectStandardError (Join-Path $evidence 'emulator-error.log') | Out-Null
}
$deadline = (Get-Date).AddMinutes(3)
do {
    $booted = & $adb -s $serial shell getprop sys.boot_completed 2>$null
    if ($booted -eq '1') { break }
    Start-Sleep -Seconds 2
} while ((Get-Date) -lt $deadline)
if ($booted -ne '1') { throw 'Shared emulator did not finish booting within 3 minutes.' }
Write-Host "Using $avd ($serial) from $env:ANDROID_HOME"
if ($Action -eq 'Start') { return }

if ($Action -eq 'Install') {
    $defaultReview = Join-Path $project 'app\build\outputs\apk\review\app-review.apk'
    if (!$Apk) { $Apk = $defaultReview }
    if (!(Test-Path -LiteralPath $Apk)) { throw "APK does not exist: $Apk" }
    Invoke-Adb install -r $Apk
    if ((Resolve-Path -LiteralPath $Apk).Path -eq $defaultReview) { Start-CheckedReview }
    else { Invoke-Adb shell am start -n com.refuge.next.compose/com.refuge.next.MainActivity }
    return
}

Push-Location $project
try {
    if ($Action -eq 'Verify') {
        $jdk21 = @($env:JAVA_HOME, 'D:\Android\jdk-21') | Where-Object {
            $_ -and (Test-Path -LiteralPath (Join-Path $_ 'bin\javac.exe')) -and
            (Select-String -LiteralPath (Join-Path $_ 'release') -Pattern '^JAVA_VERSION="21(?:\.|")' -Quiet -ErrorAction SilentlyContinue)
        } | Select-Object -First 1
        if (!$jdk21) { throw 'Set JAVA_HOME to a JDK 21 installation for Android lint. See docs/BUILD.md.' }
        $env:JAVA_HOME = $jdk21
        $flutter = if ($env:FLUTTER_ROOT) {
            Join-Path $env:FLUTTER_ROOT 'bin/flutter.bat'
        } else { 'D:\Android\flutter\bin\flutter.bat' }
        Push-Location (Join-Path $project 'flutter_chrome')
        try {
            & $flutter pub get --enforce-lockfile
            if ($LASTEXITCODE -ne 0) { throw 'Flutter module preparation failed.' }
            & $flutter analyze --no-pub
            if ($LASTEXITCODE -ne 0) { throw 'Flutter analysis failed.' }
            & $flutter test --no-pub
            if ($LASTEXITCODE -ne 0) { throw 'Flutter interaction tests failed.' }
        } finally { Pop-Location }
        & .\gradlew.bat --no-daemon :app:test :app:lintDebug :app:assembleDeviceTest :app:assembleDeviceTestAndroidTest :app:assembleReview
        if ($LASTEXITCODE -ne 0) { throw 'Build, lint, or unit tests failed.' }
        & python scripts/verify_ship_assets.py app/build/outputs/apk/review/app-review.apk
        if ($LASTEXITCODE -ne 0) { throw 'Packaged ship model verification failed.' }
    }
    # Direct instrumentation preserves the user's login and lets us collect
    # screenshots before a Gradle connected-test task can uninstall the app.
    $deviceApk = 'app\build\outputs\apk\deviceTest\app-deviceTest.apk'
    $reviewApk = 'app\build\outputs\apk\review\app-review.apk'
    $installedAbi = (& $adb -s $serial shell getprop ro.product.cpu.abi).Trim()
    function Read-DartPayload([string]$Path) {
        $zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Path).Path)
        try {
            if ($zip.GetEntry('assets/flutter_assets/kernel_blob.bin')) { throw "JIT payload in $Path" }
            $dill = $zip.GetEntry("lib/$installedAbi/libapp.so")
            if (!$dill -or !$zip.GetEntry("lib/$installedAbi/libflutter.so")) { throw "Missing $installedAbi AOT payload in $Path" }
            $stream = $dill.Open()
            try { [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)) } finally { $stream.Dispose() }
        } finally { $zip.Dispose() }
    }
    if ((Read-DartPayload $deviceApk) -ne (Read-DartPayload $reviewApk)) {
        throw 'The device test and review APKs contain different Dart programs. Rebuild these two variants together.'
    }
    Invoke-Adb install -r $deviceApk
    Invoke-Adb install -r 'app\build\outputs\apk\androidTest\deviceTest\app-deviceTest-androidTest.apk'
    # This directory is owned exclusively by TestEvidence.kt. Clear only its
    # generated files so skipped tests cannot appear to have produced captures.
    Invoke-Adb shell run-as com.refuge.next.compose mkdir -p files/qa
    Invoke-Adb shell run-as com.refuge.next.compose find files/qa -type f -delete | Out-Null
    $captureDir = Join-Path $evidence 'qa'
    if (Test-Path -LiteralPath $captureDir) {
        $dir = Get-Item -LiteralPath $captureDir -Force
        if ($dir.FullName -ne [IO.Path]::GetFullPath($captureDir) -or
            ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            ($dir.Parent.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            ($dir.Parent.Parent.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected QA path.' }
        foreach ($file in Get-ChildItem -LiteralPath $dir.FullName -Force) {
            if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Unexpected capture: $file" }
            if (!$TestClass) { Remove-Item -LiteralPath $file.FullName -Force }
        }
    }
    # Bound each instrumentation process lifetime on the shared graphics device.
    # AndroidJUnitRunner partitions the full discovered suite. Run every shard
    # even when an earlier shard fails, and retain every runner status.
    $shardCount = if ($TestClass) { 1 } else { 4 }
    $targetedLog = Join-Path $evidence 'instrumentation-targeted.txt'
    $testLog = if ($TestClass) { $targetedLog } else { Join-Path $evidence 'instrumentation.txt' }
    if (!$TestClass -and (Test-Path -LiteralPath $targetedLog -PathType Leaf)) {
        Remove-Item -LiteralPath $targetedLog
    }
    Set-Content -LiteralPath $testLog -Value '' -Encoding utf8
    $deviceTestsPassed = $true
    for ($index = 0; $index -lt $shardCount; $index++) {
        $testArgs = @('shell', 'am', 'instrument', '-w', '-r')
        if ($TestClass) { $testArgs += @('-e', 'class', $TestClass) }
        else { $testArgs += @('-e', 'numShards', $shardCount, '-e', 'shardIndex', $index) }
        $testArgs += 'com.refuge.next.compose.test/androidx.test.runner.AndroidJUnitRunner'
        "Device test group $($index + 1)/$shardCount" | Add-Content -LiteralPath $testLog
        $result = & $adb -s $serial @testArgs | Tee-Object -FilePath $testLog -Append
        $output = $result -join "`n"
        if ($LASTEXITCODE -ne 0 -or $output -notmatch 'OK \(\d+ tests?\)' -or
            $output -match 'FAILURES!!!|INSTRUMENTATION_FAILED|INSTRUMENTATION_ABORTED|Process crashed|INSTRUMENTATION_STATUS_CODE: -[34]\b') {
            $deviceTestsPassed = $false
        }
    }
    # PowerShell 7.4+ preserves the binary native stdout stream. Export only
    # test evidence; never collect shared preferences or other account files.
    & $adb -s $serial exec-out run-as com.refuge.next.compose tar -C files -cf - qa > (Join-Path $evidence 'device-evidence.tar')
    if ($LASTEXITCODE -ne 0) { throw 'Could not export device evidence.' }
    & tar.exe -xf (Join-Path $evidence 'device-evidence.tar') -C $evidence
    if ($LASTEXITCODE -ne 0) { throw 'Could not extract device evidence.' }
    Remove-Item -LiteralPath (Join-Path $evidence 'device-evidence.tar')
    if (!$deviceTestsPassed) {
        throw "Instrumented tests failed or were skipped; see $testLog"
    }
    if ($Action -eq 'Verify' -and !$TestClass) {
        Invoke-Adb install -r $reviewApk
        Start-CheckedReview
    }
    Write-Host 'Device tests finished. Inspect current captures, assumptions and build results before delivery.'
} finally {
    Pop-Location
}
