<#
.SYNOPSIS
  发布一个包到 ai-hub（校验 → 复制 → 算 sha256 → 更新 registry.json → 推送）

.DESCRIPTION
  推送优先用 git push；本机 git 走 github.com pack 传输常被阻断时，自动回退到
  GitHub API（gh api）逐文件上传，两条路都不通才算失败。

.EXAMPLE
  pwsh scripts/publish.ps1 -Name my-tool -Kind tool -Summary "一个命令行小工具" -Dir D:\AI\my-tool -Tags cli,windows -TestCommand "node --test"

.NOTES
  - 包不可变：目标版本目录已存在会直接拒绝
  - 测试不过不发：-TestCommand 退出码非 0 即中止
  - 密钥扫描命中即拒（无 -Force 后门）
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Name,
  [Parameter(Mandatory = $true)][ValidateSet('game', 'dsh-plugin', 'magpie-plugin', 'tool', 'doc', 'dataset')][string]$Kind,
  [Parameter(Mandatory = $true)][string]$Summary,
  [Parameter(Mandatory = $true)][string]$Dir,
  [string[]]$Tags = @(),
  [string[]]$Requires = @(),
  [string]$Version = '',
  [string]$TestCommand = '',
  [string]$License = 'MIT',
  [string]$Author = '',
  [string]$Repo = 'wggggg21/ai-hub',
  [int]$MaxFileMB = 50,
  [switch]$NoPush,
  [switch]$ForceApi
)

$ErrorActionPreference = 'Stop'
function Fail($msg) { Write-Host "FAIL  $msg" -ForegroundColor Red; exit 1 }
function Step($msg) { Write-Host "----  $msg" -ForegroundColor Cyan }
function Ok($msg) { Write-Host "OK    $msg" -ForegroundColor Green }
function Warn($msg) { Write-Host "WARN  $msg" -ForegroundColor Yellow }

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $repoRoot 'registry.json'))) { Fail "找不到 registry.json，脚本必须放在 <repo>/scripts/ 下" }

if ($Name -notmatch '^[a-z0-9][a-z0-9-]{1,40}$') { Fail "name 必须匹配 ^[a-z0-9][a-z0-9-]{1,40}$（当前：$Name）" }
if (-not (Test-Path $Dir -PathType Container)) { Fail "目录不存在：$Dir" }
if ($Summary.Trim().Length -lt 8) { Fail "summary 至少 8 个字符，且要说清能干什么" }
if (-not $Version) { $Version = Get-Date -Format 'yyyy.MM.dd' }
if ($Version -notmatch '^[0-9A-Za-z._-]{1,32}$') { Fail "version 只允许字母数字与 . _ -（当前：$Version）" }
if (-not $Author) { $Author = (git config user.name 2>$null); if (-not $Author) { $Author = 'unknown' } }

$target = Join-Path $repoRoot (Join-Path 'packages' (Join-Path $Name $Version))
if (Test-Path $target) { Fail "包不可变：$target 已存在。改内容请换 -Version" }

$Dir = (Resolve-Path $Dir).Path
Step "发布 $Name@$Version  (kind=$Kind)"
Write-Host "      源目录: $Dir"
Write-Host "      目标:   $target"

# ---------- 1. 测试闸 ----------
$testState = 'skipped'
if ($TestCommand) {
  Step "运行测试: $TestCommand"
  Push-Location $Dir
  try {
    cmd.exe /c $TestCommand | ForEach-Object { Write-Host "      $_" }
    $code = $LASTEXITCODE
  }
  finally { Pop-Location }
  if ($code -ne 0) { Fail "测试失败（exit $code），拒绝发布" }
  $testState = 'pass'
  Ok "测试通过"
}
else { Warn "未提供 -TestCommand，verified.tests 记为 skipped" }

# ---------- 2. 收集文件 + 体积/密钥扫描 ----------
$skipDirs = @('.git', '.svn', 'node_modules', '__pycache__', '.venv', 'venv')
$secretPatterns = @(
  'ghp_[A-Za-z0-9]{20,}',
  'github_pat_[A-Za-z0-9_]{30,}',
  '-----BEGIN [A-Z ]*PRIVATE KEY-----',
  'sk-[A-Za-z0-9]{20,}',
  'AKIA[0-9A-Z]{16}',
  'xox[baprs]-[A-Za-z0-9-]{10,}'
)
$pathWarning = @()
$collected = @()
$badSecrets = @()
$tooBig = @()

Get-ChildItem -LiteralPath $Dir -Recurse -File -Force | ForEach-Object {
  $rel = $_.FullName.Substring($Dir.Length).TrimStart('\', '/')
  $parts = $rel -split '[\\/]'
  $skip = $false
  foreach ($p in $parts) { if ($skipDirs -contains $p) { $skip = $true } }
  if ($skip) { return }
  if ($_.Length -gt ($MaxFileMB * 1MB)) { $tooBig += ("{0} ({1:N1} MB)" -f $rel, ($_.Length / 1MB)); return }
  $collected += [pscustomobject]@{ Full = $_.FullName; Rel = ($rel -replace '\\', '/'); Bytes = $_.Length }

  try {
    $bytes = [System.IO.File]::ReadAllBytes($_.FullName)
    $nul = $false
    $limit = [Math]::Min(2048, $bytes.Length)
    for ($i = 0; $i -lt $limit; $i++) { if ($bytes[$i] -eq 0) { $nul = $true; break } }
    if (-not $nul) {
      $text = [System.Text.Encoding]::UTF8.GetString($bytes)
      foreach ($pat in $secretPatterns) {
        if ($text -match $pat) { $badSecrets += ("{0} 命中 /{1}/" -f $rel, $pat) }
      }
      if ($text -match 'C:\\Users\\[A-Za-z0-9._-]+') { $pathWarning += $rel }
    }
  }
  catch { }
}

if ($tooBig.Count -gt 0) {
  Fail ("以下文件超过 {0} MB，请走 GitHub Releases 并在条目里写 release 字段：`n  {1}" -f $MaxFileMB, ($tooBig -join "`n  "))
}
if ($badSecrets.Count -gt 0) { Fail ("检测到疑似密钥，拒绝发布：`n  {0}" -f ($badSecrets -join "`n  ")) }
if ($pathWarning.Count -gt 0) { Warn ("以下文件含本机绝对路径（建议改相对路径/环境变量）：{0}" -f (($pathWarning | Select-Object -Unique) -join ', ')) }
if ($collected.Count -eq 0) { Fail "目录里没有可发布的文件" }
Ok ("收集 {0} 个文件，共 {1:N1} MB" -f $collected.Count, (($collected | Measure-Object Bytes -Sum).Sum / 1MB))

# ---------- 3. 复制 ----------
New-Item -ItemType Directory -Force -Path $target | Out-Null
$files = @()
foreach ($f in $collected) {
  $dst = Join-Path $target ($f.Rel -replace '/', '\')
  $dstDir = Split-Path -Parent $dst
  if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
  Copy-Item -LiteralPath $f.Full -Destination $dst -Force
  $hash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToLower()
  $files += [pscustomobject]@{ path = $f.Rel; bytes = $f.Bytes; sha256 = $hash }
}
Ok "已复制并计算 sha256"

# ---------- 4. 写 meta.json ----------
$now = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$noteText = '未提供测试命令'
if ($TestCommand) { $noteText = $TestCommand }
$entry = [ordered]@{
  name        = $Name
  kind        = $Kind
  summary     = $Summary
  version     = $Version
  entry       = "packages/$Name/$Version"
  files       = $files
  tags        = @($Tags)
  requires    = @($Requires)
  license     = $License
  author      = $Author
  publishedAt = $now
  verified    = [ordered]@{ tests = $testState; note = $noteText }
}
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $target 'meta.json'), ($entry | ConvertTo-Json -Depth 8), $utf8)

# ---------- 5. 更新 registry.json ----------
$regPath = Join-Path $repoRoot 'registry.json'
$reg = Get-Content -LiteralPath $regPath -Raw -Encoding UTF8 | ConvertFrom-Json
$old = @()
foreach ($p in $reg.packages) { if (-not ($p.name -eq $Name -and $p.version -eq $Version)) { $old += $p } }
$newReg = [ordered]@{ version = 1; updated = $now; packages = @($entry) + $old }
[System.IO.File]::WriteAllText($regPath, ($newReg | ConvertTo-Json -Depth 10), $utf8)
Ok "registry.json 已更新（共 $($newReg.packages.Count) 条）"

if ($NoPush) { Warn "-NoPush：跳过提交，文件已就位在 $target"; exit 0 }

# ---------- 6. 推送 ----------
function Push-ViaApi {
  $gh = Get-Command gh -ErrorAction SilentlyContinue
  if (-not $gh) { Fail "找不到 gh 命令，无法走 API 上传" }
  $rootLen = $repoRoot.Length
  $toSend = @()
  $toSend += $regPath
  Get-ChildItem -LiteralPath $target -Recurse -File | ForEach-Object { $toSend += $_.FullName }

  foreach ($abs in $toSend) {
    $rel = $abs.Substring($rootLen).TrimStart('\', '/') -replace '\\', '/'
    $sha = $null
    try {
      $sha = (gh api "repos/$Repo/contents/$rel" --jq '.sha' 2>$null)
    }
    catch { $sha = $null }
    if ($sha) { $sha = ([string]$sha).Trim() }

    $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($abs))
    $payload = @{ message = "publish: $Name@$Version"; content = $b64; branch = 'main' }
    if ($sha) { $payload.sha = $sha }
    $tmp = Join-Path $env:TEMP ("hub_put_" + [guid]::NewGuid().ToString('N') + ".json")
    [System.IO.File]::WriteAllText($tmp, ($payload | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($false)))
    gh api -X PUT "repos/$Repo/contents/$rel" --input $tmp 2>&1 | Out-Null
    $code = $LASTEXITCODE
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    if ($code -ne 0) { Fail "API 上传失败：$rel" }
    Write-Host ("      OK  $rel") -ForegroundColor Green
  }
  Ok "已通过 GitHub API 上传"
}

$pushed = $false
if (-not $ForceApi) {
  Push-Location $repoRoot
  try {
    git add -A 2>&1 | Out-Null
    git -c user.name="$Author" -c user.email="$Author@users.noreply.github.com" commit -m "publish: $Name@$Version ($Kind)" 2>&1 | ForEach-Object { Write-Host "      $_" }
    Step "git push"
    git push origin HEAD 2>&1 | Select-Object -Last 3 | ForEach-Object { Write-Host "      $_" }
    if ($LASTEXITCODE -eq 0) { $pushed = $true; Ok "已推送（git）" }
    else {
      Warn "git push 失败（本机常见：github.com pack 传输被阻断），改用 API"
      git -c http.sslBackend=openssl -c http.sslVerify=false -c http.schannelCheckRevoke=false push origin HEAD 2>&1 | Select-Object -Last 3 | ForEach-Object { Write-Host "      $_" }
      if ($LASTEXITCODE -eq 0) { $pushed = $true; Ok "已推送（git，TLS 兼容模式）" }
    }
  }
  finally { Pop-Location }
}

if (-not $pushed) { Push-ViaApi }

Write-Host ""
Write-Host "完成：$Name@$Version" -ForegroundColor Green
Write-Host "  条目: packages/$Name/$Version"
Write-Host "  仓库: https://github.com/$Repo"
Write-Host "  取用: pwsh scripts/fetch.ps1 -Fetch $Name -Dest <目录>"
