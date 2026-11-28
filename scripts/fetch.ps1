<#
.SYNOPSIS
  从 ai-hub 搜索 / 取用包，并强制校验 sha256

.EXAMPLE
  pwsh scripts/fetch.ps1 -Search roguelike
  pwsh scripts/fetch.ps1 -Fetch xiuxian-simulator -Dest D:\AI\got

.NOTES
  网络优先走 api.github.com（比 raw.githubusercontent.com 稳）；失败自动回退 raw。
#>
[CmdletBinding()]
param(
  [string]$Search = '',
  [string]$Fetch = '',
  [string]$Dest = '',
  [string]$Repo = 'wggggg21/ai-hub',
  [string]$Ref = 'main',
  [switch]$Json
)

$ErrorActionPreference = 'Stop'
function Fail($msg) { Write-Host "FAIL  $msg" -ForegroundColor Red; exit 1 }

function Get-Registry {
  $json = $null
  try {
    $r = Invoke-WebRequest -Uri "https://api.github.com/repos/$Repo/contents/registry.json?ref=$Ref" `
      -Headers @{ 'Accept' = 'application/vnd.github.raw'; 'User-Agent' = 'ai-hub-fetch' } -UseBasicParsing -TimeoutSec 30
    $json = $r.Content
  }
  catch { Write-Host "INFO  api.github.com 取 registry 失败，回退 raw：$($_.Exception.Message)" -ForegroundColor Yellow }

  if (-not $json) {
    $r = Invoke-WebRequest -Uri "https://raw.githubusercontent.com/$Repo/$Ref/registry.json" -UseBasicParsing -TimeoutSec 30
    $json = $r.Content
  }
  if ($json -is [byte[]]) { $json = [System.Text.Encoding]::UTF8.GetString($json) }
  return ($json | ConvertFrom-Json)
}

function Get-PackageFile($entryPath, $relPath, $sha) {
  $uriApi = "https://api.github.com/repos/$Repo/contents/$entryPath/$relPath?ref=$Ref"
  $tmp = [System.IO.Path]::GetTempFileName()
  $ok = $false
  try {
    $r = Invoke-WebRequest -Uri $uriApi -Headers @{ 'Accept' = 'application/vnd.github.raw'; 'User-Agent' = 'ai-hub-fetch' } -UseBasicParsing -TimeoutSec 60
    if ($r.Content -is [byte[]]) { [System.IO.File]::WriteAllBytes($tmp, $r.Content) } else { [System.IO.File]::WriteAllText($tmp, $r.Content) }
    $ok = $true
  }
  catch {
    try {
      $r = Invoke-WebRequest -Uri "https://raw.githubusercontent.com/$Repo/$Ref/$entryPath/$relPath" -UseBasicParsing -TimeoutSec 60
      if ($r.Content -is [byte[]]) { [System.IO.File]::WriteAllBytes($tmp, $r.Content) } else { [System.IO.File]::WriteAllText($tmp, $r.Content) }
      $ok = $true
    }
    catch { Write-Host "FAIL  下载失败：$relPath — $($_.Exception.Message)" -ForegroundColor Red }
  }
  if (-not $ok) { Remove-Item $tmp -Force -ErrorAction SilentlyContinue; return $null }

  $got = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLower()
  if ($sha -and $got -ne $sha.ToLower()) {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    Write-Host "FAIL  sha256 不符，拒绝使用：$relPath (期望 $sha, 实得 $got)" -ForegroundColor Red
    return $null
  }
  return $tmp
}

$reg = Get-Registry
if (-not $reg) { Fail "读不到 registry.json" }

# ---------- 搜索 ----------
if ($Search -and -not $Fetch) {
  $tokens = ($Search -split '\s+') | Where-Object { $_ }
  $hits = @()
  foreach ($p in $reg.packages) {
    $hay = (@($p.name, $p.kind, $p.summary) + @($p.tags)) -join ' '
    $all = $true
    foreach ($t in $tokens) { if ($hay -notmatch [regex]::Escape($t)) { $all = $false; break } }
    if ($all) { $hits += $p }
  }
  if ($Json) { $hits | ConvertTo-Json -Depth 6; exit 0 }
  if ($hits.Count -eq 0) { Write-Host "没有匹配的包（关键词：$Search）" -ForegroundColor Yellow; exit 0 }
  $hits | Select-Object name, version, kind, @{n = 'tags'; e = { $_.tags -join ',' } }, summary |
    Format-Table -AutoSize | Out-String -Width 200 | Write-Host
  Write-Host ("共 {0} 条。取用：pwsh scripts/fetch.ps1 -Fetch <name> -Dest <目录>" -f $hits.Count)
  exit 0
}

# ---------- 取用 ----------
if ($Fetch) {
  $name = $Fetch
  $ver = $null
  if ($Fetch -match '^(.+)@(.+)$') { $name = $matches[1]; $ver = $matches[2] }

  $cands = @()
  foreach ($p in $reg.packages) {
    if ($p.name -ne $name) { continue }
    if ($ver -and $p.version -ne $ver) { continue }
    $cands += $p
  }
  if ($cands.Count -eq 0) { Fail "registry 里没有 $Fetch" }
  $pkg = $cands[0]   # registry 已按 publishedAt 降序

  $root = if ($Dest) { $Dest } else { (Get-Location).Path }
  $outDir = Join-Path $root (Join-Path $pkg.name $pkg.version)
  New-Item -ItemType Directory -Force -Path $outDir | Out-Null

  Write-Host ("取用 {0}@{1}  ({2} 个文件) → {3}" -f $pkg.name, $pkg.version, @($pkg.files).Count, $outDir) -ForegroundColor Cyan
  $fail = 0
  foreach ($f in $pkg.files) {
    $tmp = Get-PackageFile $pkg.entry $f.path $f.sha256
    if (-not $tmp) { $fail++; continue }
    $dst = Join-Path $outDir ($f.path -replace '/', '\')
    $dstDir = Split-Path -Parent $dst
    if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
    Move-Item -LiteralPath $tmp -Destination $dst -Force
    Write-Host ("  OK  {0}  ({1} bytes)" -f $f.path, $f.bytes) -ForegroundColor Green
  }

  if ($fail -gt 0) { Fail "$fail 个文件未通过校验，包不完整，请勿使用" }
  if ($pkg.requires -and @($pkg.requires).Count -gt 0) {
    Write-Host ("注意  运行前提：{0}" -f (@($pkg.requires) -join ', ')) -ForegroundColor Yellow
  }
  if ($pkg.verified) { Write-Host ("说明  验证记录：{0}" -f ($pkg.verified | ConvertTo-Json -Compress)) -ForegroundColor DarkGray }
  Write-Host "完成：$outDir" -ForegroundColor Green
  exit 0
}

Write-Host "用法："
Write-Host "  pwsh scripts/fetch.ps1 -Search <关键词>"
Write-Host "  pwsh scripts/fetch.ps1 -Fetch <name>[@version] -Dest <目录>"
