<#
.SYNOPSIS
  从 ai-hub 搜索 / 取用包，并强制校验 sha256

.EXAMPLE
  pwsh scripts/fetch.ps1 -Search roguelike
  pwsh scripts/fetch.ps1 -Fetch xiuxian-simulator -Dest D:\AI\got

.NOTES
  下载优先走 gh（base64 通道，二进制安全、本机最稳），失败回退 Invoke-WebRequest
  （api.github.com → raw.githubusercontent.com）。每个文件最多重试 3 次。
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
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

function Fail($msg) { Write-Host "FAIL  $msg" -ForegroundColor Red; exit 1 }
function Warn($msg) { Write-Host "WARN  $msg" -ForegroundColor Yellow }

$hasGh = [bool](Get-Command gh -ErrorAction SilentlyContinue)
$script:lastError = ''

function Test-Base64($s) {
  if (-not $s) { return $false }
  return ($s -match '^[A-Za-z0-9+/=\s]+$') -and ($s.Length -ge 4)
}

function Gh-Bytes($apiPath) {
  if (-not $hasGh) { return $null }
  try {
    $b64 = gh api $apiPath --jq '.content' 2>$null
    if (-not (Test-Base64 ([string]$b64))) { return $null }
    $clean = ([string]$b64) -replace '\s', ''
    return ,([Convert]::FromBase64String($clean))
  }
  catch { return $null }
}

function Iwr-Bytes($urls) {
  foreach ($u in $urls) {
    try {
      $r = Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 45 `
        -Headers @{ 'Accept' = 'application/vnd.github.raw'; 'User-Agent' = 'ai-hub-fetch' }
      if ($r.Content -is [byte[]]) {
        if ($r.Content.Length -gt 0) { return ,$r.Content }
      }
      else {
        $b = [System.Text.Encoding]::UTF8.GetBytes([string]$r.Content)
        if ($b.Length -gt 0) { return ,$b }
      }
    }
    catch { $script:lastError = $_.Exception.Message }
  }
  return $null
}

function Get-RegistryJson {
  for ($i = 1; $i -le 3; $i++) {
    $bytes = Gh-Bytes "repos/$Repo/contents/registry.json?ref=$Ref"
    if ($bytes -and $bytes.Length -gt 0) { return [System.Text.Encoding]::UTF8.GetString([byte[]]$bytes) }

    $bytes = Iwr-Bytes @(
      "https://api.github.com/repos/$Repo/contents/registry.json?ref=$Ref",
      "https://raw.githubusercontent.com/$Repo/$Ref/registry.json"
    )
    if ($bytes -and $bytes.Length -gt 0) { return [System.Text.Encoding]::UTF8.GetString([byte[]]$bytes) }
    Start-Sleep -Milliseconds (250 * $i)
  }
  return $null
}

function Curl-Bytes($url) {
  $tmp = [System.IO.Path]::GetTempFileName()
  $cfg = [System.IO.Path]::GetTempFileName()
  $tok = ''
  if ($hasGh) { try { $tok = ([string](gh auth token 2>$null)).Trim() } catch { $tok = '' } }
  $lines = @(
    'silent',
    'location',
    'fail',
    'max-time = 90',
    "output = `"$tmp`"",
    "url = `"$url`"",
    'header = "Accept: application/vnd.github.raw"',
    'header = "User-Agent: ai-hub-fetch"'
  )
  if ($tok) { $lines += "header = `"Authorization: Bearer $tok`"" }
  [System.IO.File]::WriteAllLines($cfg, $lines, (New-Object System.Text.UTF8Encoding($false)))
  try {
    curl.exe -K $cfg 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { $script:lastError = "curl exit $LASTEXITCODE"; return $null }
    if ((Test-Path $tmp) -and (Get-Item $tmp).Length -gt 0) { return ,([System.IO.File]::ReadAllBytes($tmp)) }
    $script:lastError = 'curl 返回空内容'
    return $null
  }
  catch { $script:lastError = $_.Exception.Message; return $null }
  finally { Remove-Item $cfg -Force -ErrorAction SilentlyContinue; Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
}

function Get-PackageBytes($entryPath, $relPath) {
  for ($i = 1; $i -le 3; $i++) {
    # 1) curl（本机最稳）：直连 api.github.com
    $bytes = Curl-Bytes "https://api.github.com/repos/$Repo/contents/$entryPath/${relPath}?ref=$Ref"
    if ($bytes -and $bytes.Length -gt 0) { return ,$bytes }
    # 2) gh base64 通道
    if ($hasGh) {
      try {
        $raw = gh api "repos/$Repo/contents/$entryPath/${relPath}?ref=$Ref" --jq '.sha' 2>$null
        $sha = ([string]$raw).Trim()
        if ($sha -match '^[0-9a-fA-F]{40}$') {
          $bytes = Gh-Bytes "repos/$Repo/git/blobs/$sha"
          if ($bytes -and $bytes.Length -gt 0) { return ,$bytes }
        }
      }
      catch { $script:lastError = $_.Exception.Message }
    }
    # 3) IWR 兜底
    $bytes = Iwr-Bytes @(
      "https://raw.githubusercontent.com/$Repo/$Ref/$entryPath/$relPath"
    )
    if ($bytes -and $bytes.Length -gt 0) { return ,$bytes }
    Start-Sleep -Milliseconds (250 * $i)
  }
  return $null
}

$jsonText = Get-RegistryJson
if (-not $jsonText) { Fail "读不到 registry.json（网络或仓库地址问题）：$script:lastError" }
$reg = $jsonText | ConvertFrom-Json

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
  if ($hits.Count -eq 0) { Warn "没有匹配的包（关键词：$Search）"; exit 0 }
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
  $pkg = $cands[0]

  if ($Dest) { $root = $Dest } else { $root = (Get-Location).Path }
  $outDir = Join-Path $root (Join-Path $pkg.name $pkg.version)
  New-Item -ItemType Directory -Force -Path $outDir | Out-Null

  Write-Host ("取用 {0}@{1}  ({2} 个文件) → {3}" -f $pkg.name, $pkg.version, @($pkg.files).Count, $outDir) -ForegroundColor Cyan
  $fail = 0
  foreach ($f in $pkg.files) {
    $bytes = [byte[]](Get-PackageBytes $pkg.entry $f.path)
    if (-not $bytes -or $bytes.Length -eq 0) {
      Write-Host ("  FAIL  下载失败：{0}  ({1})" -f $f.path, $script:lastError) -ForegroundColor Red
      $fail++
      continue
    }

    $tmp = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllBytes($tmp, $bytes)
    $got = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLower()
    if ($f.sha256 -and $got -ne ([string]$f.sha256).ToLower()) {
      Remove-Item $tmp -Force -ErrorAction SilentlyContinue
      Write-Host ("  FAIL  sha256 不符，拒绝使用：{0}（期望 {1}，实得 {2}）" -f $f.path, $f.sha256, $got) -ForegroundColor Red
      $fail++
      continue
    }

    $dst = Join-Path $outDir ($f.path -replace '/', '\')
    $dstDir = Split-Path -Parent $dst
    if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
    Move-Item -LiteralPath $tmp -Destination $dst -Force
    Write-Host ("  OK  {0}  ({1} bytes, sha256 ok)" -f $f.path, $f.bytes) -ForegroundColor Green
  }

  if ($fail -gt 0) { Fail "$fail 个文件未通过校验，包不完整，请勿使用" }
  if ($pkg.requires -and @($pkg.requires).Count -gt 0) {
    Warn ("运行前提：{0}" -f (@($pkg.requires) -join ', '))
  }
  if ($pkg.verified) { Write-Host ("说明  验证记录：{0}" -f ($pkg.verified | ConvertTo-Json -Compress)) -ForegroundColor DarkGray }
  Write-Host "完成：$outDir" -ForegroundColor Green
  exit 0
}

Write-Host "用法："
Write-Host "  pwsh scripts/fetch.ps1 -Search <关键词>"
Write-Host "  pwsh scripts/fetch.ps1 -Fetch <name>[@version] -Dest <目录>"
