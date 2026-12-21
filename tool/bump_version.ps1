<#
版本号递增（规则与 tool/bump_version.sh 完全一致）：
  三段式 X.Y.Z，每段均为单个数字 0-9
    - 末位 Z +1；Z 到 9 后再 +1 则 Z 归 0、Y +1
    - Y 满 10 则 Y 归 0、X +1（X 不设上限）
    - versionCode（构建号）每次固定 +1
  同时写回 pubspec.yaml 与 android/local.properties。

用法：
  powershell -File tool/bump_version.ps1                       # 按规则自动递增
  powershell -File tool/bump_version.ps1 -VersionName 1.2.5    # 直接指定 versionName（versionCode 仍 +1）
  powershell -File tool/bump_version.ps1 -DryRun               # 仅预览，不写文件
#>
param(
  [string]$VersionName,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root    = Split-Path -Parent $PSScriptRoot
$pubspec = Join-Path $root 'pubspec.yaml'
$localprop = Join-Path $root 'android\local.properties'

# 读取当前版本，形如 1.2.5+148
$line = Select-String -Path $pubspec -Pattern '^version:' | Select-Object -First 1
if (-not $line) { throw "无法在 pubspec.yaml 中找到 version 字段" }
$current = ($line.Line -replace '^version:\s*', '').Trim()
$name, $codeStr = $current -split '\+'
if (-not $name -or -not $codeStr) { throw "无法解析版本号：$current" }
$code = [int]$codeStr

if ($VersionName) {
  $newName = $VersionName
} else {
  $parts = $name -split '\.'
  $major = [int]$parts[0]
  $minor = [int]$parts[1]
  $patch = [int]$parts[2] + 1
  if ($patch -ge 10) {
    $patch = 0
    $minor += 1
    if ($minor -ge 10) {
      $minor = 0
      $major += 1
    }
  }
  $newName = "$major.$minor.$patch"
}
$newCode = $code + 1

if ($DryRun) {
  Write-Output "[DryRun] 版本将更新：$current -> $newName+$newCode"
  Write-Output "  versionName = $newName"
  Write-Output "  versionCode = $newCode"
  exit 0
}

# 写回 pubspec.yaml
$content = Get-Content $pubspec -Raw -Encoding UTF8
$content = [regex]::Replace($content, '(?m)^version:.*$', "version: $newName+$newCode")
[System.IO.File]::WriteAllText($pubspec, $content, (New-Object System.Text.UTF8Encoding($false)))

# 写回 android/local.properties
if (Test-Path $localprop) {
  $lp = Get-Content $localprop -Raw -Encoding UTF8
  $lp = [regex]::Replace($lp, '(?m)^flutter\.versionName=.*$', "flutter.versionName=$newName")
  $lp = [regex]::Replace($lp, '(?m)^flutter\.versionCode=.*$', "flutter.versionCode=$newCode")
  [System.IO.File]::WriteAllText($localprop, $lp, (New-Object System.Text.UTF8Encoding($false)))
}

Write-Output "版本已更新：$current -> $newName+$newCode"
Write-Output "  versionName = $newName"
Write-Output "  versionCode = $newCode"
