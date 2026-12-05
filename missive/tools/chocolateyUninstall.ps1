$ErrorActionPreference = 'Stop'

$installDir = Join-Path (Get-ToolsLocation) 'Missive'
Get-Process -Name 'Missive' -ErrorAction SilentlyContinue | Stop-Process -Force

$uninstaller = $null
foreach ($name in @('Uninstall Missive.exe', 'Uninstall.exe')) {
    $candidate = Join-Path $installDir $name
    if (Test-Path -LiteralPath $candidate) {
        $uninstaller = $candidate
        break
    }
}

if ($uninstaller) {
    Uninstall-ChocolateyPackage -PackageName $env:ChocolateyPackageName -FileType 'EXE' -SilentArgs '/S' -File $uninstaller -ValidExitCodes @(0)
}

Get-Process -Name 'Missive' -ErrorAction SilentlyContinue | Stop-Process -Force

if (Test-Path -LiteralPath $installDir) {
    $removed = $false
    for ($i = 0; $i -lt 10; $i++) {
        try {
            Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction Stop
            $removed = $true
            break
        } catch {
            Start-Sleep -Seconds 1
        }
    }
    if (-not $removed -and (Test-Path -LiteralPath $installDir)) {
        throw "Could not remove $installDir. A process still has it open."
    }
}

$startMenu = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Missive.lnk'
$desktop = Join-Path $env:Public 'Desktop\Missive.lnk'
foreach ($lnk in @($startMenu, $desktop)) {
    if (Test-Path -LiteralPath $lnk) {
        Remove-Item -LiteralPath $lnk -Force
    }
}
