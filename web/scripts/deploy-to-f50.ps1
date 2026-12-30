<#
.SYNOPSIS
    Deploy or upgrade the F50 Pro 3D Web Console to OpenWrt /www/f50/ (Windows PowerShell 5.1+, pure ASCII, no BOM).
    Preserves original LuCI (/www/index.html) and router backups (/root/f50pro-optimize-backup).
.EXAMPLE
    .\web\scripts\deploy-to-f50.ps1
    .\web\scripts\deploy-to-f50.ps1 -RouterHost 192.168.77.1 -Optimize
    .\web\scripts\deploy-to-f50.ps1 -RouterHost 192.168.77.1 -FromRelease -Mirror https://ghfast.top/
#>
[CmdletBinding()]
param(
    [string]$RouterHost = "192.168.77.1",
    [string]$User = "root",
    [string]$Mirror = "",
    [string]$Proxy = "",
    [string]$Version = "",
    [switch]$FromRelease,
    [switch]$Optimize
)

$ErrorActionPreference = "Stop"

# Ensure TLS 1.2 for Windows PowerShell 5.1
try {
    $secProto = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if ([Enum]::GetNames([Net.SecurityProtocolType]) -contains "Tls13") {
        $secProto = $secProto -bor [Net.SecurityProtocolType]::Tls13
    }
    [Net.ServicePointManager]::SecurityProtocol = $secProto
} catch {
    # Ignore on runtimes that manage TLS automatically
}

$WwwDir = Join-Path (Split-Path -Parent $PSScriptRoot) "www"
$InstallPs1 = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "scripts\install.ps1"

$useRelease = $FromRelease.IsPresent -or (-not [string]::IsNullOrWhiteSpace($Mirror)) -or (-not [string]::IsNullOrWhiteSpace($Version))

if (Test-Path -LiteralPath $InstallPs1) {
    $invokeParams = @{
        RouterHost = $RouterHost
        User       = $User
    }
    if (-not $useRelease) {
        $invokeParams["LocalDir"] = $WwwDir
    } else {
        if (-not [string]::IsNullOrWhiteSpace($Mirror)) { $invokeParams["Mirror"] = $Mirror }
        if (-not [string]::IsNullOrWhiteSpace($Proxy)) { $invokeParams["Proxy"] = $Proxy }
        if (-not [string]::IsNullOrWhiteSpace($Version)) { $invokeParams["Version"] = $Version }
    }
    if ($Optimize) {
        $invokeParams["Optimize"] = $true
    }
    & $InstallPs1 @invokeParams
    exit $LASTEXITCODE
}

if (-not (Test-Path -LiteralPath (Join-Path $WwwDir "index.html"))) {
    throw "Missing file: $(Join-Path $WwwDir 'index.html')"
}

Write-Host "==> Target router: ${User}@${RouterHost}"
Write-Host "==> Deploying to /www/f50/ (original LuCI and backups remain untouched)"

& ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${User}@${RouterHost}" `
    'test -d /www && mkdir -p /www/f50/.staging && if [ -f /www/f50/index.html ]; then rm -rf /tmp/f50-www-prev && mkdir -p /tmp/f50-www-prev && cp -a /www/f50/index.html /www/f50/manifest.json /www/f50/icon.svg /www/f50/apple-touch-icon.png /tmp/f50-www-prev/ 2>/dev/null || true; fi'
if ($LASTEXITCODE -ne 0) { throw "SSH prepare failed with exit code $LASTEXITCODE" }

& scp -O -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 `
    (Join-Path $WwwDir "index.html") `
    (Join-Path $WwwDir "manifest.json") `
    (Join-Path $WwwDir "icon.svg") `
    (Join-Path $WwwDir "apple-touch-icon.png") `
    "${User}@${RouterHost}:/www/f50/.staging/"
if ($LASTEXITCODE -ne 0) { throw "SCP upload failed with exit code $LASTEXITCODE" }

& ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${User}@${RouterHost}" `
    'for f in index.html manifest.json icon.svg apple-touch-icon.png; do chmod 644 "/www/f50/.staging/$f" && mv -f "/www/f50/.staging/$f" "/www/f50/$f"; done && rmdir /www/f50/.staging 2>/dev/null || true && ls -lh /www/f50/'
if ($LASTEXITCODE -ne 0) { throw "SSH activation failed with exit code $LASTEXITCODE" }

Write-Host ""
Write-Host "Deployment complete!"
Write-Host "  - 3D Web Console : http://${RouterHost}/f50/"
Write-Host "  - Original LuCI  : http://${RouterHost}/ (untouched)"
