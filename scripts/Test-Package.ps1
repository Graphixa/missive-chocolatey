<#
.SYNOPSIS
  Pack and validate the Chocolatey package (optionally install/uninstall smoke test).

.NOTES
  pwsh ./scripts/Test-Package.ps1
  pwsh ./scripts/Test-Package.ps1 -SmokeTest
#>
param(
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
    [switch]$SmokeTest
)

$ErrorActionPreference = 'Stop'

function Write-TestLog {
    param([string]$Message)
    Write-Host "[test-package] $Message"
}

if ($PSVersionTable.PSVersion.Major -lt 5) {
    throw 'PowerShell 5.1 or later is required.'
}

$missiveDir = Join-Path $RepoRoot 'missive'
if (-not (Test-Path -LiteralPath $missiveDir)) { throw "Missing $missiveDir" }

if (-not (Get-Command choco -ErrorAction SilentlyContinue)) {
    throw 'Chocolatey CLI (choco) not found in PATH. Install Chocolatey first.'
}

function Get-ExpectedInstallRoot {
    if (Get-Command Get-ToolsLocation -ErrorAction SilentlyContinue) {
        try { return (Join-Path (& Get-ToolsLocation) 'Missive') } catch { }
    }
    $toolsLoc = $env:ChocolateyToolsLocation
    if ([string]::IsNullOrWhiteSpace($toolsLoc)) {
        return Join-Path (Join-Path $env:SystemDrive 'tools') 'Missive'
    }
    if (-not ([System.IO.Path]::IsPathRooted($toolsLoc))) {
        $toolsLoc = Join-Path $env:SystemDrive ($toolsLoc.TrimStart('\', '/'))
    }
    return Join-Path $toolsLoc 'Missive'
}

function Get-ZipEntryText {
    param(
        [Parameter(Mandatory)][System.IO.Compression.ZipArchive]$Zip,
        [Parameter(Mandatory)][string]$RelativePath
    )
    $want = $RelativePath.Replace('\', '/').ToLowerInvariant()
    $entry = $Zip.Entries | Where-Object {
        ($_.FullName -replace '\\', '/').ToLowerInvariant() -eq $want
    } | Select-Object -First 1
    if (-not $entry) { throw "nupkg missing entry: $RelativePath" }
    $sr = [System.IO.StreamReader]::new($entry.Open(), [System.Text.Encoding]::UTF8)
    try { $sr.ReadToEnd() } finally { $sr.Dispose() }
}

Push-Location $missiveDir
try {
    $installScriptPath = Join-Path $missiveDir 'tools\chocolateyInstall.ps1'
    $verificationPath = Join-Path $missiveDir 'tools\VERIFICATION.txt'
    $nuspecPath = Join-Path $missiveDir 'missive.nuspec'

    $installRaw = Get-Content -LiteralPath $installScriptPath -Raw -Encoding UTF8
    $urlMatch = [regex]::Match($installRaw, "(?m)^\s*url\s*=\s*'(https://downloads\.missiveapp\.com/[^']+)'\s*$")
    $sumMatch = [regex]::Match($installRaw, "(?m)^\s*checksum\s*=\s*'([a-f0-9]{64})'\s*$", 'IgnoreCase')
    if (-not $urlMatch.Success) { throw 'Install script must pin a versioned downloads.missiveapp.com URL.' }
    if (-not $sumMatch.Success) { throw 'Install script must contain a SHA256 checksum literal.' }
    $expectedUrl = $urlMatch.Groups[1].Value
    $expectedSum = $sumMatch.Groups[1].Value.ToLowerInvariant()

    [xml]$nuspec = Get-Content -LiteralPath $nuspecPath -Raw -Encoding UTF8
    $ns = New-Object System.Xml.XmlNamespaceManager($nuspec.NameTable)
    $ns.AddNamespace('n', 'http://schemas.microsoft.com/packaging/2015/06/nuspec.xsd')
    $version = $nuspec.SelectSingleNode('/n:package/n:metadata/n:version', $ns).InnerText
    $softwareVersion = $version
    if ($version -match '^(\d+\.\d+\.\d+)\.\d{8}$') { $softwareVersion = $Matches[1] }
    if ($expectedUrl -notmatch [regex]::Escape($softwareVersion)) {
        throw "nuspec version $version is not in the installer URL $expectedUrl"
    }

    $verification = Get-Content -LiteralPath $verificationPath -Raw -Encoding UTF8
    if ($verification -notmatch [regex]::Escape($expectedUrl)) { throw 'VERIFICATION.txt is missing the install URL.' }
    if ($verification -notmatch [regex]::Escape($expectedSum)) { throw 'VERIFICATION.txt is missing the install checksum.' }

    Write-Host 'Running choco pack...'
    & choco pack .\missive.nuspec
    if ($LASTEXITCODE -ne 0) { throw "choco pack failed with exit code $LASTEXITCODE" }

    $nupkg = Get-ChildItem -Path $missiveDir -Filter '*.nupkg' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $nupkg) { throw 'No .nupkg produced.' }
    Write-Host "Built: $($nupkg.Name)"

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $nupkg.FullName).Path)
    try {
        $required = @(
            'tools/chocolateyInstall.ps1'
            'tools/chocolateyUninstall.ps1'
            'tools/VERIFICATION.txt'
            'tools/.skipAutoUninstall'
        )
        $entries = $zip.Entries | ForEach-Object { ($_.FullName -replace '\\', '/').ToLowerInvariant() }
        foreach ($rel in $required) {
            if ($entries -notcontains $rel.ToLowerInvariant()) { throw "nupkg missing required entry: $rel" }
        }
        $packed = Get-ZipEntryText -Zip $zip -RelativePath 'tools/chocolateyInstall.ps1'
        if ($packed -notmatch [regex]::Escape($expectedUrl)) { throw 'Packed install script URL does not match the repo.' }
        if ($packed -notmatch [regex]::Escape($expectedSum)) { throw 'Packed install script checksum does not match the repo.' }
    }
    finally { $zip.Dispose() }

    Write-TestLog 'OK: packed nupkg pins the versioned URL, checksum, and VERIFICATION.txt'

    if ($SmokeTest) {
        Write-Host 'Installing package from local folder (may require admin)...'
        & choco install missive --source . -y --force
        if ($LASTEXITCODE -ne 0) { throw "choco install failed with exit code $LASTEXITCODE" }

        $installRoot = Get-ExpectedInstallRoot
        $exe = Join-Path $installRoot 'Missive.exe'
        if (-not (Test-Path -LiteralPath $exe)) { throw "Missing $exe after install." }
        Write-TestLog "OK: $exe"

        $sm = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Missive.lnk'
        $pd = Join-Path $env:Public 'Desktop\Missive.lnk'
        $shell = New-Object -ComObject Shell.Application
        foreach ($p in @($sm, $pd)) {
            if (-not (Test-Path -LiteralPath $p)) { throw "Missing shortcut: $p" }
            $item = $shell.NameSpace((Split-Path $p)).ParseName((Split-Path $p -Leaf))
            $aumid = $item.ExtendedProperty('System.AppUserModel.ID')
            if ($aumid -ne 'com.missiveapp.win') { throw "AppUserModelID on $p is '$aumid'" }
            Write-TestLog "OK: $p ($aumid)"
        }

        & choco uninstall missive -y --force
        if ($LASTEXITCODE -ne 0) { throw "choco uninstall failed with exit code $LASTEXITCODE" }
        foreach ($p in @($exe, $sm, $pd)) {
            if (Test-Path -LiteralPath $p) { throw "Still present after uninstall: $p" }
        }
        Write-TestLog 'OK: uninstall removed Missive.exe and shortcuts.'
    }
}
finally {
    Pop-Location
}
