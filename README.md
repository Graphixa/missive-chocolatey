# Missive — Chocolatey community package

**What this package does**

* Downloads the Windows installer for this package version from Missive's CDN (`downloads.missiveapp.com`) when you run `choco install`, and checks the SHA256 embedded in the package.
* Installs under **`%ChocolateyToolsLocation%\Missive`** (on most PCs that is `C:\tools\Missive`) so the app is available for all users on the machine.
* Adds an all-users Start Menu shortcut and a Public Desktop shortcut. Skip the desktop shortcut with `choco install missive --params "/NoDesktopShortcut"`.

This repo is **only** Chocolatey metadata and PowerShell scripts. It does **not** include the Missive app; your PC fetches the installer from Missive at install time.

---

## Downloader package (no binaries redistributed)

- **Why there are no installers in this repo**: this is a Chocolatey Community **downloader** package. The `.nupkg` contains only PowerShell + metadata; the Missive installer is downloaded from the vendor at install time.
- **Upstream URL the updater follows**: `https://mail.missiveapp.com/download/win`. That redirect always points at the latest build, so it is not what `choco install` downloads. `scripts/Update-Package.ps1` follows it and pins the versioned CDN URL (for example `https://downloads.missiveapp.com/11.41.0/Missive%20Setup%2011.41.0.exe`) into `chocolateyInstall.ps1`, along with that file's SHA256 and the matching nuspec version.
- **How to verify the checksum manually**:
  - The pinned URL and SHA256 live in `missive/tools/VERIFICATION.txt`.
  - Download that exact file and compute:

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath ".\<downloaded-installer>.exe"
```

- **CI gates before publish**:
  - `scripts/Update-Package.ps1` resolves the final installer URL, computes SHA256, and writes the URL and checksum **as literals** into `missive/tools/chocolateyInstall.ps1` and `missive/tools/VERIFICATION.txt`.
  - `scripts/Test-Package.ps1` packs the `.nupkg` and verifies the **packed** `.nupkg` embeds the same URL and checksum and includes `tools/VERIFICATION.txt`.
  - **Test** (workflow): PR / manual `pack` + verify only — no Chocolatey push. The manual run can also do a full install/uninstall smoke test.
  - **Check and publish** (workflow): runs every day at 10:00 UTC. `Update-Package.ps1` follows the redirect and, when the installer version is higher than the nuspec on `HEAD`, pins the new CDN URL and SHA256. The workflow then smoke-tests, pushes the `.nupkg` to Chocolatey, and commits. If the version did not increase, it only runs a fast pack. A manual run does the same check and does not publish unless **“Push to Chocolatey”** is turned on. Publishing needs the `CHOCOLATEY_API_KEY` repository secret.

Successful runs **upload the built `missive/*.nupkg`** as a workflow artifact (`missive-nupkg`) so you can download the exact file CI produced.

---

## Publish a version

The daily **Check and publish** workflow does this when Missive ships a higher installer version. Version 11.12.4 was rejected on request after review, so that version must not be pushed again.

Push this repo to GitHub `main` first, including `assets/missive.png`. The nuspec `iconUrl` is loaded from jsDelivr off that file. Add `CHOCOLATEY_API_KEY` as a repository secret.

To publish by hand instead of waiting for the schedule:

1. Update and pack (commands below). Commit the nuspec and `missive/tools` changes.
2. Push the nupkg: `choco push missive\missive.<version>.nupkg --source https://push.chocolatey.org/ --api-key <key>`
3. Watch the moderation comments on the package page. Fix requirements and push the **same** version again. A new Missive release needs a new nuspec version.

---

**About Missive**

[Missive](https://missiveapp.com) is team email and chat for productive teams—the product name, branding, and application are theirs. This repository is an independent community effort to package Missive for [Chocolatey](https://chocolatey.org/); it is not run by Missive unless they choose to adopt it.

* Website: [missiveapp.com](https://missiveapp.com)
* Terms and Conditions: [missiveapp.com/terms](https://missiveapp.com/terms)

---

**Disclaimer**

* Missive’s software, trademarks, and related rights belong to Heliom Inc. This project does not claim ownership of Missive.
* This package is **community-maintained** and may lag behind or differ from Missive’s own distribution methods.

---

**Development**

From repo root:

- **Update package metadata from upstream**: `powershell -File .\scripts\Update-Package.ps1`
- **Pack + validate (fast)**: `powershell -File .\scripts\Test-Package.ps1`
- **Full smoke test (Windows, Chocolatey, admin)**: `powershell -File .\scripts\Test-Package.ps1 -SmokeTest`

CI lives under `.github/workflows/`.
