# LapLogoff 2.0.0 (Intune Win32 app)

Signs out whoever is at the console when a laptop's lid closes, so the next person to open it
gets the sign-in screen. Made for shared laptops such as testing centers: a student closes the
lid and walks away, and their session is gone.

LapLogoff is a small C# program ([`source/LapLogoff.cs`](source/LapLogoff.cs)) that runs as
SYSTEM from boot, started by a scheduled task. There is no installer to download: `Install.ps1`
compiles the program on the device with the .NET Framework's own C# compiler, which is part of
Windows, so the package holds only source and scripts.

| Component | Source | SHA-256 |
|---|---|---|
| `source/LapLogoff.cs`, `source/Install.ps1`, `source/Uninstall.ps1` | This folder | (no downloads) |

Our own code, so the package is published as a GitHub Release (`"release": true`).

Microsoft Store: not applicable (in-house tool).

Logo ([`logo.png`](logo.png)): drawn for this app (a laptop with a sign-out arrow) with Pillow,
2026-12-18. There is no vendor logo.

## Why version 2

LapLogoff 1 was a modified [laplock](https://github.com/dechamps/laplock): a 32-bit C++ program
started in each user's session by a scheduled task for the `Users` group at sign-in, which
called `ExitWindows` when the lid-switch notification said "closed". It stopped working on
Windows 11 newer than 23H2.

**Why it stopped working** (found on a Surface Laptop 7 on Windows 11 25H2, build 26200, with
Shared PC mode and Fast First Sign-in, December 2026):

- With Fast First Sign-in on, Windows 11 24H2 and later sign in a local system account,
  **`WsiAccount`** ("A user account managed and used by the system for Web Sign-in scenarios"),
  about 12 seconds after boot. Its session is the one at the console while the sign-in screen
  shows, and it stays, disconnected, while people are signed in.
- That sign-in fires LapLogoff 1's **At log on** trigger first, so `laplogoff.exe` starts in
  `WsiAccount`'s session. The task's **If the task is already running: Do not start a new
  instance** setting then refuses every real sign-in (last run result `0x800710E0`, "The operator
  or administrator has refused the request"). The only copy running is the one that belongs to
  `WsiAccount`, so closing the lid never signs out the student.
- On 23H2, Fast First Sign-in's spare sessions (`defaultuser1000NN`) became the student's own
  session, so the one copy was in the right place.
- `laplogoff.exe` itself still loads and runs (the Visual C++ x86 runtime it needs was present),
  and the lid notification still arrives.

Also found while testing (Windows 11 25H2 and 26H2, lid close action **Take no action**):
- The lid notification (`GUID_LIDSWITCH_STATE_CHANGE`: 0 when the lid closes, 1 when it opens)
  reaches a hidden window both in a user's session and as SYSTEM in session 0.
- Nothing is written to any event log when the lid closes, so a task triggered by an event
  can't replace the program.

Version 2 doesn't depend on a sign-in trigger or on which session a copy started in. It runs once
per device as SYSTEM, from boot, and on lid close signs out whoever is in the console session,
except `WsiAccount` (see [How LapLogoff behaves](#how-laplogoff-behaves)). It's .NET Framework 4
code compiled on the device, so there's no runtime to install, and a student can't end it.

## Build the package

```sh
python3 tools/build.py LapLogoff/2
# -> out/LapLogoff/2/Install.intunewin
```

GitHub Actions builds the package as **LapLogoff-2.0.0** and tests install, detection and
uninstall as SYSTEM on Windows Server (which has no lid: it checks that LapLogoff installs,
starts and uninstalls, not that it signs anyone out).

## Intune app settings

| Setting | Value |
|---|---|
| App type | Windows app (Win32) |
| Package file | `Install.intunewin` |
| Name | LapLogoff 2.0.0 |
| Publisher | Utah State University |
| Install command | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1` |
| Uninstall command | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Uninstall.ps1` |
| Install behavior | System |
| Device restart behavior | Determine behavior based on return codes |
| Return codes | defaults |
| OS architecture | x64 |
| Minimum OS | Windows 11 24H2 (tested on 25H2). Not for 23H2: see [Windows 11 23H2](#windows-11-23h2) |
| Disk space required | 1 MB |
| Requirement rule (C# compiler) | File. Path `C:\Windows\Microsoft.NET\Framework64\v4.0.30319`, File or folder `csc.exe`, Property: File or folder exists, Associated with a 32-bit app on 64-bit clients: No |
| Detection rules | Custom script: [`Detect.ps1`](Detect.ps1), "Run script as 32-bit process" = **No** |
| Dependencies | None |
| Supersedence | The old LapLogoff app, **Uninstall previous version** = **Yes**. While some devices are still on 23H2, also assign both apps with a Windows version filter (see [Replacing LapLogoff 1](#replacing-laplogoff-1)) |

Both commands use plain `powershell.exe`, because Intune doesn't expand environment variables
in the uninstall command. Intune starts it as 32-bit PowerShell, and the scripts relaunch
themselves as 64-bit. See [Intune conventions](../../../README.md#intune-conventions).

Logs: `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\LapLogoff-*.log`
(`-Install`, `-Uninstall`, and `-Activity` for what LapLogoff itself did).

### Detection

`Detect.ps1` checks that `C:\Program Files\LapLogoff\LapLogoff.exe` is version 2.0.0 and that the
scheduled task `\LapLogoff\Lid close sign-out` exists and is enabled. It doesn't check that the
program is running right now: the task starts it again within 5 minutes if it stops.

## What the install does

1. Compiles `LapLogoff.cs` with `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe` into a
   temporary folder, and checks the result is version 2.0.0. A failed build changes nothing.
2. Stops an earlier LapLogoff 2 if one is running, then copies `LapLogoff.exe` (and its source,
   for reference) to `C:\Program Files\LapLogoff\`. Standard users can't change that folder.
3. Registers the scheduled task `\LapLogoff\Lid close sign-out`: runs `LapLogoff.exe` as SYSTEM
   at boot, and again every 5 minutes, which starts it if it has stopped and otherwise does
   nothing (**If the task is already running: Do not start a new instance**). It runs on
   battery, has no time limit, and restarts after a failure.
4. Cleans up after LapLogoff 1: stops any `laplogoff.exe` still running from
   `C:\Program Files\USU\LapLogoff\` (LapLogoff 1's uninstall can't stop it, see
   [Replacing LapLogoff 1](#replacing-laplogoff-1)), and if LapLogoff 1's task is gone, removes
   that folder (and `C:\Program Files\USU` if it's then empty).
5. Starts the task and checks that LapLogoff is running, so it works without a restart.

## How LapLogoff behaves

- It runs once per device, as SYSTEM in session 0, with no window. It registers a hidden window
  for the lid switch notification. Closing the lid sends it state 0, and opening it sends 1.
- **Lid closed, someone signed in at the console:** it signs that session out at once with
  `WTSLogoffSession`. Apps don't get to stop the sign-out, so unsaved work is lost, and there's
  no "apps are preventing sign-out" screen left for the next person to cancel. (LapLogoff 1 asked
  Windows to sign out normally, which an app with unsaved work could hold up.)
- **Lid closed at the sign-in screen,** or the lid opening: it does nothing but log it. With
  Fast First Sign-in on 24H2 and later, the session at the console while the sign-in screen
  shows belongs to Windows' own `WsiAccount` (see [Why version 2](#why-version-2)); LapLogoff
  never signs that account out, because that would interfere with the next person's sign-in.
  On 23H2 that session belongs to another account, which LapLogoff would sign out: see
  [Windows 11 23H2](#windows-11-23h2).
- **Remote Desktop sessions** are never signed out: only the session at the console is.
- **Everyone is signed out, staff included.** To use a laptop with the lid closed (with an
  external monitor), this app must not be on it.
- If LapLogoff starts while the lid is already closed with someone signed in, for example after
  the task restarts it, Windows sends the closed state at once, and it signs them out.
- Its log, `LapLogoff-Activity.log`, records each lid change and each sign-out by session
  number, not by user name. It starts over at 1 MB, keeping one older copy
  (`LapLogoff-Activity.old.log`).

`LapLogoff.exe --dry-run "<log file>"` logs what it would do without signing anyone out, for
testing on your own laptop. It can run alongside the installed copy.

### Power settings

Set the lid close action to **Take no action** on battery and plugged in (Settings Catalog:
**Power → Select Lid Close Action On Battery / Plugged In**). LapLogoff gets the notification
whatever the action is, but with **Sleep** the laptop goes to sleep as the sign-out starts, and
the sign-out may finish only when it wakes. With Shared PC mode, leave **Set Power Policies**
unset, or it sets the lid action to Sleep.

## Windows 11 23H2

LapLogoff 2 isn't for devices on Windows 11 23H2 with Fast First Sign-in on, and it hasn't been
tested on 23H2 at all. Keep LapLogoff 1 on those devices until they're upgraded:
[Replacing LapLogoff 1](#replacing-laplogoff-1) shows how.

- Signing people out should work on 23H2 too. The lid notification, `WTSLogoffSession` and the
  C# compiler were all part of Windows long before 23H2.
- The problem is the sign-in screen. On 23H2, Fast First Sign-in keeps a session waiting there,
  and it belongs to a local `defaultuser1000NN` account, not `WsiAccount`. Closing the lid at
  the sign-in screen would make LapLogoff sign that session out. On a 23H2 laptop with Shared PC
  mode (October 2026), just disconnecting that session (`tsdiscon`) made the next sign-out hang
  at "Just a moment", twice, and each time the laptop needed a hard restart. Signing it out
  hasn't been tried.
- Adding `defaultuser1000NN` to `IsWindowsSignInAccount` isn't a fix. Fast First Sign-in
  [connects each new non-admin Entra ID account to one of those local accounts](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-authentication#enablefastfirstsignin),
  so a student's own session probably has that name too, and LapLogoff would stop signing
  students out.

## Replacing LapLogoff 1

LapLogoff 1 installed `C:\Program Files\USU\LapLogoff\laplogoff.exe` and the scheduled task
`\LapLogoff`. Version 2 uses different names (`C:\Program Files\LapLogoff\`, task
`\LapLogoff\Lid close sign-out`), so they don't interfere. Its uninstall command can't remove
version 2's files or task.

In Intune, make LapLogoff 2.0.0 supersede the old app with **Uninstall previous version** =
**Yes**, so Intune runs the old app's uninstall script first. How to assign the two apps depends
on whether any devices are still on Windows 11 23H2.

**Every device on 24H2 or later:** assign LapLogoff 2.0.0 as Required, and remove the old app's
Required assignments.

**Some devices still on 23H2** (during a phased Windows upgrade, for example): let each device's
Windows version decide which app it gets. Make an Intune assignment filter for Windows with this
rule, or use one your tenant already has with the same rule:

```
(device.osVersion -startsWith "10.0.26") or (device.osVersion -startsWith "10.0.28")
```

It matches builds that start with 10.0.26 (Windows 11 24H2, 25H2 and 26H2: 26100, 26200 and
26300) or 10.0.28, but not 23H2 (22631). Check it with the filter's **Preview devices** first.
Then:

- LapLogoff 2.0.0: Required, with the filter set to **Include filtered devices in assignment**.
- The old app: keep its Required assignments, with the same filter set to **Exclude filtered
  devices from assignment**.

A device on 23H2 keeps LapLogoff 1. Once Intune sees its new Windows version, at a check-in
after the upgrade, the filter moves it from the old app's assignment to LapLogoff 2's, so Intune
uninstalls LapLogoff 1 and installs LapLogoff 2. Until then, closing its lid signs no one out
(LapLogoff 1 doesn't work on 24H2 and later with Fast First Sign-in on). When no devices are
left on 23H2, remove the old app's assignments.

Don't count on the **Minimum OS** requirement alone to keep LapLogoff 2 away from 23H2 devices.
Microsoft's [supersedence documentation](https://learn.microsoft.com/intune/app-management/deployment/configure-win32-supersedence)
doesn't say whether Intune still uninstalls the old app on a device where the new one isn't
applicable (its examples assume both are), and an admin on
[Microsoft Q&A](https://learn.microsoft.com/answers/questions/1687179/superseding-win32-app-not-installing-after-superse)
reported exactly that: the old app uninstalled, and the new one blocked by its requirement. A
23H2 device would be left with neither.

LapLogoff 1's uninstall script removes its task but not its file: the copy running in
`WsiAccount`'s session keeps `laplogoff.exe` in use, so `Remove-Item` fails. The script still
exits 0, and the old app's detection (file **and** task) then says not installed, so Intune
records success. LapLogoff 2's install stops that copy and removes the folder (step 4 of
[What the install does](#what-the-install-does)). Tested both ways on a 25H2 device.

## Uninstall

`Uninstall.ps1` disables and stops the task, stops `LapLogoff.exe` and checks it has stopped
(if it hasn't, it fails and removes nothing), then removes the task, the empty `\LapLogoff` task
folder and `C:\Program Files\LapLogoff\`. It leaves the logs.

## Tested

On a Surface Laptop 7 (Intel) on Windows 11 25H2 (build 26200.10251), Shared PC mode, Fast First
Sign-in on, LapLogoff 1 installed, December 18, 2026. Each script ran as SYSTEM from 32-bit
`cmd.exe` in the package folder, with the README's commands, as the Intune agent runs them:

| Test | Result |
|---|---|
| LapLogoff 1's uninstall script | Exit code 0; task removed; `laplogoff.exe` left behind, still running in `WsiAccount`'s session |
| Install | Exit code 0; `Host Application` is the `Sysnative` PowerShell; compiled, task registered, LapLogoff running as SYSTEM in session 0 within seconds |
| Detection after install | Detected |
| Local admin signed in, lid closed | Signed out at once (log: "signing out console session 2") |
| Lid closed at the sign-in screen, twice | Nothing happened (log: "Windows' own sign-in session (WsiAccount) ... leaving it alone"); the next sign-in worked |
| Entra ID user signed in (a new session 3; `WsiAccount` stays disconnected in session 1), lid closed | Signed out at once (log: "signing out console session 3") |
| Uninstall | Exit code 0; process, task and folder gone; detection says not installed |
| Reinstall with LapLogoff 1's leftover folder present | Exit code 0; leftover folder and the empty `C:\Program Files\USU` removed; detected |
| Restart | LapLogoff running as SYSTEM 18 seconds after boot, before anyone signed in |

## Pilot test

Still to check through Intune on a pilot device. Tested on <device>, <date>:
- [ ] If some devices are still on 23H2: one in the assigned groups keeps LapLogoff 1 and doesn't get LapLogoff 2
- [ ] Install from Intune succeeds, and the transcript's `Host Application` is the `Sysnative` PowerShell
- [ ] Detection reports installed afterwards
- [ ] Task Manager → Details shows `LapLogoff.exe` running as `SYSTEM`
- [ ] A test user signs in and closes the lid: back at the sign-in screen when the lid opens, and `LapLogoff-Activity.log` says "signing out console session"
- [ ] Closing the lid at the sign-in screen does nothing
- [ ] After a restart, LapLogoff is running again before anyone signs in
- [ ] End `LapLogoff.exe` in Task Manager as an admin: it's running again within 5 minutes
- [ ] On battery, with the lid closed for a while and opened again: signed out
- [ ] Uninstall from Intune succeeds, detection reports not installed, and closing the lid no longer signs out
- [ ] Reinstall works

## Troubleshooting

| Symptom | Check |
|---|---|
| Not applicable | The device has no `csc.exe` in the .NET Framework 4 folder (see the requirement rule). Windows 10 and 11 include it. |
| Install fails | `LapLogoff-Install.log`: a compiler error, or "isn't running after starting the task" with the task's last result. Then `LapLogoff-Activity.log`. |
| Closing the lid doesn't sign out | `LapLogoff-Activity.log`: is there a "Lid closed" line at that time? If not, check `LapLogoff.exe` is running (Task Manager → Details, as SYSTEM). If it says "nobody is signed in", the session wasn't at the console. |
| Signed out, but only after the lid opens again | The lid close action is Sleep: see [Power settings](#power-settings). |
| Closing the lid at the sign-in screen signs something out | On 23H2 with Fast First Sign-in, it does: see [Windows 11 23H2](#windows-11-23h2). On 24H2 and later it shouldn't: the log names the console session's account only when it's `WsiAccount`. If another Windows-managed account shows up there, it needs adding to `IsWindowsSignInAccount` in `LapLogoff.cs`. |
| LapLogoff 1 on a device: why doesn't it work? | `Get-Process laplogoff -IncludeUserName` shows its one copy running as `WsiAccount`, and `Get-ScheduledTask LapLogoff \| Get-ScheduledTaskInfo` shows last result `0x800710E0` (a sign-in refused because that copy is "already running"). See [Why version 2](#why-version-2). |
