# 一键出 IPA（Windows）：建 GitHub 仓库 -> 云端 macOS 编译 -> 自动下载 IPA
#
# 用法：
#   1) 打开 https://github.com/settings/tokens 新建 token（勾 repo + workflow）
#   2) 在本目录右键 -> 在终端中打开，执行：
#        pwsh -File .\一键出IPA.ps1
#      按提示粘贴 token（不会保存到文件，只在本次进程内存里）
#   3) 跑完会在本目录生成 TVBox-unsigned.ipa
#
# 也可以先把 token 放进环境变量再跑：
#        $env:GH_TOKEN="ghp_xxx"; pwsh -File .\一键出IPA.ps1

param(
    [string]$Token = $env:GH_TOKEN,
    [string]$RepoName = "tvbox-ios"
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

if ([string]::IsNullOrWhiteSpace($Token)) {
    $Token = Read-Host "粘贴 GitHub 令牌（需 repo + workflow 权限）"
}
$Token = $Token.Trim()

$headers = @{
    Authorization          = "Bearer $Token"
    Accept                 = "application/vnd.github+json"
    "X-GitHub-Api-Version" = "2022-11-28"
    "User-Agent"           = "tvbox-ios-builder"
}

function Api($method, $url, $body) {
    if ($null -eq $body) {
        return Invoke-RestMethod -Method $method -Uri $url -Headers $headers
    }
    return Invoke-RestMethod -Method $method -Uri $url -Headers $headers -Body ($body | ConvertTo-Json -Depth 6) -ContentType "application/json"
}

Write-Host "== 1/4 校验令牌 ==" -ForegroundColor Cyan
$me = Api GET "https://api.github.com/user" $null
$owner = $me.login
Write-Host "账号：$owner"

Write-Host "== 2/4 建仓库并推送代码 ==" -ForegroundColor Cyan
try {
    Api POST "https://api.github.com/user/repos" @{ name = $RepoName; private = $false; auto_init = $false } | Out-Null
    Write-Host "已创建仓库 $owner/$RepoName"
} catch {
    Write-Host "仓库已存在或创建被拒，继续用现有仓库：$owner/$RepoName"
}

if (-not (Test-Path (Join-Path $root ".git"))) {
    git init -b main | Out-Null
}
git checkout -b main 2>$null | Out-Null
git add -A | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
git -c user.name="tvbox-builder" -c user.email="tvbox-builder@local" commit -m "build: $stamp" --allow-empty | Out-Null

$remoteUrl = "https://x-access-token:$Token@github.com/$owner/$RepoName.git"
git remote remove origin 2>$null | Out-Null
git remote add origin $remoteUrl
git push -u origin main --force | Out-Null
Write-Host "推送完成"

Write-Host "== 3/4 触发云端编译（GitHub macOS 机器）==" -ForegroundColor Cyan
$workflows = Api GET "https://api.github.com/repos/$owner/$RepoName/actions/workflows" $null
$wf = $workflows.workflows | Where-Object { $_.path -like "*build.yml*" } | Select-Object -First 1
if ($null -eq $wf) { throw "没找到 build.yml 工作流，确认 .github/workflows 已推送" }

$before = (Api GET "https://api.github.com/repos/$owner/$RepoName/actions/runs?per_page=10" $null).workflow_runs | Select-Object -ExpandProperty id
Api POST "https://api.github.com/repos/$owner/$RepoName/actions/workflows/$($wf.id)/dispatches" @{ ref = "main" } | Out-Null
Write-Host "已提交编译任务，等待 GitHub 分配 macOS 机器…（排队可能较久，通常 5~15 分钟）"

$runId = $null
$deadline = (Get-Date).AddMinutes(30)
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 15
    $runs = (Api GET "https://api.github.com/repos/$owner/$RepoName/actions/runs?per_page=10" $null).workflow_runs
    $new = $runs | Where-Object { $before -notcontains $_.id } | Select-Object -First 1
    if ($null -eq $new) { Write-Host "  等待排队…"; continue }
    $runId = $new.id
    Write-Host "  状态：$($new.status) / $($new.conclusion)"
    if ($new.status -eq "completed") { break }
}

if ($null -eq $runId) { throw "超时没等到编译任务，去仓库 Actions 页看下原因" }

$run = Api GET "https://api.github.com/repos/$owner/$RepoName/actions/runs/$runId" $null
if ($run.conclusion -ne "success") {
    throw "编译失败（$($run.conclusion)）。打开 $($run.html_url) 看日志；把红色报错行发给我，我改代码。"
}

Write-Host "== 4/4 下载 IPA ==" -ForegroundColor Cyan
$arts = Api GET "https://api.github.com/repos/$owner/$RepoName/actions/runs/$runId/artifacts" $null
$art = $arts.artifacts | Where-Object { $_.name -like "*ipa*" } | Select-Object -First 1
if ($null -eq $art) { throw "编译成功但没有产物，检查 workflow 的 upload-artifact 步骤" }

$zipPath = Join-Path $root "ipa-artifact.zip"
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
& curl.exe -sSL -H "Authorization: Bearer $Token" -H "Accept: application/vnd.github+json" -o $zipPath $art.archive_download_url
if (-not (Test-Path $zipPath)) { throw "下载失败，手动去 $($run.html_url) 下载 Artifacts" }

$unzip = Join-Path $root "ipa-artifact"
if (Test-Path $unzip) { Remove-Item $unzip -Recurse -Force }
Expand-Archive -Path $zipPath -DestinationPath $unzip -Force
$ipa = Get-ChildItem $unzip -Filter *.ipa -Recurse | Select-Object -First 1
if ($null -eq $ipa) { throw "压缩包里没有 .ipa" }

$final = Join-Path $root "TVBox-unsigned.ipa"
Copy-Item $ipa.FullName $final -Force
Remove-Item $zipPath -Force
Remove-Item $unzip -Recurse -Force

$len = "{0:N2} MB" -f ((Get-Item $final).Length / 1MB)
$sha = (Get-FileHash $final -Algorithm SHA256).Hash
Write-Host ""
Write-Host "搞定：$final（$len）" -ForegroundColor Green
Write-Host "SHA256：$sha"
Write-Host ""
Write-Host "下一步：Sideloadly 拖入这个 ipa -> 填自己的 Apple ID -> Start -> 手机上信任证书。"
Write-Host "免费账号 7 天有效，到期用同一个 ipa 重签一次。"
