# From D:\project\private\iris_mobile, with a disposable, unlocked AVD already at Home:
#   powershell -NoProfile -File .\tool\verify_interruption.ps1 -Serial emulator-5554 -RunFixture
# Replace the serial explicitly. Requires JAVA_HOME, android/local.properties and warm
# Flutter/Pub/Gradle/Android SDK caches (works offline; do not fetch dependencies here).
# -Background sends Home/sleep/wake to the selected emulator; it never touches a personal package.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^emulator-[0-9]+$')][string]$Serial, [switch]$RunFixture, [switch]$Background)
$ErrorActionPreference = 'Stop'
if (!$RunFixture) { throw 'Opt in with -RunFixture on a disposable emulator.' }
$root = Split-Path $PSScriptRoot -Parent
$android = Join-Path $root android
$sdkLine = Get-Content -LiteralPath "$android/local.properties" | Where-Object { $_ -match '^sdk\.dir=' } | Select-Object -First 1
$sdk = ($sdkLine -replace '^sdk\.dir=', '').Replace('\\','\').Replace('\:', ':')
$adb = (Get-Item -LiteralPath "$sdk/platform-tools/adb.exe").FullName
$aapt = (Get-ChildItem "$sdk/build-tools/*/aapt.exe" | Where-Object { $_.Directory.Name -match '^\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Directory.Name } -Descending | Select-Object -First 1).FullName
# Invoke the pinned cached Gradle directly: a cold wrapper could download itself even with --offline.
$wrapper = Get-Content -Raw -LiteralPath "$android/gradle/wrapper/gradle-wrapper.properties"
if ($wrapper -notmatch 'distributionUrl=[^\r\n]*/(gradle-([\d.]+)-(?:bin|all))\.zip') { throw 'Unknown Gradle distribution.' }
$cache = if ($env:GRADLE_USER_HOME) { $env:GRADLE_USER_HOME } else { "$HOME/.gradle" }
$gradle = (Get-ChildItem "$cache/wrapper/dists/$($Matches[1])/*/gradle-$($Matches[2])/bin/gradle.bat" | Select-Object -First 1).FullName
if (!$gradle -or !$aapt) { throw 'Offline toolchain unavailable.' }

$local = @('-H','127.0.0.1','-P','5037')
$devices = & $adb @local devices -l
if ($LASTEXITCODE -ne 0) { throw 'Cannot query local adb.' }
$device = @($devices | Where-Object { $_ -cmatch "^$Serial\s+device\s+.*transport_id:\d+\s*$" })
if ($device.Count -ne 1 -or $device[0] -notmatch 'transport_id:(\d+)') { throw 'Selected emulator is not online.' }
# Pin the transport, not just its reusable emulator port, for every subsequent command.
$target = $local + @('-t', $Matches[1])
function Device([string[]]$Argv) {
    $out = & $adb @target @Argv
    if ($LASTEXITCODE -ne 0) { throw "adb $($Argv[0]) failed on $Serial" }
    return ($out -join "`n").Trim()
}
if ((Device @('get-serialno')) -cne $Serial -or
    ((Device @('shell','getprop','ro.boot.qemu')) -ne '1' -and (Device @('shell','getprop','ro.kernel.qemu')) -ne '1') -or
    (Device @('shell','am','get-current-user')) -ne '0') { throw 'Requires the emulator owner profile.' }

$id = [guid]::NewGuid().ToString('N')
$pkg = "com.example.iris_mobile.qa.r$id"
$activity = "$pkg/com.example.iris_mobile.MainActivity"
$fixture = "files/probe-$id"
$init = Join-Path ([IO.Path]::GetTempPath()) "iris-qa-$id.gradle"
$apk = Join-Path ([IO.Path]::GetTempPath()) "iris-qa-$id.apk"
$installed = $false
$screenOff = $false
function Require-Home {
    $resolved = Device @('shell','cmd','package','resolve-activity','--brief','--user','0','-a','android.intent.action.MAIN','-c','android.intent.category.HOME')
    if ($resolved -notmatch '(?m)^([\w.]+)/[\w.]+$') { throw 'Cannot identify emulator launcher.' }
    $launcher = [regex]::Escape($Matches[1])
    # Filter on device; do not capture screens, activity history, or window dumps.
    $focus = Device @('shell','dumpsys window | grep mCurrentFocus=')
    if ($focus -notmatch "\bu0 $launcher/") { throw 'Leave the disposable emulator unlocked at Home; no screen will be dismissed.' }
}
function Wait-Marker([string]$name) {
    $wait = [Diagnostics.Stopwatch]::StartNew()
    while ($wait.Elapsed.TotalSeconds -lt 90) {
        # test -f has no output and never reads outside the QA package.
        & $adb @target shell run-as $pkg test -f "$fixture/failed"
        if ($LASTEXITCODE -eq 0) { throw "Probe failed: $(Device @('shell','run-as',$pkg,'cat',"$fixture/failed"))" }
        & $adb @target shell run-as $pkg test -s "$fixture/$name"
        if ($LASTEXITCODE -eq 0) { return }
        Start-Sleep -Milliseconds 300
    }
    throw "Timed out waiting for fixture marker: $name"
}
try {
    # Invocation-local debug suffix: no edits to app Gradle files or release variants.
    @"
    gradle.beforeProject { p ->
        if (p.path == ':app') p.pluginManager.withPlugin('com.android.application') {
            p.androidComponents.finalizeDsl { dsl ->
                dsl.buildTypes.getByName('debug').applicationIdSuffix = '.qa.r$id'
            }
        }
    }
"@ | Set-Content -LiteralPath $init -Encoding ascii
    $define = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("IRIS_INTERRUPTION_RUN=$id"))
    if ($Background) {
        $define += ',' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('IRIS_BACKGROUND_RUN=true'))
    }
    # Offline Gradle does not configure child Dart processes (analytics / asset hooks).
    $buildEnv = @{ FLUTTER_SUPPRESS_ANALYTICS='true'; DART_SUPPRESS_ANALYTICS='true'; HTTP_PROXY='http://127.0.0.1:1'; HTTPS_PROXY='http://127.0.0.1:1'; NO_PROXY='localhost,127.0.0.1,::1' }
    $oldEnv = @{}
    try {
        foreach ($key in $buildEnv.Keys) {
            $oldEnv[$key] = [Environment]::GetEnvironmentVariable($key)
            [Environment]::SetEnvironmentVariable($key, $buildEnv[$key])
        }
        & $gradle --offline --no-configuration-cache -p $android -I $init '-Pandroid.builder.sdkDownload=false' '-Ptarget=integration_test/interruption_probe.dart' "-Pdart-defines=$define" :app:assembleDebug
        if ($LASTEXITCODE -ne 0) { throw 'Dedicated debug build failed.' }
    } finally {
        foreach ($key in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($key, $oldEnv[$key]) }
    }
    Copy-Item -LiteralPath "$root/build/app/outputs/apk/debug/app-debug.apk" -Destination $apk -ErrorAction Stop
    $manifest = & $aapt dump badging $apk
    if ($LASTEXITCODE -ne 0 -or !($manifest -cmatch "^package: name='$([regex]::Escape($pkg))'") -or
        !($manifest -cmatch '^application-debuggable') -or !($manifest -cmatch "^launchable-activity: name='com\.example\.iris_mobile\.MainActivity'")) {
        throw 'Refusing to install: wrong package, build type, or activity.'
    }
    Require-Home
    if (Device @('shell','pm','list','packages','-u',$pkg)) { throw 'Fixture package already exists.' }
    if ((Device @('install','--user','0',$apk)) -notmatch '(?m)^Success$') { throw 'QA install failed.' }
    $installed = $true
    Device @('shell','am','start','--user','0','-n',$activity) | Out-Null
    if ($Background) {
        Wait-Marker ready-1
        Wait-Marker ready-2
        function Foreground-Service {
            (Device @('shell','dumpsys','activity','services',"$pkg/com.example.iris_mobile.GenerationService")) -match 'isForeground=true'
        }
        if (!(Foreground-Service)) { throw 'Generation foreground service not active.' }
        Device @('shell','input','keyevent','KEYCODE_HOME') | Out-Null
        Start-Sleep -Seconds 2
        Require-Home
        Device @('shell','run-as',$pkg,'touch',"$fixture/release-1") | Out-Null
        Wait-Marker saved-1
        Wait-Marker ready-3
        Device @('shell','input','keyevent','KEYCODE_SLEEP') | Out-Null
        $screenOff = $true
        Start-Sleep -Seconds 2
        if ((Device @('shell','dumpsys power | grep mWakefulness=')) -notmatch 'Asleep|Dozing') {
            throw 'Display did not go to sleep.'
        }
        Device @('shell','run-as',$pkg,'touch',"$fixture/release-2") | Out-Null
        Device @('shell','run-as',$pkg,'touch',"$fixture/release-3") | Out-Null
        Wait-Marker pass
        Start-Sleep -Seconds 2
        if (Foreground-Service) { throw 'Generation service left running after the queue emptied.' }
        Write-Output 'PASS: queued work dispatched after Home; three images saved across Home and screen-off; service released.'
        return
    }
    Wait-Marker ready
    if ((Device @('shell','run-as',$pkg,'cat',"$fixture/posts")) -cne 'P') { throw 'Expected one fixture POST.' }
    Device @('shell','am','force-stop','--user','0',$pkg) | Out-Null
    Device @('shell','am','start','--user','0','-n',$activity) | Out-Null
    Wait-Marker pass
    if ((Device @('shell','run-as',$pkg,'cat',"$fixture/pass")) -cne $id -or
        (Device @('shell','run-as',$pkg,'cat',"$fixture/posts")) -cne 'P') { throw 'Recovery evidence mismatch.' }
    Write-Output 'PASS: interrupted attempt recovered as uncertain; one POST across both launches.'
} finally {
    try {
        if ($screenOff) { Device @('shell','input','keyevent','KEYCODE_WAKEUP') | Out-Null }
        if ($installed) { Device @('uninstall',$pkg) | Out-Null }
    }
    finally {
        foreach ($file in @($init,$apk)) {
            if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file }
        }
    }
}
