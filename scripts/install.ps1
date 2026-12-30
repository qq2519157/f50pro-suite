<#
.SYNOPSIS
    F50Pro-Suite installer and upgrader for Windows PowerShell 5.1+ / 7+ (pure ASCII, no BOM).
    Supports Magpie-style GitHub mirror acceleration (-Mirror / -Proxy), 3-way fault-tolerant
    latest Release detection, atomic staging deploy to /www/f50/, and preserves original LuCI
    (/www/index.html) and router backups (/root/f50pro-optimize-backup).
.EXAMPLE
    .\scripts\install.ps1
    .\scripts\install.ps1 -RouterHost 192.168.77.1 -Mirror https://ghfast.top/
    .\scripts\install.ps1 -RouterHost 192.168.77.1 -Mirror https://ghfast.top/ -Proxy http://127.0.0.1:7890 -Optimize
#>
[CmdletBinding()]
param(
    [string]$RouterHost = $(if ($env:F50PRO_HOST) { $env:F50PRO_HOST } else { "192.168.77.1" }),
    [string]$User = $(if ($env:F50PRO_USER) { $env:F50PRO_USER } else { "root" }),
    [string]$Mirror = $(if ($env:F50PRO_MIRROR) { $env:F50PRO_MIRROR } elseif ($env:GITHUB_MIRROR) { $env:GITHUB_MIRROR } else { "" }),
    [string]$Proxy = $(if ($env:F50PRO_PROXY) { $env:F50PRO_PROXY } else { "" }),
    [string]$Version = $(if ($env:F50PRO_VERSION) { $env:F50PRO_VERSION } else { "" }),
    [string]$LocalDir = "",
    [switch]$Optimize,
    [switch]$CheckOnly,
    [switch]$Uninstall,
    [switch]$Help
)

$ErrorActionPreference = "Stop"

# Ensure TLS 1.2 (and TLS 1.3 when available) for Windows PowerShell 5.1
try {
    $secProto = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if ([Enum]::GetNames([Net.SecurityProtocolType]) -contains "Tls13") {
        $secProto = $secProto -bor [Net.SecurityProtocolType]::Tls13
    }
    [Net.ServicePointManager]::SecurityProtocol = $secProto
} catch {
    # Ignore on runtimes that manage TLS automatically
}

$Repo = "qq2519157/f50pro-suite"
$DefaultBranch = "main"

function Show-Usage {
    Write-Host "F50Pro-Suite Installer & Upgrader (Windows PowerShell)"
    Write-Host ""
    Write-Host "Parameters:"
    Write-Host "  -RouterHost <ip>    Target OpenWrt router IP/hostname (default: 192.168.77.1)"
    Write-Host "  -User <name>        SSH username on router (default: root)"
    Write-Host "  -Mirror <prefix>    GitHub acceleration mirror prefix (e.g. https://ghfast.top/)"
    Write-Host "  -Proxy <url>        HTTP/HTTPS proxy URL (e.g. http://127.0.0.1:7890)"
    Write-Host "  -Version <tag>      Specific release tag or branch (default: latest Release -> main)"
    Write-Host "  -LocalDir <path>    Deploy from a local web/www directory instead of downloading"
    Write-Host "  -Optimize           Run 5G + OpenClash pitfall optimizer (auto-backup & rollback)"
    Write-Host "  -CheckOnly          Resolve latest Release and print URLs without SSH deploy"
    Write-Host "  -Uninstall          Safely remove /www/f50/ (original LuCI & configs stay intact)"
    Write-Host "  -Help               Show this help message"
}

if ($Help) {
    Show-Usage
    exit 0
}

function Normalize-Mirror {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) {
        return ""
    }
    $s = $Raw.Trim()
    if ($s -match '[\s''"`$;|&<>\\]') {
        throw "Invalid -Mirror value: cannot contain whitespace or shell metacharacters."
    }
    if ($s -notmatch '^https?://') {
        $s = "https://$s"
    }
    $tails = @(
        "https://github.com",
        "http://github.com",
        "https://raw.githubusercontent.com",
        "http://raw.githubusercontent.com"
    )
    $lower = $s.ToLowerInvariant()
    foreach ($tail in $tails) {
        $idx = $lower.IndexOf($tail)
        if ($idx -gt 0) {
            $s = $s.Substring(0, $idx)
            break
        }
    }
    if (-not $s.EndsWith("/")) {
        $s = "$s/"
    }
    $uri = $null
    if (-not [Uri]::TryCreate($s, [UriKind]::Absolute, [ref]$uri)) {
        throw "Invalid -Mirror URL format: $Raw (example: https://ghfast.top/)"
    }
    if ($uri.Scheme -ne "http" -and $uri.Scheme -ne "https") {
        throw "Invalid -Mirror scheme: only http:// and https:// are supported."
    }
    $hostLower = $uri.Host.ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($hostLower) -or ($hostLower -notmatch '\.' -and $hostLower -ne "localhost" -and $hostLower -notmatch ':')) {
        throw "Invalid -Mirror host: $hostLower"
    }
    if ($hostLower -eq "github.com" -or $hostLower -eq "raw.githubusercontent.com") {
        throw "Leave -Mirror empty for direct GitHub access instead of passing github.com."
    }
    return $s
}

function Validate-Proxy {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) {
        return ""
    }
    $s = $Raw.Trim()
    if ($s -match '[\s''"`$;|&<>\\]') {
        throw "Invalid -Proxy value: cannot contain whitespace or shell metacharacters."
    }
    if ($s -notmatch '^(https?|socks5h?|socks4)://') {
        throw "Invalid -Proxy URL: $s"
    }
    return $s
}

function Validate-Host {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw) -or $Raw -notmatch '^[A-Za-z0-9.:\[\]-]{1,128}$') {
        throw "Invalid -RouterHost value: $Raw"
    }
    return $Raw
}

function Validate-User {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw) -or $Raw -notmatch '^[A-Za-z0-9._-]{1,64}$') {
        throw "Invalid -User value: $Raw"
    }
    return $Raw
}

function Wrap-Url {
    param([string]$Url, [string]$MirrorPrefix)
    if (-not [string]::IsNullOrWhiteSpace($MirrorPrefix) -and $Url -match '^https://(github\.com|raw\.githubusercontent\.com)/') {
        return "$MirrorPrefix$Url"
    }
    return $Url
}

function Extract-ReleaseTag {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return "" }
    $m = [regex]::Match($Text, '/releases/tag/([A-Za-z0-9._-]+)')
    if ($m.Success) { return $m.Groups[1].Value }
    return ""
}

function Invoke-HttpDownload {
    param(
        [string]$Url,
        [string]$OutFile,
        [string]$ProxyUrl
    )
    $iwrParams = @{
        Uri             = $Url
        OutFile         = $OutFile
        TimeoutSec      = 30
        UseBasicParsing = $true
        Headers         = @{ "User-Agent" = "F50Pro-Suite-Installer/1.9.0" }
    }
    if (-not [string]::IsNullOrWhiteSpace($ProxyUrl)) {
        $iwrParams["Proxy"] = $ProxyUrl
    }
    Invoke-WebRequest @iwrParams | Out-Null
}

function Resolve-LatestVersion {
    param(
        [string]$MirrorPrefix,
        [string]$ProxyUrl
    )
    $apiUrl = "https://api.github.com/repos/$Repo/releases/latest"
    $latestUrl = Wrap-Url -Url "https://github.com/$Repo/releases/latest" -MirrorPrefix $MirrorPrefix
    $tag = ""

    # Path 1: Direct GitHub API (only when no mirror configured)
    if ([string]::IsNullOrWhiteSpace($MirrorPrefix)) {
        try {
            $irmParams = @{
                Uri        = $apiUrl
                TimeoutSec = 10
                Headers    = @{
                    "Accept"     = "application/vnd.github+json"
                    "User-Agent" = "F50Pro-Suite-Installer/1.9.0"
                }
            }
            if (-not [string]::IsNullOrWhiteSpace($ProxyUrl)) {
                $irmParams["Proxy"] = $ProxyUrl
            }
            $resp = Invoke-RestMethod @irmParams
            if ($resp -and $resp.tag_name) {
                $tag = [string]$resp.tag_name
            }
        } catch {
            # Continue to Path 2
        }
    }

    # Path 2: Mirror-compatible releases/latest redirect URL + 64KB HTML body extraction
    if ([string]::IsNullOrWhiteSpace($tag)) {
        try {
            $req = [Net.HttpWebRequest]::Create($latestUrl)
            $req.Method = "GET"
            $req.Timeout = 12000
            $req.ReadWriteTimeout = 12000
            $req.AllowAutoRedirect = $true
            $req.UserAgent = "F50Pro-Suite-Installer/1.9.0"
            if (-not [string]::IsNullOrWhiteSpace($ProxyUrl)) {
                $req.Proxy = New-Object System.Net.WebProxy($ProxyUrl)
            }
            $webResp = $req.GetResponse()
            try {
                $finalUrl = $webResp.ResponseUri.AbsoluteUri
                $tag = Extract-ReleaseTag -Text $finalUrl
                if ([string]::IsNullOrWhiteSpace($tag)) {
                    $stream = $webResp.GetResponseStream()
                    if ($stream) {
                        $reader = New-Object System.IO.StreamReader($stream, [Text.Encoding]::UTF8)
                        $buf = New-Object char[] 65536
                        $n = $reader.Read($buf, 0, $buf.Length)
                        $reader.Close()
                        if ($n -gt 0) {
                            $snippet = New-Object string($buf, 0, $n)
                            $tag = Extract-ReleaseTag -Text $snippet
                        }
                    }
                }
            } finally {
                $webResp.Close()
            }
        } catch {
            # Continue to Path 3
        }
    }

    # Path 3: Direct GitHub API metadata fallback when mirror failed to resolve tag
    if ([string]::IsNullOrWhiteSpace($tag) -and -not [string]::IsNullOrWhiteSpace($MirrorPrefix)) {
        try {
            $irmParams = @{
                Uri        = $apiUrl
                TimeoutSec = 8
                Headers    = @{
                    "Accept"     = "application/vnd.github+json"
                    "User-Agent" = "F50Pro-Suite-Installer/1.9.0"
                }
            }
            if (-not [string]::IsNullOrWhiteSpace($ProxyUrl)) {
                $irmParams["Proxy"] = $ProxyUrl
            }
            $resp = Invoke-RestMethod @irmParams
            if ($resp -and $resp.tag_name) {
                $tag = [string]$resp.tag_name
            }
        } catch {
            # No release or offline
        }
    }

    return $tag.Trim()
}

$RouterHost = Validate-Host -Raw $RouterHost
$User = Validate-User -Raw $User
$MirrorPrefix = Normalize-Mirror -Raw $Mirror
$ProxyUrl = Validate-Proxy -Raw $Proxy

if ($Uninstall) {
    Write-Host "==> Removing /www/f50/ on ${User}@${RouterHost} (preserving LuCI and router backups)..."
    & ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${User}@${RouterHost}" "rm -rf /www/f50"
    if ($LASTEXITCODE -ne 0) { throw "SSH uninstall failed with exit code $LASTEXITCODE" }
    Write-Host "Done. Original LuCI at http://${RouterHost}/ and /root/f50pro-optimize-backup remain intact."
    exit 0
}

if ($CheckOnly) {
    $resolved = if ([string]::IsNullOrWhiteSpace($Version)) {
        Resolve-LatestVersion -MirrorPrefix $MirrorPrefix -ProxyUrl $ProxyUrl
    } else {
        $Version.Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($resolved)) {
        Write-Host "Resolved release: $resolved"
        Write-Host ("Release URL: " + (Wrap-Url -Url "https://github.com/$Repo/releases/tag/$resolved" -MirrorPrefix $MirrorPrefix))
        Write-Host ("Web raw base: " + (Wrap-Url -Url "https://raw.githubusercontent.com/$Repo/$resolved/web/www/" -MirrorPrefix $MirrorPrefix))
    } else {
        Write-Host "No published GitHub Release found (or repo private/404); fallback ref: $DefaultBranch"
        Write-Host ("Web raw base: " + (Wrap-Url -Url "https://raw.githubusercontent.com/$Repo/$DefaultBranch/web/www/" -MirrorPrefix $MirrorPrefix))
    }
    exit 0
}

$TempDir = Join-Path ([IO.Path]::GetTempPath()) ("f50pro-install-" + [Guid]::NewGuid().ToString("N"))
$StageWww = Join-Path $TempDir "www"
$OptLocal = ""
$Assets = @("index.html", "manifest.json", "icon.svg", "apple-touch-icon.png")

try {
    New-Item -ItemType Directory -Path $StageWww -Force | Out-Null

    if (-not [string]::IsNullOrWhiteSpace($LocalDir)) {
        $idxLocal = Join-Path $LocalDir "index.html"
        if (-not (Test-Path -LiteralPath $idxLocal)) {
            throw "Missing local file: $idxLocal"
        }
        foreach ($f in $Assets) {
            $src = Join-Path $LocalDir $f
            if (-not (Test-Path -LiteralPath $src)) {
                throw "Missing local file: $src"
            }
            Copy-Item -LiteralPath $src -Destination (Join-Path $StageWww $f) -Force
        }
        $candOpt = Join-Path (Split-Path -Parent (Split-Path -Parent $LocalDir)) "scripts\f50pro-net-optimize.sh"
        if (Test-Path -LiteralPath $candOpt) {
            $OptLocal = $candOpt
        }
        Write-Host "==> Using local Web Console assets from: $LocalDir"
    } else {
        $ref = $Version.Trim()
        if ([string]::IsNullOrWhiteSpace($ref)) {
            Write-Host "==> Checking latest release of $Repo ..."
            $ref = Resolve-LatestVersion -MirrorPrefix $MirrorPrefix -ProxyUrl $ProxyUrl
            if ([string]::IsNullOrWhiteSpace($ref)) {
                Write-Host "    No published Release tag resolved; falling back to '$DefaultBranch' branch."
                $ref = $DefaultBranch
            } else {
                Write-Host "    Resolved latest release: $ref"
            }
        }

        $rawBase = "https://raw.githubusercontent.com/$Repo/$ref/web/www"
        Write-Host "==> Downloading Web Console assets ($ref)..."
        foreach ($f in $Assets) {
            $u = Wrap-Url -Url "$rawBase/$f" -MirrorPrefix $MirrorPrefix
            Invoke-HttpDownload -Url $u -OutFile (Join-Path $StageWww $f) -ProxyUrl $ProxyUrl
        }

        if ($Optimize) {
            $optUrl = Wrap-Url -Url "https://raw.githubusercontent.com/$Repo/$ref/scripts/f50pro-net-optimize.sh" -MirrorPrefix $MirrorPrefix
            $optTmp = Join-Path $TempDir "f50pro-net-optimize.sh"
            try {
                Invoke-HttpDownload -Url $optUrl -OutFile $optTmp -ProxyUrl $ProxyUrl
                $OptLocal = $optTmp
            } catch {
                Write-Host "Note: could not download f50pro-net-optimize.sh; skipping optional optimizer."
            }
        }
    }

    $htmlCheck = Get-Content -LiteralPath (Join-Path $StageWww "index.html") -Raw -Encoding UTF8
    if ($htmlCheck -notmatch '(?i)<!doctype html|<html') {
        throw "Downloaded index.html failed integrity check (not valid HTML)."
    }

    Write-Host "==> Target router: ${User}@${RouterHost}"
    Write-Host "==> Preserving original LuCI (/www/index.html) and backups (/root/f50pro-optimize-backup)."

    Write-Host "==> [1/3] Preparing atomic staging directory /www/f50/.staging ..."
    & ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${User}@${RouterHost}" `
        'test -d /www && mkdir -p /www/f50/.staging && if [ -f /www/f50/index.html ]; then rm -rf /tmp/f50-www-prev && mkdir -p /tmp/f50-www-prev && cp -a /www/f50/index.html /www/f50/manifest.json /www/f50/icon.svg /www/f50/apple-touch-icon.png /tmp/f50-www-prev/ 2>/dev/null || true; fi'
    if ($LASTEXITCODE -ne 0) { throw "SSH prepare failed with exit code $LASTEXITCODE" }

    Write-Host "==> [2/3] Uploading Web Console assets ..."
    $uploadPaths = $Assets | ForEach-Object { Join-Path $StageWww $_ }
    & scp -O -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 $uploadPaths "${User}@${RouterHost}:/www/f50/.staging/"
    if ($LASTEXITCODE -ne 0) {
        & scp -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 $uploadPaths "${User}@${RouterHost}:/www/f50/.staging/"
        if ($LASTEXITCODE -ne 0) { throw "SCP upload failed with exit code $LASTEXITCODE" }
    }

    Write-Host "==> [3/3] Activating upgraded /www/f50/ atomically ..."
    & ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${User}@${RouterHost}" `
        'for f in index.html manifest.json icon.svg apple-touch-icon.png; do chmod 644 "/www/f50/.staging/$f" && mv -f "/www/f50/.staging/$f" "/www/f50/$f"; done && rmdir /www/f50/.staging 2>/dev/null || true && ls -lh /www/f50/'
    if ($LASTEXITCODE -ne 0) { throw "SSH activation failed with exit code $LASTEXITCODE" }

    if ($Optimize) {
        if (-not [string]::IsNullOrWhiteSpace($OptLocal) -and (Test-Path -LiteralPath $OptLocal)) {
            Write-Host "==> [Extra] Running 5G + OpenClash pitfall optimizer (existing backup preserved)..."
            Get-Content -LiteralPath $OptLocal -Raw -Encoding UTF8 | & ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${User}@${RouterHost}" "sh -s"
        } else {
            Write-Host "Note: f50pro-net-optimize.sh not available; run it from Web Console -> Network -> 5G Audit."
        }
    }

    Write-Host ""
    Write-Host "Upgrade / deployment complete!"
    Write-Host "  - 3D Web Console : http://${RouterHost}/f50/"
    Write-Host "  - Original LuCI  : http://${RouterHost}/ (untouched)"
    Write-Host "  - Previous backup: /tmp/f50-www-prev (on router, until reboot)"
} finally {
    if (Test-Path -LiteralPath $TempDir) {
        Remove-Item -LiteralPath $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
