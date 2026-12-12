param(
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
$qtDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$qtRoot = 'C:\Qt\6.5.3\msvc2019_64'
$buildDir = Join-Path $qtDir 'cpp\build-nmake'
$distDir = Join-Path $qtDir 'dist'
$stageDir = Join-Path $distDir 'BetaMusicPlayer'
$runtimeWork = Join-Path $distDir '.sidecar-runtime'

if (-not $SkipBuild) {
    $env:BETA_NO_PAUSE = '1'
    & (Join-Path $qtDir 'build_cpp.bat')
    if ($LASTEXITCODE -ne 0) { throw 'Qt Release build failed.' }
}

$exe = Join-Path $buildDir 'BetaMusicPlayerCpp.exe'
$installerExe = Join-Path $buildDir 'BetaMusicInstaller.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw "Missing build output: $exe" }
if (-not (Test-Path -LiteralPath $installerExe)) { throw "Missing installer build output: $installerExe" }
if (-not (Test-Path -LiteralPath "$qtRoot\bin\windeployqt.exe")) { throw 'windeployqt was not found.' }

$installerRtDir = Join-Path $distDir '_installer_rt'
$payloadAppDir = Join-Path $distDir '_payload_app'
$payloadNodeDir = Join-Path $distDir '_payload_node'
$payloadModulesDir = Join-Path $distDir '_payload_modules'

foreach ($target in @($stageDir, $runtimeWork, $installerRtDir, $payloadAppDir, $payloadNodeDir, $payloadModulesDir)) {
    if (Test-Path -LiteralPath $target) {
        $resolved = [IO.Path]::GetFullPath($target)
        $allowedRoot = [IO.Path]::GetFullPath($distDir) + [IO.Path]::DirectorySeparatorChar
        if (-not $resolved.StartsWith($allowedRoot, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Refusing to remove path outside qt/dist: $resolved"
        }
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}

New-Item -ItemType Directory -Path $stageDir, (Join-Path $stageDir 'node'), $runtimeWork -Force | Out-Null
Copy-Item -LiteralPath $exe -Destination (Join-Path $stageDir 'BetaMusicPlayer.exe')
Copy-Item -LiteralPath (Join-Path $qtDir 'app') -Destination $stageDir -Recurse
Copy-Item -LiteralPath (Join-Path $qtDir 'netease_server.js') -Destination $stageDir
Copy-Item -LiteralPath (Join-Path $qtDir 'app-icon.png') -Destination (Join-Path $stageDir 'app-icon.png')
Copy-Item -LiteralPath (Join-Path $qtDir 'app.ico') -Destination (Join-Path $stageDir 'app.ico')
if (Test-Path -LiteralPath (Join-Path $qtDir 'webview2\build\native\x64\WebView2Loader.dll')) {
    Copy-Item -LiteralPath (Join-Path $qtDir 'webview2\build\native\x64\WebView2Loader.dll') -Destination (Join-Path $stageDir 'WebView2Loader.dll')
}

$nodeExe = (Get-Command node.exe -ErrorAction Stop).Source
Copy-Item -LiteralPath $nodeExe -Destination (Join-Path $stageDir 'node\node.exe')

Copy-Item -LiteralPath (Join-Path $qtDir 'package.json') -Destination $runtimeWork
if (Test-Path -LiteralPath (Join-Path $qtDir 'package-lock.json')) {
    Copy-Item -LiteralPath (Join-Path $qtDir 'package-lock.json') -Destination $runtimeWork
}
Copy-Item -LiteralPath (Join-Path $qtDir 'scripts') -Destination $runtimeWork -Recurse
Push-Location $runtimeWork
try {
    Write-Host "[sidecar] Installing lean backend dependencies..."
    if (Test-Path -LiteralPath (Join-Path $qtDir 'node_modules')) {
        Copy-Item -LiteralPath (Join-Path $qtDir 'node_modules') -Destination (Join-Path $runtimeWork 'node_modules') -Recurse -Force
    } elseif (Test-Path -LiteralPath (Join-Path $runtimeWork 'package-lock.json')) {
        & npm.cmd ci --omit=dev --no-audit --no-fund --ignore-scripts --prefer-offline --maxsockets=2 --fetch-retries=5
        if ($LASTEXITCODE -ne 0) { throw 'Production sidecar dependency install failed.' }
    } else {
        & npm.cmd install --omit=dev --no-audit --no-fund --ignore-scripts --prefer-offline --maxsockets=2 --fetch-retries=5
        if ($LASTEXITCODE -ne 0) { throw 'Production sidecar dependency install failed.' }
    }
    & node.exe (Join-Path $runtimeWork 'scripts\patch-ncm-lyric.js')
    & node.exe (Join-Path $runtimeWork 'scripts\patch-qmusic-lyric.js')
    & node.exe (Join-Path $runtimeWork 'scripts\patch-qmusic-cookie.js')
    
    # Strip unnecessary documentation, tests, maps and type definitions to slim down the bundle
    Get-ChildItem -Path (Join-Path $runtimeWork 'node_modules') -Recurse -Directory -Include 'test', 'tests', 'docs', 'doc', 'examples', 'example', '.github', 'coverage', 'benchmark' -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem -Path (Join-Path $runtimeWork 'node_modules') -Recurse -File -Include '*.md', '*.ts', '*.map', '*.flow', '*.yml', '*.yaml' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
} finally {
    Pop-Location
}
Copy-Item -LiteralPath (Join-Path $runtimeWork 'node_modules') -Destination $stageDir -Recurse

foreach ($required in @(
    (Join-Path $stageDir 'node\node.exe'),
    (Join-Path $stageDir 'netease_server.js'),
    (Join-Path $stageDir 'node_modules\@neteasecloudmusicapienhanced\api'),
    (Join-Path $stageDir 'node_modules\@sansenjian\qq-music-api'),
    (Join-Path $stageDir 'node_modules\qrc-decoder')
)) {
    if (-not (Test-Path -LiteralPath $required)) { throw "Staged sidecar component is missing: $required" }
}

Write-Host "[windeployqt] Deploying Qt runtime without unused WebEngine/OpenGL fallback..."
& "$qtRoot\bin\windeployqt.exe" --release --no-translations --no-opengl-sw --no-compiler-runtime --qmldir (Join-Path $qtDir 'app\ui') (Join-Path $stageDir 'BetaMusicPlayer.exe')
if ($LASTEXITCODE -ne 0) { throw 'Qt runtime deployment failed.' }

# Remove optional software OpenGL renderer (20MB) to save package size
$openglSw = Join-Path $stageDir 'opengl32sw.dll'
if (Test-Path -LiteralPath $openglSw) { Remove-Item -LiteralPath $openglSw -Force }

# Deploy only essential Chinese/English translations (saves ~30MB of global locale files)
$transDir = Join-Path $stageDir 'translations'
New-Item -ItemType Directory -Path $transDir -Force | Out-Null
foreach ($lang in @('qt_zh_CN.qm', 'qt_en.qm')) {
    $src = Join-Path $qtRoot "translations\$lang"
    if (Test-Path -LiteralPath $src) {
        Copy-Item -LiteralPath $src -Destination $transDir -Force
    }
}

# Portable packages need an app-local MSVC runtime. windeployqt may only add
# the redistributable installer, which is insufficient on a clean machine.
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not (Test-Path -LiteralPath $vswhere)) { throw 'vswhere was not found.' }
$vsRoot = & $vswhere -latest -products '*' -property installationPath
$vcRedistRoot = Join-Path $vsRoot 'VC\Redist\MSVC'
$vcCrtDir = Get-ChildItem -LiteralPath $vcRedistRoot -Directory -Recurse -Filter 'Microsoft.VC143.CRT' |
    Where-Object { $_.FullName -match '\\x64\\Microsoft\.VC143\.CRT$' -and $_.FullName -notmatch '\\onecore\\' } |
    Sort-Object FullName -Descending | Select-Object -First 1
if (-not $vcCrtDir) { throw 'Microsoft VC143 x64 app-local runtime was not found.' }
Copy-Item -Path (Join-Path $vcCrtDir.FullName '*.dll') -Destination $stageDir -Force

foreach ($runtimeFile in @('platforms\qwindows.dll', 'vcruntime140.dll', 'msvcp140.dll')) {
    if (-not (Test-Path -LiteralPath (Join-Path $stageDir $runtimeFile))) {
        throw "Required Qt/VC runtime file is missing: $runtimeFile"
    }
}

$oldQuickBackend = $env:QT_QUICK_BACKEND
$env:QT_QUICK_BACKEND = 'software'
$appCheck = $null
try {
    $selfTestPassed = $false
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        $appCheck = Start-Process -FilePath (Join-Path $stageDir 'BetaMusicPlayer.exe') `
            -ArgumentList '--self-test' -WorkingDirectory $stageDir -WindowStyle Hidden -PassThru
        if (-not $appCheck.WaitForExit(30000)) {
            Stop-Process -Id $appCheck.Id -Force
            throw 'Staged application self-test timed out.'
        }
        if ($appCheck.ExitCode -eq 0) {
            $selfTestPassed = $true
            break
        }
        if ($attempt -eq 1 -and $appCheck.ExitCode -eq 3) {
            Write-Host "[self-test] Cold sidecar startup returned 3 (AV scan warmup), retrying once..."
            Start-Sleep -Seconds 2
            continue
        }
        throw "Staged application self-test failed with exit code $($appCheck.ExitCode)."
    }
    if (-not $selfTestPassed) { throw 'Staged application self-test failed.' }
} finally {
    if ($appCheck -and -not $appCheck.HasExited) { Stop-Process -Id $appCheck.Id -Force }
    $env:QT_QUICK_BACKEND = $oldQuickBackend
}

$cmakeText = Get-Content -LiteralPath (Join-Path $qtDir 'cpp\CMakeLists.txt') -Raw
$versionMatch = [regex]::Match($cmakeText, 'BETA_APP_VERSION="([^"]+)"')
if (-not $versionMatch.Success) {
    $versionMatch = [regex]::Match($cmakeText, 'project\(BetaMusicPlayerQt VERSION ([0-9.]+)')
}
if (-not $versionMatch.Success) { throw 'Unable to read application version from CMakeLists.txt.' }
$version = $versionMatch.Groups[1].Value

$notice = @(
    'Beta Music Player - Third Party Runtime Notices',
    '',
    'Qt 6.5.3 (LGPL/GPL/commercial, see https://www.qt.io/licensing/)',
    'Node.js (MIT)',
    '@neteasecloudmusicapienhanced/api',
    '@sansenjian/qq-music-api',
    '',
    'Detailed package licenses are included in node_modules.'
)
Set-Content -LiteralPath (Join-Path $stageDir 'THIRD_PARTY_NOTICES.txt') -Value $notice -Encoding UTF8

Write-Host "[package] Creating portable zip archive..."
$zipPath = Join-Path $distDir "Beta Music Player $version Portable.zip"
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
Compress-Archive -Path (Join-Path $stageDir '*') -DestinationPath $zipPath -CompressionLevel Optimal

Write-Host "[package] Preparing two-stage custom Qt installer payloads..."
New-Item -ItemType Directory -Path $installerRtDir, $payloadAppDir, $payloadNodeDir, $payloadModulesDir -Force | Out-Null

# 切分策略：将主程序、Node 引擎、媒体插件放入阶段 2 载荷；共享 Qt 界面运行库放入阶段 1，
# 让安装向导在双击后 <0.5s 即可展示欢迎页，同时在单文件 LZMA 中做到零重复体积。
$appOnlyTopEntries = @(
    'app',
    'node',
    'node_modules',
    'multimedia',
    'networkinformation',
    'sqldrivers',
    'tls',
    'app-icon.png',
    'app.ico',
    'BetaMusicPlayer.exe',
    'netease_server.js',
    'Qt6Multimedia.dll',
    'Qt6Sql.dll',
    'THIRD_PARTY_NOTICES.txt',
    'WebView2Loader.dll'
)

foreach ($entry in (Get-ChildItem -LiteralPath $stageDir)) {
    if ($entry.Name -eq 'node') {
        Copy-Item -Path (Join-Path $entry.FullName '*') -Destination $payloadNodeDir -Recurse -Force
    } elseif ($entry.Name -eq 'node_modules') {
        Copy-Item -Path (Join-Path $entry.FullName '*') -Destination $payloadModulesDir -Recurse -Force
    } elseif ($appOnlyTopEntries -contains $entry.Name) {
        Copy-Item -LiteralPath $entry.FullName -Destination (Join-Path $payloadAppDir $entry.Name) -Recurse -Force
    } else {
        Copy-Item -LiteralPath $entry.FullName -Destination (Join-Path $installerRtDir $entry.Name) -Recurse -Force
    }
}

Copy-Item -LiteralPath $installerExe -Destination (Join-Path $installerRtDir 'BetaMusicInstaller.exe') -Force
Copy-Item -LiteralPath (Join-Path $qtDir 'installer_ui') -Destination (Join-Path $installerRtDir 'installer_ui') -Recurse -Force

Write-Host "[self-test] Verifying custom Qt installer UI loads cleanly with staged runtime..."
$oldQuickBackend2 = $env:QT_QUICK_BACKEND
$env:QT_QUICK_BACKEND = 'software'
$instCheck = $null
try {
    $instCheck = Start-Process -FilePath (Join-Path $installerRtDir 'BetaMusicInstaller.exe') `
        -ArgumentList '--self-test' -WorkingDirectory $installerRtDir -WindowStyle Hidden -PassThru
    if (-not $instCheck.WaitForExit(20000)) {
        Stop-Process -Id $instCheck.Id -Force
        throw 'Staged installer UI self-test timed out.'
    }
    if ($instCheck.ExitCode -ne 0) {
        throw "Staged installer UI self-test failed with exit code $($instCheck.ExitCode)."
    }
} finally {
    if ($instCheck -and -not $instCheck.HasExited) { Stop-Process -Id $instCheck.Id -Force }
    $env:QT_QUICK_BACKEND = $oldQuickBackend2
}

Write-Host "[package] Compiling NSIS installer with LZMA solid compression..."
$makensis = Get-Command makensis.exe -ErrorAction SilentlyContinue
if (-not $makensis) {
    $candidates = @()
    foreach ($regKey in @('HKCU:\Software\NSIS', 'HKLM:\SOFTWARE\NSIS', 'HKLM:\SOFTWARE\WOW6432Node\NSIS')) {
        try {
            $v = (Get-ItemProperty -Path $regKey -ErrorAction SilentlyContinue).'(default)'
            if ($v) { $candidates += (Join-Path $v 'makensis.exe') }
        } catch {}
    }
    $localTools = Join-Path $env:LOCALAPPDATA 'BetaMusicPlayerBuildTools'
    if (Test-Path -LiteralPath $localTools) {
        Get-ChildItem -LiteralPath $localTools -Directory -Filter 'nsis*' -ErrorAction SilentlyContinue | ForEach-Object {
            $candidates += (Join-Path $_.FullName 'makensis.exe')
        }
    }
    $candidates += @(
        "$env:ProgramFiles\NSIS\makensis.exe",
        "${env:ProgramFiles(x86)}\NSIS\makensis.exe"
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            $makensis = Get-Item -LiteralPath $candidate
            break
        }
    }
}
if (-not $makensis) { throw 'NSIS makensis.exe was not found. Install NSIS 3 and add it to PATH.' }
$makensisPath = if ($makensis -is [IO.FileInfo]) {
    $makensis.FullName
} elseif ($makensis.Source) {
    $makensis.Source
} else {
    $makensis.Path
}
if (-not $makensisPath -or -not (Test-Path -LiteralPath $makensisPath)) {
    throw 'NSIS makensis.exe path could not be resolved.'
}
$setupPath = Join-Path $distDir "Beta Music Player Setup $version.exe"
& $makensisPath `
    "/INPUTCHARSET" "UTF8" `
    "/DVERSION=$version" `
    "/DRUNTIME_DIR=$installerRtDir" `
    "/DPAYLOAD_APP_DIR=$payloadAppDir" `
    "/DPAYLOAD_NODE_DIR=$payloadNodeDir" `
    "/DPAYLOAD_MODULES_DIR=$payloadModulesDir" `
    "/DOUTPUT_FILE=$setupPath" `
    (Join-Path $qtDir 'installer.nsi')
if ($LASTEXITCODE -ne 0) { throw 'NSIS installer build failed.' }

foreach ($tmpDir in @($runtimeWork, $installerRtDir, $payloadAppDir, $payloadNodeDir, $payloadModulesDir)) {
    if (Test-Path -LiteralPath $tmpDir) { Remove-Item -LiteralPath $tmpDir -Recurse -Force }
}
Write-Host "Portable: $zipPath"
Write-Host "Installer: $setupPath"
