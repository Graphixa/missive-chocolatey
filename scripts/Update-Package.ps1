<#
.SYNOPSIS
  Resolves the Missive installer, computes SHA256, and updates the Chocolatey package.

.NOTES
  Run from repository root: pwsh ./scripts/Update-Package.ps1
#>
param(
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$DownloadUrl = 'https://mail.missiveapp.com/download/win'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Get-NuspecVersionString {
    param([Parameter(Mandatory)][string]$RawVersion)
    $clean = ($RawVersion -replace '[^\d\.]', '').Trim('.')
    if ([string]::IsNullOrWhiteSpace($clean)) { throw "No numeric version in '$RawVersion'." }
    $parts = @($clean.Split('.') | Where-Object { $_ -ne '' })
    for ($i = 0; $i -lt $parts.Length; $i++) {
        if ($parts[$i] -notmatch '^\d+$') { $parts[$i] = '0' }
    }
    if ($parts.Length -gt 4) { $parts = $parts[0..3] }
    return ($parts -join '.')
}

function Set-XmlFirstMatchValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$XPath,
        [Parameter(Mandatory)][string]$Value
    )
    [xml]$xml = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $ns = New-Object System.Xml.XmlNamespaceManager($xml.NameTable)
    $ns.AddNamespace('n', 'http://schemas.microsoft.com/packaging/2015/06/nuspec.xsd')
    $node = $xml.SelectSingleNode($XPath, $ns)
    if (-not $node) { throw "XPath not found in ${Path}: $XPath" }
    if ($node.InnerText -eq $Value) { return }
    $node.InnerText = $Value
    $xml.Save($Path)
}

function Write-Utf8IfChanged {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Content
    )
    $text = $Content.TrimEnd("`r", "`n") + "`n"
    $existing = if (Test-Path -LiteralPath $Path) { [System.IO.File]::ReadAllText($Path) } else { '' }
    if ($existing -ceq $text) { return }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($Path, $text, $utf8)
}

function Set-InstallScriptLiteral {
    param(
        [Parameter(Mandatory)][string]$InstallScriptPath,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Value
    )
    $raw = [System.IO.File]::ReadAllText($InstallScriptPath)
    $rx = [regex]"(?m)(^\s*$Name\s*=\s*')([^']*)(')"
    $m = $rx.Match($raw)
    if (-not $m.Success) { throw "Could not find $Name literal in $InstallScriptPath." }
    if ($m.Groups[2].Value -ceq $Value) { return }
    Write-Utf8IfChanged -Path $InstallScriptPath -Content ($rx.Replace($raw, "`${1}$Value`${3}", 1))
}

function Write-VerificationTxt {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$DownloadUrl,
        [Parameter(Mandatory)][string]$ResolvedUrl,
        [Parameter(Mandatory)][string]$Sha256LowerHex
    )
    $content = @"
VERIFICATION
Verification is intended to assist the Chocolatey moderators and community
in verifying that this package's contents are trustworthy.

The installer is not embedded. chocolateyInstall.ps1 downloads it at install
time from Missive's official CDN. The checksum below is for that exact file.

1. Download:
   url: $ResolvedUrl

   The redirect $DownloadUrl pointed at that
   file when this package version was built. Use the url above to verify
   this version; the redirect moves on when Missive ships a new build.

2. SHA256, in PowerShell:
   Get-FileHash -Algorithm SHA256 -LiteralPath <downloaded-file>

   checksum: $Sha256LowerHex
"@
    Write-Utf8IfChanged -Path $Path -Content $content
}

$nuspecPath = Join-Path $RepoRoot 'missive\missive.nuspec'
$toolsDir = Join-Path $RepoRoot 'missive\tools'
$installScriptPath = Join-Path $toolsDir 'chocolateyInstall.ps1'
$verificationPath = Join-Path $toolsDir 'VERIFICATION.txt'

foreach ($p in @($nuspecPath, $installScriptPath, $verificationPath)) {
    if (-not (Test-Path -LiteralPath $p)) { throw "Missing required path: $p" }
}

$tempDir = Join-Path $env:TEMP ("missive-update-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
$installer = Join-Path $tempDir 'MissiveSetup.exe'

try {
    Write-Host "Downloading installer (follow redirects): $DownloadUrl"

    $request = [System.Net.HttpWebRequest]::Create($DownloadUrl)
    $request.AllowAutoRedirect = $true
    $request.Method = 'GET'
    $request.UserAgent = 'missive-chocolatey-update/1.0'
    $response = $request.GetResponse()
    try {
        $resolvedUrl = $response.ResponseUri.AbsoluteUri
        $stream = $response.GetResponseStream()
        $fileStream = [System.IO.File]::Create($installer)
        try { $stream.CopyTo($fileStream) } finally { $fileStream.Dispose() }
    }
    finally { $response.Dispose() }

    if ($resolvedUrl -notmatch '^https://downloads\.missiveapp\.com/\d+(?:\.\d+){1,3}/') {
        throw "Resolved URL is not a versioned Missive CDN installer: $resolvedUrl"
    }

    $sha256 = ((Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash).ToLowerInvariant()
    if ($sha256 -notmatch '^[a-f0-9]{64}$') { throw "Unexpected SHA256 output: $sha256" }

    $urlVersion = if ($resolvedUrl -match 'downloads\.missiveapp\.com/(\d+(?:\.\d+){1,3})/') { $Matches[1] } else { '' }
    $nuspecVersion = Get-NuspecVersionString -RawVersion $urlVersion

    Write-Host "Resolved URL: $resolvedUrl"
    Write-Host "SHA256:       $sha256"
    Write-Host "NuspecVer:    $nuspecVersion"

    Set-XmlFirstMatchValue -Path $nuspecPath -XPath '/n:package/n:metadata/n:version' -Value $nuspecVersion
    Set-InstallScriptLiteral -InstallScriptPath $installScriptPath -Name 'url' -Value $resolvedUrl
    Set-InstallScriptLiteral -InstallScriptPath $installScriptPath -Name 'checksum' -Value $sha256
    Write-VerificationTxt -Path $verificationPath -DownloadUrl $DownloadUrl -ResolvedUrl $resolvedUrl -Sha256LowerHex $sha256

    Write-Host 'Update complete.'
}
finally {
    if (Test-Path -LiteralPath $tempDir) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
