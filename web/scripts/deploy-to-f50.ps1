<#
.SYNOPSIS
    一键将 F50 Pro 3D 网页控制台部署到 OpenWrt 独立目录 /www/f50/（Windows PowerShell）
    不覆盖原版 LuCI 后台，使用 Windows 10/11 自带 OpenSSH 客户端。
.EXAMPLE
    .\scripts\deploy-to-f50.ps1
    .\scripts\deploy-to-f50.ps1 -RouterHost 192.168.77.1
#>
param(
    [string]$RouterHost = "192.168.77.1",
    [string]$User = "root"
)

$ErrorActionPreference = "Stop"
$WwwDir = Join-Path (Split-Path -Parent $PSScriptRoot) "www"

if (-not (Test-Path (Join-Path $WwwDir "index.html"))) {
    throw "未找到 $WwwDir\index.html"
}

Write-Host "==> 目标路由器：${User}@${RouterHost}"
Write-Host "==> 部署目录：/www/f50/（保留原版 LuCI 后台 http://${RouterHost}/）"

Write-Host "==> [1/3] 正在创建 /www/f50/ 目录..."
ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${User}@${RouterHost}" "test -d /www && mkdir -p /www/f50"

Write-Host "==> [2/3] 正在上传静态网页文件..."
scp -O -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 `
    (Join-Path $WwwDir "index.html") `
    (Join-Path $WwwDir "manifest.json") `
    (Join-Path $WwwDir "icon.svg") `
    (Join-Path $WwwDir "apple-touch-icon.png") `
    "${User}@${RouterHost}:/www/f50/"

Write-Host "==> [3/3] 正在设置文件权限..."
ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${User}@${RouterHost}" "chmod 644 /www/f50/index.html /www/f50/manifest.json /www/f50/icon.svg /www/f50/apple-touch-icon.png && ls -lh /www/f50/"

Write-Host ""
Write-Host "✅ 部署完成！"
Write-Host "   • 新版 3D 网页控制台：http://${RouterHost}/f50/"
Write-Host "   • 原版 LuCI 管理后台：http://${RouterHost}/"
Write-Host "   • iPhone 桌面图标：用 Safari 打开 http://${RouterHost}/f50/ -> 分享 -> 添加到主屏幕"
