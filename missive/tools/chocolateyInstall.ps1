$ErrorActionPreference = 'Stop'

Get-Process -Name 'Missive' -ErrorAction SilentlyContinue | Stop-Process -Force

$installDir = Join-Path (Get-ToolsLocation) 'Missive'
$exePath = Join-Path $installDir 'Missive.exe'

$packageArgs = @{
    packageName    = $env:ChocolateyPackageName
    fileType       = 'EXE'
    url            = 'https://downloads.missiveapp.com/11.41.0/Missive%20Setup%2011.41.0.exe'
    checksum       = '72a630a0673af469d3ac83131e388dac31b1ed7bdce06dd35b270f9ea922c5cf'
    checksumType   = 'sha256'
    silentArgs     = "/S /D=$installDir"
    validExitCodes = @(0)
}

Install-ChocolateyPackage @packageArgs

if (-not (Test-Path -LiteralPath $exePath)) {
    throw "Expected executable not found at $exePath after install."
}

$params = Get-PackageParameters
$startMenu = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Missive.lnk'
$desktop = Join-Path $env:Public 'Desktop\Missive.lnk'
Install-ChocolateyShortcut -ShortcutFilePath $startMenu -TargetPath $exePath -WorkingDirectory $installDir
if ($params.NoDesktopShortcut) {
    if (Test-Path -LiteralPath $desktop) { Remove-Item -LiteralPath $desktop -Force }
} else {
    Install-ChocolateyShortcut -ShortcutFilePath $desktop -TargetPath $exePath -WorkingDirectory $installDir
}
