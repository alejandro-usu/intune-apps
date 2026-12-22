# Microsoft POS for .NET 1.14.1 (Intune Win32 app)

Installs Microsoft Point of Service for .NET 1.14.1 (POS for .NET) for all users. It's a class
library that .NET Framework apps use to talk to point-of-service hardware (barcode scanners,
card readers, receipt printers and the like), following the UnifiedPOS 1.14.1 standard.
On its own it does nothing a user sees: install it where an app lists it as a prerequisite.
Innosoft Fusion's client is one, and its setup page links to Microsoft's download of this version.

Intune runs the MSI directly, so there are no scripts.

| Component | Source | SHA-256 |
|---|---|---|
| `PosForDotNet-1.14.1.msi` (Microsoft POS for .NET 1.14.1, product version 1.14.1708.8001, x86, per machine) | https://download.microsoft.com/download/9/4/4/9444e977-da6d-469f-8da9-782f0c13cf30/PosForDotNet-1.14.1.msi, from Microsoft's [download page](https://www.microsoft.com/en-us/download/details.aspx?id=55758) (published 2024-07-15) | `6cecf22600a4430a1d80573ac74049e8befd3b32b6dddb10b1931a2a1b654e36` |

Microsoft doesn't publish a checksum for it, and winget has no manifest for it (searched
December 2026). The hash is of the copy downloaded from that URL on 2026-12-22, whose Authenticode
signature is valid: Microsoft Corporation, issued by Microsoft Code Signing PCA 2011, with a
Microsoft timestamp. Check the signature of any copy you download (**Properties → Digital
Signatures**, or `Get-AuthenticodeSignature`) before trusting its hash.

Not in the Microsoft Store (checked December 2026 with `tools/store_check.py`).

No public release: the download page states no redistribution terms, so this app is built by CI
but not published as a GitHub Release.

Logo ([`logo.png`](logo.png)): `POSfor.NET.ico` from the MSI's Icon table (its only icon; the
installed programs have none), 64×64 frame (the largest it has) scaled to 256×256, retrieved
2026-12-22. The white card behind the scanner is part of Microsoft's icon.

## Build the package

```sh
python3 tools/build.py PosForDotNet/1.14
# -> out/PosForDotNet/1.14/PosForDotNet-1.14.1.intunewin
```

GitHub Actions also builds it whenever a push changes this folder, and installs, detects and
uninstalls it on a Windows runner (see
[Windows install tests](../../../README.md#windows-install-tests)).

## Intune app settings

| Setting | Value |
|---|---|
| App type | Windows app (Win32) |
| Package file | `PosForDotNet-1.14.1.intunewin` |
| Name | Microsoft POS for .NET 1.14.1 |
| Publisher | Microsoft Corporation |
| Install command | `msiexec /i "PosForDotNet-1.14.1.msi" /qn /norestart /l*v "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\PosForDotNet-1.14.1-Install.log"` |
| Uninstall command | `msiexec /x {9352A741-7648-46DA-806F-44ED64890BA4} /qn /norestart /l*v "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\PosForDotNet-1.14.1-Uninstall.log"` |
| Install behavior | System |
| Device restart behavior | Determine behavior based on return codes |
| Return codes | defaults |
| OS architecture | x64 |
| Minimum OS | Windows 10 21H2 or later |
| Disk space required | 10 MB |
| Requirement rule (.NET Framework 4.8) | Registry. Key path `HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full`, Value name `Release`, Requirement: Integer comparison, Greater than or equal to `528040`, Associated with a 32-bit app on 64-bit clients: No |
| Detection rules | MSI rule, below |

When you upload the package, Intune fills in its own `msiexec` install and uninstall commands
from the MSI. Replace both with the ones above: Intune's have no `/norestart` or log.

The MSI is 32-bit (its files go to `C:\Program Files (x86)\Microsoft Point Of Service`). It
installs and works on 64-bit Windows, and the .NET apps that use it load it from the Global
Assembly Cache either way.

### Detection rule

| Field | Value |
|---|---|
| Rule type | MSI |
| MSI product code | `{9352A741-7648-46DA-806F-44ED64890BA4}` |
| MSI product version check | Yes |
| Operator | Equals |
| Value | `1.14.1708.8001` |

POS for .NET doesn't update itself, so the exact version is right. An MSI rule asks Windows
Installer for the product, so it works the same for this 32-bit MSI as for a 64-bit one.

## .NET Framework 4.8

The MSI needs .NET Framework 4.0 or later (launch condition `NETFRAMEWORK40CLIENT`, "This setup
requires the .NET Framework 4.0 to be installed"). Every Windows 10 and 11 version Intune supports
has 4.8 or 4.8.1 built in, so don't package or deploy .NET for it. The requirement rule above uses
the same 4.8 check as [Box Tools](../../BoxTools/4/README.md#net-framework-48): a device without it
shows the app as **Not applicable** instead of a failed install.

## What the install does

Tested on a throwaway Windows 11 Enterprise 25H2 (26200) VM, 2026-12-22, with the commands above
run as SYSTEM from 32-bit `cmd.exe`, the way the Intune agent runs them:

1. Installs the POS for .NET runtime, its tools (`posdm.exe`, the device manager command line)
   and sample and simulator service objects to `C:\Program Files (x86)\Microsoft Point Of Service`
   and `C:\Program Files (x86)\Common Files\Microsoft Shared\Point Of Service`.
2. Adds `Microsoft.PointOfService.dll`, `Microsoft.PointOfService.ControlBase.dll` and
   `Microsoft.PointOfService.WMI.dll` to the .NET 4 Global Assembly Cache.
3. Registers a service, **POSPerformanceCounters**, set to Disabled and not started.
4. Registers itself in Add/Remove Programs as "Microsoft POS for .NET 1.14.1", in the 32-bit
   registry (`HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\{9352A741-7648-46DA-806F-44ED64890BA4}`).

It returned 0 and asked for no restart, although the app vendor (Innosoft) suggests restarting
after installing its prerequisites. Exit code 3010 would make Intune ask for one under
**Determine behavior based on return codes**.

**Another version already installed:** the MSI refuses to install over an older or newer POS for
.NET (launch conditions on `WIX_UPGRADE_DETECTED` and `WIX_DOWNGRADE_DETECTED`, "A previous version
of POS for .NET was detected. Please uninstall the previous version..."). The install then fails
with 1603. Uninstall the other version first, or have Intune do it with supersedence
(**Uninstall previous version** = Yes) when that version is also an Intune app.

## Uninstall

The uninstall command removes the product by its product code. On the test VM it returned 0 and
left no files, service or Add/Remove Programs entry behind, and a reinstall afterwards worked.

Uninstalling breaks any app that needs POS for .NET (Fusion, for example) until it's installed
again. If another Intune app gets a dependency on this one, Company Portal won't offer to
uninstall it.

## Updating

Microsoft publishes POS for .NET rarely (1.14.1 was published in 2024). For a new version:

1. Download it, check its signature, and run `python3 tools/inspect_installer.py <file>.msi` for
   the SHA-256, product code and version.
2. Because the MSI refuses to install over another version, a new version is a new series
   folder (for example `apps/PosForDotNet/1.15`) and a new Intune app that **supersedes** this
   one with **Uninstall previous version** = Yes. Check first whether the apps that use it
   support the new version.

## Troubleshooting

| Symptom | Check |
|---|---|
| Not applicable | The device lacks .NET Framework 4.8: `reg query "HKLM\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full" /v Release` should print 528040 or higher. |
| Install fails with 1603 | Open `PosForDotNet-1.14.1-Install.log` and search for `Return value 3`. Usually another POS for .NET version is installed (see [What the install does](#what-the-install-does)). |
| Install shows as failed but it's there | Detection. In PowerShell: `(New-Object -ComObject WindowsInstaller.Installer).ProductState('{9352A741-7648-46DA-806F-44ED64890BA4}')` prints 5 when installed. |

## Pilot test

Tested on a throwaway VM, 2026-12-22 (above). Still to do on a pilot device through Intune:
- [ ] Install from Intune succeeds, and detection reports installed
- [ ] `Find-UninstallEntry.ps1 -Name 'POS for .NET'` shows 1.14.1708.8001 in the 32-bit registry and the uninstall command above
- [ ] The app that needs it (for example Fusion) starts and finds its POS devices
- [ ] Uninstall from Intune succeeds, and detection reports not installed
