# 在 Android 模拟器上跑完整版（含 A 的真讲题接口）
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$mobile = Join-Path $root 'mobile'
$sdk = "$env:LOCALAPPDATA\Android\Sdk"
$adb = Join-Path $sdk 'platform-tools\adb.exe'

Set-Location $mobile

Write-Host ''
Write-Host '[1/4] 检查后端' -ForegroundColor Cyan
try {
    $h = Invoke-RestMethod -Uri 'http://127.0.0.1:8000/api/v1/health' -TimeoutSec 5
    Write-Host ('      正常，ai_mode=' + $h.data.ai_mode) -ForegroundColor Green
} catch {
    Write-Host '      警告：后端没起来，登录会失败。先在另一个窗口跑 start_backend.ps1' -ForegroundColor Yellow
}

Write-Host '[2/4] 检查模拟器' -ForegroundColor Cyan
$deviceId = $null
if (Test-Path $adb) {
    $devices = & $adb devices 2>$null | Out-String
    if ($devices -match '(emulator-\d+)\s+device') {
        $deviceId = $Matches[1]
        Write-Host "      已连接：$deviceId" -ForegroundColor Green
    }
}
if (-not $deviceId) {
    Write-Host '      没检测到模拟器。请先在 Android Studio → Device Manager 点 ▶ 启动，等到安卓桌面' -ForegroundColor Yellow
    Read-Host '按回车退出'
    exit 1
}

Write-Host '[3/4] flutter pub get' -ForegroundColor Cyan
& flutter pub get
if ($LASTEXITCODE -ne 0) {
    Write-Host 'XXX pub get 失败' -ForegroundColor Red
    Read-Host '按回车退出'
    exit 1
}

Write-Host ''
Write-Host '[4/4] 编译并安装（首次 10-20 分钟，卡住就杀 java 重试）' -ForegroundColor Green
Write-Host '      已注入服务地址 10.0.2.2:8000，启动后直接进登录页' -ForegroundColor DarkGray
Write-Host ''
& flutter run -d $deviceId --dart-define=TEACHING_API_BASE_URL=http://10.0.2.2:8000/api/v1
