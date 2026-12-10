# NetSupport School Student 14.00.0015, room Ephraim (Intune Win32 app)

Installs the **Student** component of NetSupport School 14.00.0015 (the client a teacher's Tutor
console connects to), licensed with your NetSupport School license, in the room **Ephraim**.
It starts as a service (`Client32`) right away and at every boot, so no sign-in or restart is
needed. Nothing else from NetSupport School is installed: no Tutor, Tech Console or tools.

This is one of two variants of the same install. The other,
[NetSupport School Student (Nephi)](../14-Nephi/), puts the Student in the room Nephi instead.
**Assign only one of them to a device**; see [Rooms](#rooms).

| Component | Source | SHA-256 |
|---|---|---|
| `NetSupport School.msi` (NetSupport School 14.00.0015, x86, per machine) | Not public: NetSupport's My Support area for customers (sign-in required), or your NetSupport reseller | `e951abe46052119941444be2db2957d1cc31fce6c6574ba19dbf1f2fd5cf74a8` |

NetSupport doesn't publish a checksum. The hash is of the copy this app was built and tested with
(December 2026), whose Authenticode signature is valid: NETSUPPORT LTD., an EV code-signing
certificate from GlobalSign. Check the signature of any copy you download (**Properties →
Digital Signatures** on the file, or `Get-AuthenticodeSignature`) before trusting its hash.

**Built locally, not by CI.** The MSI is behind NetSupport's customer sign-in, so `build.py` can't
download it, and NetSupport's license doesn't allow redistributing it, so there's no public
release (see [Build the package](#build-the-package)).

Microsoft Store: only the NetSupport School **Tutor** is there (`NetSupport School Tutor`, a
per-user Store package; checked December 2026 with `tools/store_check.py`), not the Student.

Logo ([`logo.png`](logo.png)): the MSI's `ARPPRODUCTICON` (its Add/Remove Programs icon, the
NetSupport School mark) from its Icon table, 128×128 frame (the largest it has) scaled to
256×256, retrieved 2026-12-10.

## Build the package

Get `NetSupport School.msi` (above), check its signature, and put it in `.cache/downloads/`. Then:

```sh
python3 tools/build.py NetSupportSchoolStudent/14-Ephraim
# -> out/NetSupportSchoolStudent/14-Ephraim/Install.intunewin
```

`build.py` checks the MSI's SHA-256 first, and stops if it isn't the copy this app was tested
with. GitHub Actions checks this folder but doesn't build or test it, since it can't get the MSI.

The package holds the MSI and `Install.ps1`, but no license: the license goes in the Intune
install command (below), so the `.intunewin` is the same for any NetSupport School license.

## Intune app settings

| Setting | Value |
|---|---|
| App type | Windows app (Win32) |
| Package file | `Install.intunewin` |
| Name | NetSupport School Student 14.00.0015 (Ephraim) |
| Publisher | NetSupport Ltd |
| Install command | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1 -Licensee "<LICENSEE>" -SerialNumber "<SERIAL>" -MaxClients "<MAXCLIENTS>" -AuthCode "<AUTHCODE>"` |
| Uninstall command | `msiexec /x {9BD114C3-6A02-4D95-9047-915CF0AD0CDA} /qn /norestart /l*v "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\NetSupportSchoolStudent-14.00.0015-Uninstall.log"` |
| Install behavior | System |
| Device restart behavior | Determine behavior based on return codes |
| Return codes | defaults |
| OS architecture | x64 |
| Minimum OS | Windows 10 21H2 or later |
| Disk space required | 400 MB |
| Requirement rule (VBScript) | File. Path `C:\Windows\SysWOW64`, File or folder `vbscript.dll`, Property: File or folder exists, Associated with a 32-bit app on 64-bit clients: No |
| Detection rules | Custom script: [`Detect.ps1`](Detect.ps1), "Run script as 32-bit process" = **No** |

**Replace the four placeholders in the install command** with your NetSupport School license
details. NetSupport's license sheet labels them differently from the MSI:

| Placeholder | Line on NetSupport's license sheet | MSI property |
|---|---|---|
| `<LICENSEE>` | **Company Name** | `NSM_LICENCEE` |
| `<SERIAL>` | **Serial Number** | `NSM_SERIALNO` |
| `<MAXCLIENTS>` | **Clients** | `NSM_MAXCLIENTS` |
| `<AUTHCODE>` | **License Code** (`0x` and 8 hex digits) | `NSM_AUTHCODE` |

Copy each one exactly as the sheet has it, including the Company Name's spaces and capitals,
and keep the quotes. **Expiry** on the sheet needs nothing here when it says Never (as
tested). `Install.ps1` stops with an error if any value is missing or still a placeholder, and
the MSI rejects a wrong License Code (exit code 1603; nothing is installed). **Never put the
license in this repo**: it's public.

The license isn't a secret from the devices: the install writes it to `NSM.LIC` in the install
folder, and it's in the logs (the Intune agent's, which record the install command, the
`Host Application` line of the script's transcript, and msiexec's). It is from everyone else,
so share the `.intunewin` freely but not the install command.

The uninstall command runs msiexec directly, with no script; see [Uninstall](#uninstall).

Logs, in `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\`:
- `NetSupportSchoolStudent-Install.log`, the script's transcript
- `NetSupportSchoolStudent-14.00.0015-Install.log`, msiexec's log of the install
- `NetSupportSchoolStudent-Uninstall-<product code>.log`, msiexec's log of an installed version
  the script removed first (see [What the install does](#what-the-install-does))
- `NetSupportSchoolStudent-14.00.0015-Uninstall.log`, from the uninstall command

## What the install does

[`source/Install.ps1`](source/Install.ps1), as SYSTEM, relaunched as 64-bit PowerShell:

1. Checks the license parameters, and that the device has VBScript (see
   [VBScript](#vbscript)).
2. Stops if NetSupport Manager is installed: the MSI refuses to install next to it.
3. Looks for NetSupport School already installed, any version (they share the upgrade code
   `{AEE1C349-6307-48E9-B504-A9FA23EB8BDC}`), and:
   - stops if it has the **Tutor** or **Tech Console**: that's a teacher's device, and removing
     NetSupport School would take them away
   - stops if it's newer than 14.00.0015 (update this package instead)
   - otherwise uninstalls it, because installing over an existing Student keeps its room (see
     [Rooms](#rooms))
4. Runs the MSI:
   `msiexec /i "NetSupport School.msi" /qn /norestart STUDENT=1 ROOMSPEC="Ephraim" NSM_EVAL=0 NSM_LICENCEE="…" NSM_SERIALNO="…" NSM_MAXCLIENTS="…" NSM_AUTHCODE="…" /l*v "<log>"`.
   `STUDENT=1` alone selects the Student; in a silent install every other component stays off.
   The transcript shows this command with `<license>` in place of the values.
5. Checks that `client32u.ini` says `RoomSpec=Ephraim`.

What the MSI installs: the Student under `C:\Program Files (x86)\NetSupport\NetSupport School\`
(32-bit), the `Client32` service (automatic, running as LocalSystem), the `nskbfltr` keyboard
filter driver, and inbound Windows Firewall rules for `CLIENT32.exe` and `PCINSSCD.exe`, so the
Tutor can find and connect to the Student. It writes `HKLM\SOFTWARE\WOW6432Node\NetSupport School\InstalledFeatures`
(`Student=1`). No shortcuts, and no restart needed (exit code 0).

## Detection

[`Detect.ps1`](Detect.ps1) reports the app as installed when both hold:
- NetSupport School 14.00.0015 is installed: `DisplayVersion` = `14.00.0015` under
  `HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\{9BD114C3-6A02-4D95-9047-915CF0AD0CDA}`
  (the 32-bit registry, since the MSI is 32-bit)
- the room is Ephraim: `RoomSpec=Ephraim` in the `[Client]` section of
  `C:\Program Files (x86)\NetSupport\NetSupport School\client32u.ini`

The room check is why this is a script and not an MSI rule: a device in another room is "not
installed" here, so Intune runs `Install.ps1`, which moves it to this room.

## Rooms

A Student's room is `RoomSpec` in the `[Client]` section of `client32u.ini` (and `client32.ini`)
in its install folder. A Tutor set to a room finds the Students in it. The MSI writes it from the
`ROOMSPEC` property, but only on a fresh install: on a reinstall or upgrade, its custom actions
read the room from the installed `client32u.ini` first, and that wins. Uninstalling removes
`client32u.ini`, so the next install starts clean.

Don't change rooms by editing `client32u.ini`: its first line is a checksum of the rest.
NetSupport's own `setroom.exe` has no command line for it.

**To move devices between rooms**, change their assignments: remove the device (or its group)
from the Ephraim app's assignment and add it to the Nephi app's. On the next check-in, the Nephi
app's detection sees room Ephraim, reports not installed, and its `Install.ps1` uninstalls
NetSupport School and installs it again in room Nephi. The Ephraim app does nothing once
unassigned. **Never leave both assigned to the same device**: each would move it back, at every
check-in. Don't use an uninstall assignment for the old room either: it would remove the Student
the other app just installed.

## VBScript

NetSupport School's MSI runs 26 VBScript custom actions, and fails without VBScript (exit code
1603, "Error 2738" in its log). Windows 11 24H2 has VBScript as a Feature on Demand, installed
by default, but Microsoft has announced it'll be off by default in a later release and then
removed. The **requirement rule** above makes a device without it show the app as **Not
applicable** instead of a failed install. If that happens, add the `VBSCRIPT` feature
(**Settings → System → Optional features**, or `DISM /Online /Add-Capability /CapabilityName:VBSCRIPT~~~~`),
or use a later NetSupport School release if NetSupport has dropped VBScript from its installer.

## Uninstall

The uninstall command runs `msiexec /x` on the product code. It removes the Student, its service,
driver and firewall rules, and `client32u.ini`, `client32.ini` and `NSM.LIC`, with no restart.
It leaves three files under `C:\Program Files (x86)\NetSupport\`, `sec.log` among them, and
`HKLM\SOFTWARE\WOW6432Node\NetSupport Ltd\Client32` (the versions installed before). Neither
affects detection or a later install.

It removes NetSupport School 14.00.0015 whatever it includes, so don't target it at a teacher's
device that has the Tutor.

## Tested

Before the first pilot, on a GitHub-hosted Windows Server 2025 runner (December 2026), with
every msiexec run as SYSTEM from 32-bit `cmd.exe`, as the Intune agent runs it:

| Test | Result |
|---|---|
| Fresh install, in each room | Exit code 0, `RoomSpec` as given, `Client32` service running |
| Install with one room over a Student installed in the other | Exit code 0, but the room is unchanged |
| Uninstall, then install in another room | Exit code 0, new room |
| Wrong authorisation code | Exit code 1603 in 2 seconds; nothing installed |
| No license on the command line (evaluation) | Exit code 1603: the evaluation license the MSI creates fails its own check ("expired") |

Then both packages, as built by `build.py`, with the license filled into the README's install
command:

| Test | Result |
|---|---|
| `tools/test_app.py`, each app | Pass: not detected, install exit code 0, detected, uninstall exit code 0, not detected |
| Moving rooms: one room's app on a device in the other room | Exit code 0. The script uninstalled NetSupport School first; then only the new room's app detected |
| The same app again on a device already in its room | Exit code 0, still detected |
| Placeholders left in the install command, or no parameters | Exit code 1 with the reason in the transcript; nothing installed |
| Wrong authorisation code | Exit code 1 (msiexec 1603); nothing installed |
| On a device with Tutor and Student | Exit code 1, "This device has the NetSupport School Tutor"; Tutor left installed |
| Uninstall command on that device | Exit code 0; everything removed |

## Pilot test

Tested on <device>, <date>:
- [ ] Install from Intune succeeds, and the transcript's `Host Application` is the `Sysnative` PowerShell
- [ ] Detection reports installed afterwards
- [ ] `Find-UninstallEntry.ps1 -Name 'NetSupport School'` shows 14.00.0015, the 32-bit registry and the product code above
- [ ] A Tutor set to room Ephraim sees the device, and can view and control it
- [ ] A signed-in student sees nothing unexpected (no prompts)
- [ ] Moving the device to the Nephi app (see [Rooms](#rooms)) changes its room
- [ ] Uninstall from Intune succeeds, and detection reports not installed
- [ ] Reinstall works

## Troubleshooting

| Symptom | Check |
|---|---|
| Not applicable | The device has no VBScript: see [VBScript](#vbscript). |
| Install fails at once, exit code 1 | `NetSupportSchoolStudent-Install.log` says why: a placeholder left in the install command, a Tutor on the device, NetSupport Manager, or a newer NetSupport School. |
| Install fails with 1603 | Open `NetSupportSchoolStudent-14.00.0015-Install.log` and search for `Return value 3`. At `LicenceCheckSilentInstall`: a license value is wrong (check each against the license). `Error 2738`: no VBScript. |
| Install shows as failed but the Student is there | Detection: check `DisplayVersion` under the uninstall key, and `RoomSpec` in `client32u.ini` (above). |
| The device keeps reinstalling | Both room apps are assigned to it: remove one. |
| The Tutor doesn't see the device | Check the Tutor's room, that the `Client32` service is running, and that the network allows NetSupport's traffic between them (the firewall rules cover Windows Firewall only). |
