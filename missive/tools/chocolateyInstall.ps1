$ErrorActionPreference = 'Stop'

function Set-MissiveShortcutAppId {
    param([Parameter(Mandatory)][string]$ShortcutPath)
    # Install-ChocolateyShortcut has no AppUserModelID parameter. Missive's window id is com.missiveapp.win.
    if (-not ('MissiveLnkAppId' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class MissiveLnkAppId {
    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
    interface IPropertyStore {
        void GetCount(out uint cProps);
        void GetAt(uint iProp, out PropertyKey pkey);
        void GetValue(ref PropertyKey key, out PropVariant pv);
        void SetValue(ref PropertyKey key, ref PropVariant pv);
        void Commit();
    }
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    struct PropertyKey { public Guid fmtid; public uint pid; }
    [StructLayout(LayoutKind.Explicit)]
    struct PropVariant {
        [FieldOffset(0)] public ushort vt;
        [FieldOffset(8)] public IntPtr pointer;
    }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    static extern void SHGetPropertyStoreFromParsingName(string path, IntPtr bindCtx, uint flags, [MarshalAs(UnmanagedType.LPStruct)] Guid iid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
    [DllImport("ole32.dll")]
    static extern int PropVariantClear(ref PropVariant pvar);
    public static void SetAppId(string shortcutPath, string appId) {
        IPropertyStore store;
        SHGetPropertyStoreFromParsingName(shortcutPath, IntPtr.Zero, 2, new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), out store);
        var key = new PropertyKey { fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), pid = 5 };
        var pv = new PropVariant { vt = 31, pointer = Marshal.StringToCoTaskMemUni(appId) };
        try { store.SetValue(ref key, ref pv); store.Commit(); }
        finally { PropVariantClear(ref pv); Marshal.ReleaseComObject(store); }
    }
}
'@
    }
    [MissiveLnkAppId]::SetAppId($ShortcutPath, 'com.missiveapp.win')
}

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
Set-MissiveShortcutAppId -ShortcutPath $startMenu
if ($params.NoDesktopShortcut) {
    if (Test-Path -LiteralPath $desktop) { Remove-Item -LiteralPath $desktop -Force }
} else {
    Install-ChocolateyShortcut -ShortcutFilePath $desktop -TargetPath $exePath -WorkingDirectory $installDir
    Set-MissiveShortcutAppId -ShortcutPath $desktop
}
