# ARC Check-in Account 1.0.0 (Intune Win32 app)

Sets up a check-in PC at the Aggie Recreation Center (ARC) to sign in automatically as a local
account, **ArcCheckin**, and open Innosoft Fusion. Fusion is ARC's member and equipment
check-in software.

Fusion's Windows client is a ClickOnce app. ClickOnce installs per user, into
`%LocalAppData%\Apps\2.0` (about 830 MB for Fusion 4.7). There's no all-users install. So the
check-in PCs use one persistent account that keeps its copy of Fusion. A Shared PC guest account
is deleted at sign-out, so it would download Fusion again every session.

This app has no installer. Its scripts configure Windows, and Fusion installs itself the first
time ArcCheckin signs in.

| Component | Source | SHA-256 |
|---|---|---|
| `source/Install.ps1`, `source/Uninstall.ps1`, [`Detect.ps1`](Detect.ps1) | This folder | (no downloads) |
| `source/InnoSoft-Canada-Inc-2027.cer`: InnoSoft's code signing certificate (public key only) | Taken from the signature in Fusion's ClickOnce deployment manifest, https://utahclick.innosoftfusion.com/FusionClient.Application, 2026-12-22 | Thumbprint (SHA-1) `CA37E578BA36E0DFEDC0018FA76986431803E141` |

The certificate:
- **Subject:** `CN=InnoSoft Canada Inc., O=InnoSoft Canada Inc., S=Ontario, C=CA`
- **Issuer:** Sectigo Public Code Signing CA R36, which chains to Sectigo Public Code Signing Root R46.
- **Valid:** 2026-08-05 to **2027-11-04**. See [When InnoSoft renews its certificate](#when-innosoft-renews-its-certificate).

No public release (`"release"` is off): the app exists only for ARC's check-in PCs.

Microsoft Store: not applicable (it configures Windows; Fusion isn't in the Store).

Logo ([`logo.png`](logo.png)): a person with a check mark, drawn with Pillow for this app,
2026-12-22. It doesn't use Fusion's logo, which belongs to InnoSoft.

## Build the package

```sh
python3 tools/build.py ArcCheckinAccount/1
# -> out/ArcCheckinAccount/1/Install.intunewin
```

GitHub Actions builds it, then installs, detects and uninstalls it as SYSTEM on a Windows
runner. That checks the account, auto sign-in settings and certificate. It can't check sign-in
or Fusion; see [Tested](#tested).

## Intune app settings

| Setting | Value |
|---|---|
| App type | Windows app (Win32) |
| Package file | `Install.intunewin` |
| Name | ARC Check-in Account 1.0.0 |
| Publisher | Utah State University |
| Install command | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1` |
| Uninstall command | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall.ps1` |
| Install behavior | System |
| Device restart behavior | Determine behavior based on return codes |
| Return codes | defaults |
| OS architecture | x64 |
| Minimum OS | Windows 11 24H2 (tested on 25H2) |
| Disk space required | 1024 MB (Fusion's download at first sign-in) |
| Requirement rule (.NET Framework 4.8) | Registry. Key path `HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full`, Value name `Release`, Requirement: Integer comparison, Greater than or equal to `528040`, Associated with a 32-bit app on 64-bit clients: No |
| Detection rules | Custom script: [`Detect.ps1`](Detect.ps1), "Run script as 32-bit process" = **No** |
| Dependencies | None. Assign [Microsoft POS for .NET 1.14.1](../../PosForDotNet/1.14/) to the same devices: Fusion needs it. |
| Supersedence | None |

Both commands use plain `powershell.exe`, because Intune doesn't expand environment variables
in the uninstall command. Intune starts it as 32-bit PowerShell, and the scripts relaunch
themselves as 64-bit. See [Intune conventions](../../../README.md#intune-conventions).

Assign it only to the ARC check-in PCs' device group, as **Required**. It's a device setup, not
something to offer in Company Portal.

Logs: `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\ArcCheckinAccount-*.log`

### Detection

`Detect.ps1` runs as SYSTEM. It reports installed only when all of these hold:
- `HKLM\SOFTWARE\USU\ARC Check-in Account` has `Version` = `1.0.0`.
- The local account `ArcCheckin` exists and is enabled.
- In `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon`:
  - `AutoAdminLogon` = `1`
  - `DefaultUserName` = `ArcCheckin`
  - `DefaultDomainName` = the PC's current name
  - no `DefaultPassword` value and no `AutoLogonCount` value
- The LSA secret `DefaultPassword` holds a value. The script checks only that it's there, never what it is.
- InnoSoft's certificate is in the computer's **Trusted Publishers** store.

Intune runs the install again if any of these stops being true, for example:
- someone turns auto sign-in off or points it at another account;
- the PC is renamed;
- a plain-text password is put back in the registry.

Each install gives ArcCheckin a new password and keeps its profile, so Fusion isn't downloaded
again.

ArcCheckin's own settings (the Run entry and the policies in its registry) aren't checked. Its
registry is loaded only while it's signed in.

## What the install does

1. **Account:**
   - Creates the local account `ArcCheckin` (full name "ARC Check-in"), or updates it if it
     exists, with a **new random 32-character password**. Nobody ever sees it: it isn't shown or logged.
   - Password never expires; the user can't change it.
   - The account is put in **Users** and taken out of **Administrators** if it was there.
   - Group membership is checked through ADSI, because `Get-LocalGroupMember` fails on
     Entra-joined PCs when a group holds Entra SIDs.
2. **Auto sign-in:**
   - Stores the password as the LSA secret `DefaultPassword`, the way Sysinternals Autologon
     does. Only SYSTEM can read it.
   - Sets `AutoAdminLogon` = `1`, `DefaultUserName` = `ArcCheckin` and `DefaultDomainName` = the PC's name.
   - Removes any plain-text `DefaultPassword` from the Winlogon registry key, which other local
     users can read. ArcCheckinDemo had one when this app was installed.
   - Removes `AutoLogonCount`. Windows counts it down and then turns auto sign-in off, and an
     unattended Windows setup can leave one behind.
3. **ClickOnce trust:** adds InnoSoft's certificate to the computer's **Trusted Publishers**. ClickOnce
   then installs Fusion without its "Application Install - Security Warning" prompt. Without it,
   someone at the PC has to click **Install** the first time.
4. **ArcCheckin's own registry.** If ArcCheckin has never signed in, the install first creates its
   profile (`CreateProfile`, from the Default profile).
   - **Run entry `Innosoft Fusion`:** `C:\Windows\System32\rundll32.exe dfshim.dll,ShOpenVerbApplication https://utahclick.innosoftfusion.com/FusionClient.Application`.
     At each sign-in, ClickOnce checks for a Fusion update, installs it (the first time,
     Fusion itself), and opens Fusion.
   - **No lock, sign-out or password change** for ArcCheckin: `DisableLockWorkstation`,
     `DisableChangePassword` (under `Policies\System`), and `NoLogoff` and `StartMenuLogOff`
     (under `Policies\Explorer`). These are the user-side Group Policy settings Remove Lock
     Computer, Remove Change Password, Remove Logoff (Ctrl+Alt+Del options) and Remove Logoff
     on the Start Menu. Nobody knows ArcCheckin's password, so a locked or signed-out
     ArcCheckin could only be brought back with a restart. A standard user can't change these.
   - It removes a `Fusion*.appref-ms` shortcut from ArcCheckin's Startup folder, if one was put
     there by hand, so Fusion doesn't open twice.
5. Writes `Version` = `1.0.0` to `HKLM\SOFTWARE\USU\ARC Check-in Account`, then flushes the
   registry to disk.
   - Without the flush, a power cut seconds after an install (tested with a VM reset) kept
     the new password but lost the auto sign-in settings, so the PC stopped at the sign-in screen.

The install doesn't restart the PC or sign anyone out. The change takes effect at the next
restart, which Intune leaves to the PC's normal schedule.

**Why a Run entry and not a scheduled task:** `rundll32 dfshim.dll,ShOpenVerbApplication`
started by Task Scheduler (at sign-in, or by hand, as ArcCheckin in its own session) exits at
once with code 0 and does nothing: ClickOnce's service never starts and nothing is logged. The
same command run from the Run dialog, the Startup folder or a Run entry works.

## At the check-in desk

- **After a restart:** ArcCheckin signs in by itself, and Fusion opens at its staff sign-in
  screen. On ArcCheckinDemo that took 49 seconds from boot.
- **The first sign-in on a new PC:** Fusion downloads about 435 MB first, which took 1 to 3
  minutes (the VM and ArcCheckinDemo). On that first sign-in only, Windows also opens the Start
  menu in front of Fusion.
- **Fusion updates:** Fusion's ClickOnce manifest makes it check for an update every time it
  opens, and install it before opening. An InnoSoft release means a longer start once.
- **Closed Fusion:** reopen it from its desktop shortcut, or restart the PC.
- **The PC stays signed in:** nobody can lock it. Fusion's own staff sign-in is what protects
  it. Win+L does nothing. Ctrl+Alt+Del offers only Task Manager (plus **Switch user** if Shared
  PC mode is off, see below). Start and Win+X offer only Shut down and Restart.
- **If ArcCheckin gets signed out anyway** (from Task Manager, for example), the PC stops at the
  sign-in screen. Use the power button there to restart, and ArcCheckin signs in again.

### Signing in as someone else (IT)

Hold **Shift** while Windows starts, until the sign-in screen shows. Windows then skips the
automatic sign-in once, and the next restart signs ArcCheckin in again. Tested on the VM.

Remote tools that don't need the console (Intune, or SSH where it's set up) work as usual.

### Shared PC mode

It works with Shared PC mode on or off. Tested with ArcCheckinDemo's Shared PC settings
(guest accounts, account manager on, no deletion policy): Shared PC's cleanup doesn't delete
ArcCheckin, which is a normal local account.
- **Shared PC on:** it hides **Switch user**.
- **Shared PC off:** Ctrl+Alt+Del offers **Switch user**, which leaves ArcCheckin's session
  running behind a sign-in screen it can't get back into without a restart. Consider the
  policy *Hide entry points for Fast User Switching* (Administrative Templates → System →
  Logon). It applies to the whole PC.

## When InnoSoft renews its certificate

InnoSoft's current certificate expires on **2027-11-04**. After InnoSoft starts signing Fusion
with a new one:
- On PCs that already have Fusion, nothing changes: ClickOnce updates it as usual.
- On a new PC (or after an uninstall and reinstall), the first sign-in shows ClickOnce's security
  prompt once. Someone at the PC clicks **Install**.

To trust the new certificate:
1. Get it from the current manifest:
   ```powershell
   $xml = [xml](Invoke-WebRequest https://utahclick.innosoftfusion.com/FusionClient.Application -UseBasicParsing).Content
   $cert = [Security.Cryptography.X509Certificates.X509Certificate2]::new([Convert]::FromBase64String(($xml.GetElementsByTagName('X509Certificate') | Select-Object -First 1).'#text'))
   $cert | Format-List Subject, Issuer, Thumbprint, NotBefore, NotAfter
   [IO.File]::WriteAllBytes("$PWD\InnoSoft-Canada-Inc-<year>.cer", $cert.RawData)
   ```
2. Check that the subject is still InnoSoft Canada Inc.
3. Make a new series folder, for example `apps/ArcCheckinAccount/2`.
4. Put the new `.cer` in it, and update `$CertFile` and `$CertThumbprint` in `Install.ps1`, and
   `$CertThumbprint` in `Uninstall.ps1` and `Detect.ps1`.
5. Update the version everywhere it appears.
6. Supersede this app with **Uninstall previous version** = **No**. Uninstalling this one would
   delete ArcCheckin and its copy of Fusion.

## Uninstall

`Uninstall.ps1`:
1. Turns auto sign-in off and deletes the LSA secret, if auto sign-in is set for ArcCheckin.
2. Signs ArcCheckin out if it's signed in.
3. Deletes ArcCheckin's profile, which removes its copy of Fusion and its Run entry and policies.
4. Deletes the account.
5. Removes InnoSoft's certificate from Trusted Publishers.
6. Removes the version value last, so detection still says installed if a step fails.

The PC is left at the sign-in screen.

It doesn't uninstall POS for .NET, a separate app.

## Tested

**Lab VM.** A Hyper-V VM on Windows 11 Enterprise 25H2 (26200), never enrolled, with POS for .NET
1.14.1, 2026-12-22. Each script ran as SYSTEM from 32-bit `cmd.exe` in the package folder, as the
Intune agent runs them. The transcripts' `Host Application` is the `Sysnative` PowerShell.

| Test | Result |
|---|---|
| Install, no ArcCheckin yet | Exit code 0; account and profile created; detected |
| Install again before it ever signed in (profile exists, not loaded) | Exit code 0; new password; detected |
| Restart | ArcCheckin signed in; ClickOnce downloaded and opened Fusion 4.7.1.2300 **with no security prompt**, 89 to 93 seconds after boot |
| Win+L, Ctrl+Alt+Del, Win+X | Didn't lock; Ctrl+Alt+Del showed Switch user (Shared PC is off on the VM), Change a password and Task Manager (the install now removes Change a password too, confirmed on ArcCheckinDemo); Win+X showed only Shut down and Restart |
| Restart with Fusion installed | Fusion open 15 to 18 seconds after boot, no download |
| Shift held during a restart | Stopped at the sign-in screen; the next restart signed ArcCheckin in again |
| Uninstall while ArcCheckin was signed in | Exit code 0; signed out; profile, account and certificate gone; not detected |
| Reinstall, then an immediate power cut (VM reset) | Auto sign-in and certificate survived; Fusion downloaded and opened again |

**ArcCheckinDemo.** A Dell OptiPlex on Windows 11 Enterprise 25H2, Entra joined and Intune managed,
2026-12-22. It had university policies, Shared PC mode, and ArcCheckin set up by hand with
Fusion in its Startup folder. The install ran over SSH as SYSTEM from 32-bit `cmd.exe`, while
ArcCheckin was signed in.

| Test | Result |
|---|---|
| Install | Exit code 0. Existing account updated with a new password; plain-text `DefaultPassword` removed; Startup shortcut removed; group check worked with Entra SIDs in Administrators. Detected. |
| Restart | ArcCheckin signed in; Fusion open 49 seconds after boot, from its existing copy (no download); still detected, with no `DefaultPassword` written back |
| Win+L, Ctrl+Alt+Del | Didn't lock; Ctrl+Alt+Del showed only Task Manager |

## Pilot test

Still to check through Intune on one ARC PC. Tested on <device>, <date>:
- [ ] Install from Intune succeeds, and the transcript's `Host Application` is the `Sysnative` PowerShell
- [ ] Detection reports installed afterwards
- [ ] After the next restart, ArcCheckin signs in and Fusion opens with no security prompt
- [ ] Fusion's hardware (scanner, receipt printer) works as ArcCheckin
- [ ] Win+L does nothing; Ctrl+Alt+Del has no Lock, Sign out or Change a password
- [ ] Holding Shift during a restart reaches the sign-in screen, for IT
- [ ] It still signs in and opens Fusion after a Windows Update restart
- [ ] Detection still reports installed after a few days (no reinstall loop in the IME log)

## Troubleshooting

| Symptom | Check |
|---|---|
| The PC stops at the sign-in screen after a restart | Someone held Shift, or auto sign-in was changed: `reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"` should show `AutoAdminLogon` 1 and `DefaultUserName` ArcCheckin, and no `AutoLogonCount`. Detection then says not installed, and Intune reinstalls it at its next check. Or sync the device in Company Portal and restart. |
| ArcCheckin signs in but Fusion doesn't open | `reg query "HKU\<ArcCheckin's SID>\Software\Microsoft\Windows\CurrentVersion\Run"` while it's signed in should show `Innosoft Fusion`. Run the same command from Win+R to see ClickOnce's error. Check that utahclick.innosoftfusion.com is reachable. |
| ClickOnce asks "Application Install - Security Warning" | InnoSoft signs Fusion with a certificate other than the one in Trusted Publishers. See [When InnoSoft renews its certificate](#when-innosoft-renews-its-certificate). Clicking **Install** is safe if the publisher is InnoSoft Canada Inc. |
| Install fails | `ArcCheckinAccount-Install.log` names the step. |
| ArcCheckin's password is needed | It isn't known by design. Reinstalling (or the next install) sets a new one. To sign in as ArcCheckin, restart and let it sign in automatically. |
