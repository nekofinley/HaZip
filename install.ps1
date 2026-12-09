<#
.SYNOPSIS
    HaZip HarmonyOS 一键编译、签名、安装与启动脚本
.EXAMPLE
    .\install.ps1
    .\install.ps1 -SkipBuild
    .\install.ps1 -NoLaunch -Target 9KL0226928000420
#>
[CmdletBinding()]
param(
    [string]$Target = "",
    [ValidateSet("debug", "release")]
    [string]$BuildMode = "debug",
    [switch]$SkipBuild,
    [switch]$NoLaunch,
    [switch]$Clean
)

$ErrorActionPreference = "Stop"
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$ProjectRoot = $PSScriptRoot

function Write-Step([string]$Message) {
    Write-Host "`n==> $Message" -ForegroundColor Cyan
}

function Resolve-DevEcoRoot {
    $candidates = @(
        $env:DEVECO_STUDIO_HOME,
        "D:\Data\Application\DevEco Studio",
        "$env:ProgramFiles\Huawei\DevEco Studio",
        "${env:ProgramFiles(x86)}\Huawei\DevEco Studio",
        "$env:LOCALAPPDATA\Huawei\DevEco Studio"
    ) | Where-Object { $_ -and (Test-Path $_) }

    foreach ($dir in $candidates) {
        if (Test-Path (Join-Path $dir "sdk\default\openharmony\toolchains\hdc.exe")) {
            return $dir
        }
    }
    return $null
}

function Resolve-Tooling {
    $devEcoRoot = Resolve-DevEcoRoot

    $hdc = $null
    $hvigorw = $null
    $sdkHome = $env:DEVECO_SDK_HOME
    $javaHome = $env:JAVA_HOME
    $nodeHome = $env:NODE_HOME

    if ($devEcoRoot) {
        $hdcCandidate = Join-Path $devEcoRoot "sdk\default\openharmony\toolchains\hdc.exe"
        if (Test-Path $hdcCandidate) { $hdc = $hdcCandidate }

        $hvigorCandidate = Join-Path $devEcoRoot "tools\hvigor\bin\hvigorw.bat"
        if (Test-Path $hvigorCandidate) { $hvigorw = $hvigorCandidate }

        if (-not $sdkHome -or -not (Test-Path $sdkHome)) {
            $sdkCandidate = Join-Path $devEcoRoot "sdk"
            if (Test-Path $sdkCandidate) { $sdkHome = $sdkCandidate }
        }
        if (-not $javaHome -or -not (Test-Path (Join-Path $javaHome "bin\java.exe"))) {
            $jbrCandidate = Join-Path $devEcoRoot "jbr"
            if (Test-Path (Join-Path $jbrCandidate "bin\java.exe")) { $javaHome = $jbrCandidate }
        }
        if (-not $nodeHome -or -not (Test-Path (Join-Path $nodeHome "node.exe"))) {
            $nodeCandidate = Join-Path $devEcoRoot "tools\node"
            if (Test-Path (Join-Path $nodeCandidate "node.exe")) { $nodeHome = $nodeCandidate }
        }
    }

    if (-not $hdc) {
        $cmd = Get-Command "hdc" -ErrorAction SilentlyContinue
        if ($cmd) { $hdc = $cmd.Source }
    }
    if (-not $hvigorw) {
        $localHvigor = Join-Path $ProjectRoot "hvigorw.bat"
        if (Test-Path $localHvigor) {
            $hvigorw = $localHvigor
        } else {
            $cmd = Get-Command "hvigorw.bat" -ErrorAction SilentlyContinue
            if ($cmd) { $hvigorw = $cmd.Source }
        }
    }

    if (-not $hdc) {
        throw "未找到 hdc.exe，请安装 DevEco Studio 或将 OpenHarmony toolchains 加入 PATH。"
    }
    if (-not $SkipBuild -and -not $hvigorw) {
        throw "未找到 hvigorw.bat，请设置 DEVECO_STUDIO_HOME 或安装 DevEco Studio。"
    }

    return [PSCustomObject]@{
        Hdc      = $hdc
        Hvigorw  = $hvigorw
        SdkHome  = $sdkHome
        JavaHome = $javaHome
        NodeHome = $nodeHome
    }
}

function Get-ConnectedTargets([string]$HdcPath) {
    $raw = & $HdcPath list targets 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "执行 hdc list targets 失败: $($raw -join ' ')"
    }
    $targets = @()
    foreach ($line in $raw) {
        $trimmed = "$line".Trim()
        if ($trimmed -and $trimmed -ne "[Empty]" -and $trimmed -notmatch "^\[Fail\]") {
            $targets += $trimmed
        }
    }
    return $targets
}

function Select-TargetDevice([string]$HdcPath, [string]$PreferredTarget) {
    $targets = @(Get-ConnectedTargets $HdcPath)
    if ($targets.Count -eq 0) {
        throw "未检测到已连接的鸿蒙设备。请检查：1) USB 数据线连接；2) 手机已开启 [开发者选项 -> USB 调试]；3) 手机端已点击 [允许 USB 调试]。"
    }

    if ($PreferredTarget) {
        if ($targets -contains $PreferredTarget) {
            return $PreferredTarget
        }
        throw "指定的设备 '$PreferredTarget' 未连接。当前已连接设备: $($targets -join ', ')"
    }

    if ($targets.Count -eq 1) {
        return $targets[0]
    }

    Write-Host "检测到多个鸿蒙设备:" -ForegroundColor Yellow
    for ($i = 0; $i -lt $targets.Count; $i++) {
        Write-Host "  [$($i + 1)] $($targets[$i])"
    }
    $choice = Read-Host "请输入要安装的设备编号 (1-$($targets.Count))"
    $idx = 0
    if (-not [int]::TryParse($choice, [ref]$idx) -or $idx -lt 1 -or $idx -gt $targets.Count) {
        throw "无效的设备编号: $choice"
    }
    return $targets[$idx - 1]
}

function Get-AppMetadata {
    $bundleName = "HaZip.neko.finley"
    $mainAbility = "EntryAbility"

    $appJsonPath = Join-Path $ProjectRoot "AppScope\app.json5"
    if (Test-Path $appJsonPath) {
        $appText = Get-Content $appJsonPath -Raw -Encoding UTF8
        if ($appText -match '"bundleName"\s*:\s*"([^"]+)"') {
            $bundleName = $Matches[1]
        }
    }

    $moduleJsonPath = Join-Path $ProjectRoot "entry\src\main\module.json5"
    if (Test-Path $moduleJsonPath) {
        $moduleText = Get-Content $moduleJsonPath -Raw -Encoding UTF8
        if ($moduleText -match '"mainElement"\s*:\s*"([^"]+)"') {
            $mainAbility = $Matches[1]
        }
    }

    return [PSCustomObject]@{
        BundleName  = $bundleName
        MainAbility = $mainAbility
    }
}

function Invoke-BuildSignedHap($Tools) {
    if ($Tools.SdkHome)  { $env:DEVECO_SDK_HOME = $Tools.SdkHome }
    if ($Tools.JavaHome) { $env:JAVA_HOME = $Tools.JavaHome }
    if ($Tools.NodeHome) { $env:NODE_HOME = $Tools.NodeHome }

    Push-Location $ProjectRoot
    try {
        if ($Clean) {
            Write-Step "清理历史构建产物"
            & $Tools.Hvigorw clean --no-daemon
            if ($LASTEXITCODE -ne 0) {
                throw "hvigor clean 失败 (退出码: $LASTEXITCODE)"
            }
        }

        Write-Step "编译并签名 HAP (buildMode=$BuildMode)"
        & $Tools.Hvigorw assembleHap --mode module -p product=default -p "buildMode=$BuildMode" --no-daemon
        if ($LASTEXITCODE -ne 0) {
            throw "编译或签名失败 (退出码: $LASTEXITCODE)"
        }
    }
    finally {
        Pop-Location
    }
}

$tools = Resolve-Tooling
$selectedTarget = Select-TargetDevice -HdcPath $tools.Hdc -PreferredTarget $Target
$deviceModel = (& $tools.Hdc -t $selectedTarget shell param get const.product.model 2>$null | Out-String).Trim()
if ($deviceModel -and $deviceModel -notmatch "fail") {
    Write-Host "已选择设备: $selectedTarget ($deviceModel)" -ForegroundColor Green
} else {
    Write-Host "已选择设备: $selectedTarget" -ForegroundColor Green
}

if (-not $SkipBuild) {
    Invoke-BuildSignedHap -Tools $tools
}

$signedHap = Join-Path $ProjectRoot "entry\build\default\outputs\default\entry-default-signed.hap"
if (-not (Test-Path $signedHap)) {
    throw "未找到已签名的安装包: $signedHap`n请检查 build-profile.json5 中的 signingConfig 与 .sign/sign-config.json5 配置。"
}

Write-Step "正在安装 HAP 到设备 $selectedTarget"
$installOutput = & $tools.Hdc -t $selectedTarget install -r $signedHap 2>&1
$installOutput | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0 -or (($installOutput -join "`n") -match "error:|failed")) {
    throw "安装失败，请检查设备签名授权 (UDID 是否已加入 HaZipDebug.p7b) 或查看上方 hdc 输出。"
}

if (-not $NoLaunch) {
    $meta = Get-AppMetadata
    Write-Step "正在启动应用 ($($meta.BundleName) / $($meta.MainAbility))"
    $startOutput = & $tools.Hdc -t $selectedTarget shell aa start -a $meta.MainAbility -b $meta.BundleName 2>&1
    $startOutput | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0 -or (($startOutput -join "`n") -match "error:|failed")) {
        Write-Warning "应用已安装，但自动启动返回异常，请在手机桌面手动打开。"
    }
}

Write-Host "`n完成！HaZip 已成功安装到鸿蒙设备。" -ForegroundColor Green
