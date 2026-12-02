# From D:\project\private\iris_mobile (Windows):
#   powershell -NoProfile -File .\tool\verify_system_actions.ps1 -Serial emulator-5554 -RunFixture
# Default: unattended picker, share and SAF cancellation; no Downloads access or radio changes.
# Use an empty disposable stock API 36/37 AVD at Home (owner profile, no accounts/media),
# JAVA_HOME, android/local.properties, SDK adb/aapt and warm offline Flutter/Pub/Gradle caches.
# Optional -ManualSave ONLY: also export to Downloads > the printed NEW folder. When
# prompted keep the proposed filename, press Save and never overwrite. SHA-256 is checked.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^emulator-[0-9]+$')][string]$Serial, [switch]$RunFixture, [switch]$ManualSave)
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

$apiLevel = Device @('shell','getprop','ro.build.version.sdk')
if ($apiLevel -notin '36','37') { throw 'Requires a disposable API 36 or 37 emulator.' }

$id = [guid]::NewGuid().ToString('N')
$pkg = "com.example.iris_mobile.qa.r$id"
$activity = "$pkg/com.example.iris_mobile.MainActivity"
$fixture = "files/actions-$id"
$init = Join-Path ([IO.Path]::GetTempPath()) "iris-system-actions-$id.gradle"
$apk = Join-Path ([IO.Path]::GetTempPath()) "iris-system-actions-$id.apk"
$installed = $false
function Require-Home {
    $resolved = Device @('shell','cmd','package','resolve-activity','--brief','--user','0','-a','android.intent.action.MAIN','-c','android.intent.category.HOME')
    if ($resolved -notmatch '(?m)^([\w.]+)/[\w.]+$') { throw 'Cannot identify emulator launcher.' }
    $launcher = [regex]::Escape($Matches[1])
    # Filter on device; do not capture screens, activity history, or window dumps.
    $focus = Device @('shell','dumpsys window | grep -m 1 mCurrentFocus=')
    if ($focus -notmatch "\bu0 $launcher/") { throw 'Leave the disposable emulator unlocked at Home; no screen will be dismissed.' }
}
function Wait-Marker([string]$name) {
    $wait = [Diagnostics.Stopwatch]::StartNew()
    while ($wait.Elapsed.TotalSeconds -lt 180) {
        # test -f has no output and never reads outside the QA package.
        & $adb @target shell run-as $pkg test -f "$fixture/failed"
        if ($LASTEXITCODE -eq 0) { throw "Probe failed: $(Device @('shell','run-as',$pkg,'cat',"$fixture/failed"))" }
        & $adb @target shell run-as $pkg test -s "$fixture/$name"
        if ($LASTEXITCODE -eq 0) { return }
        Start-Sleep -Milliseconds 300
    }
    throw "Timed out waiting for fixture marker: $name"
}
# Resolve the exact intent before letting the app call its plugin. Reject third-party
# handlers, disambiguation screens, work profiles, and unfamiliar system builds.
function Resolve-System($action, $extra, $allowed, $classes) {
    $answer = Device (@('shell','cmd','package','resolve-activity','--brief','--user','0','-a',$action) + $extra)
    $component = ($answer -split "`n")[-1].Trim()
    if ($component -cnotmatch '^([a-z][a-z0-9_.]*)/([a-zA-Z0-9_.$]+)$' -or $allowed -cnotcontains $Matches[1]) {
        throw "Unsupported default handler for $action; no action authorized."
    }
    $owner = $Matches[1]; $class = $Matches[2]
    if (((Device @('shell','pm','list','packages','-s','--user','0',$owner)) -split "`n") -cnotcontains "package:$owner") { throw 'Not a system package.' }
    if ($class.StartsWith('.')) { $class = "$owner$class" }
    $short = if ($class.StartsWith("$owner.")) { $class.Substring($owner.Length) } else { $class }
    $components = @("$owner/$class", "$owner/$short")
    if ($apiLevel -ceq '37' -and $action -ceq 'android.intent.action.CHOOSER' -and
        $owner -ceq 'com.android.intentresolver' -and $class -ceq 'com.android.intentresolver.ChooserActivityLauncher') {
        # API 37 resolves an activity-alias. Verify its declared target, not just a similar class name.
        $info = Device @('shell','cmd','package','resolve-activity','--user','0','-a',$action)
        if ($info -cnotmatch '(?m)^\s*name=com\.android\.intentresolver\.ChooserActivityLauncher\s*$' -or
            $info -cnotmatch '(?:^|\s)targetActivity=com\.android\.intentresolver\.ChooserActivity(?:\s|$)') {
            throw 'Unexpected API 37 chooser alias target; no action authorized.'
        }
        $components += @('com.android.intentresolver/com.android.intentresolver.ChooserActivity','com.android.intentresolver/.ChooserActivity')
    } elseif ($classes -cnotcontains $class) { throw "Unrecognized system activity for ${action}: $component" }
    return @{ action=$action; owner=$owner; components=@($components | Select-Object -Unique) }
}
function Complete-SystemStage($ui, $stage) {
    # The activity intent can retain the launcher alias even when the target owns the window.
    # Match exact component tokens in both records immediately before injecting Back.
    $intent = ($ui.components | ForEach-Object { "-e 'cmp=$_ ' -e 'cmp=$_}'" }) -join ' '
    $window = ($ui.components | ForEach-Object { "-e 'u0 $_}'" }) -join ' '
    $check = "dumpsys activity -a activities $($ui.owner) | grep -F 'act=$($ui.action) ' | grep -F $intent >/dev/null && dumpsys window | grep -m 1 'mCurrentFocus=' | grep -F $window >/dev/null"
    $sent = 0
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($sent -gt 0) {
            & $adb @target shell run-as $pkg test -f "$fixture/$stage-done"
            if ($LASTEXITCODE -eq 0) { return }
        }
        if ($stage -eq 'save') {
            & $adb @target shell $check
            if ($LASTEXITCODE -eq 0) { return } # No input injection for a manual save.
        } elseif ($sent -lt 3) {
            & $adb @target shell "$check && input keyevent KEYCODE_BACK"
            if ($LASTEXITCODE -eq 0) { $sent++; Start-Sleep -Milliseconds 900 }
        }
        Start-Sleep -Milliseconds 250
    } while ($clock.Elapsed.TotalSeconds -lt 25)
    throw "Stage $stage did not complete under the $($ui.components[0]) / $($ui.action) guard."
}
$folder = "iris-qa-$id"
$dest = "/sdcard/Download/$folder"
$name = "iris-$($id.Substring(0,8)).png"
$ownsDir = $false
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
    $define = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("IRIS_SYSTEM_ACTIONS_RUN=$id"))
    # Offline Gradle does not configure child Dart processes (analytics / asset hooks).
    $buildEnv = @{ FLUTTER_SUPPRESS_ANALYTICS='true'; DART_SUPPRESS_ANALYTICS='true'; HTTP_PROXY='http://127.0.0.1:1'; HTTPS_PROXY='http://127.0.0.1:1'; NO_PROXY='localhost,127.0.0.1,::1' }
    $oldEnv = @{}
    try {
        foreach ($key in $buildEnv.Keys) {
            $oldEnv[$key] = [Environment]::GetEnvironmentVariable($key)
            [Environment]::SetEnvironmentVariable($key, $buildEnv[$key])
        }
        & $gradle --offline --no-configuration-cache -p $android -I $init '-Pandroid.builder.sdkDownload=false' '-Ptarget=integration_test/system_actions_test.dart' "-Pdart-defines=$define" :app:assembleDebug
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
    if ((Device @('install','--user','0',$apk)) -notmatch '(?m)^Success\r?$') { throw 'QA install failed.' }
    $installed = $true
    $stages = @('picker','share','cancel')
    if ($ManualSave) {
        Device @('shell','mkdir',$dest) | Out-Null # No -p: an existing directory is never ours.
        $ownsDir = $true
        $stages += 'save'
    }
    Device @('shell','am','start','--user','0','-n',$activity) | Out-Null
    foreach ($stage in $stages) {
        Wait-Marker "$stage-ready"
        $ui = switch ($stage) {
            'picker' { Resolve-System 'android.provider.action.PICK_IMAGES' @('-t','image/*') @('com.android.providers.media.module','com.google.android.providers.media.module','com.android.photopicker','com.google.android.photopicker') @('com.android.photopicker.MainActivity','com.android.providers.media.photopicker.PhotoPickerActivity') }
            'share' { Resolve-System 'android.intent.action.CHOOSER' @() @('android','com.android.intentresolver','com.google.android.intentresolver') @('com.android.intentresolver.ChooserActivity','com.android.internal.app.ChooserActivity') }
            default { Resolve-System 'android.intent.action.CREATE_DOCUMENT' @('-t','image/png','-c','android.intent.category.OPENABLE') @('com.android.documentsui','com.google.android.documentsui') @('com.android.documentsui.picker.PickActivity') }
        }
        if ($ManualSave -and $stage -eq 'cancel') {
            Device @('shell','run-as',$pkg,'touch',"$fixture/manual-save") | Out-Null
        }
        # Authorize exactly this stage only when the fixture owns the foreground.
        $gate = [Diagnostics.Stopwatch]::StartNew()
        do {
            & $adb @target shell "dumpsys window | grep -m 1 mCurrentFocus= | grep -F 'u0 $activity' >/dev/null && run-as $pkg touch $fixture/$stage-go"
            if ($LASTEXITCODE -eq 0) { break }
            if ($gate.Elapsed.TotalSeconds -gt 10) { throw 'Fixture did not regain focus.' }
            Start-Sleep -Milliseconds 250
        } while ($true)
        Complete-SystemStage $ui $stage
        if ($stage -eq 'save') {
            Write-Host "SAVE NOW on ${Serial}: choose Downloads > $folder, keep $name and press Save. Do not overwrite anything."
        }
    }
    Wait-Marker pass
    if ((Device @('shell','run-as',$pkg,'cat',"$fixture/pass")) -cne $id) { throw 'Wrong run marker.' }
    if ($ManualSave) {
        $sourceHash = (Device @('shell','run-as',$pkg,'sha256sum',"$fixture/images/$id.png")).Split(' ')[0]
        $savedHash = (Device @('shell','sha256sum',"$dest/$name")).Split(' ')[0]
        if ($sourceHash -cnotmatch '^[a-f0-9]{64}$' -or $sourceHash -cne $savedHash) { throw 'Export does not match the synthetic PNG.' }
        Device @('shell','rm',"$dest/$name") | Out-Null # Only our verified export in the freshly-created directory.
        Write-Output 'PASS: manual SAF save verified against original PNG.'
    }
    Write-Output 'PASS: picker returned empty, share dismissed, SAF export canceled.'
} finally {
    try { if ($installed) { Device @('uninstall',$pkg) | Out-Null } }
    finally {
        # rmdir cannot remove a non-empty folder; never enumerate or recursively delete.
        if ($ownsDir) { & $adb @target shell rmdir $dest; if ($LASTEXITCODE -ne 0) { Write-Warning "Fixture directory retained: $dest" } }
        foreach ($file in @($init,$apk)) {
            if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file }
        }
    }
}
