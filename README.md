# Intune Apps

Intune Win32 app packages. Each app is a folder of scripts plus a manifest that pins its installers
by URL and SHA-256. A shared build script downloads the installers, checks their hashes and builds
the `.intunewin`. Installers and packages are never committed.

**Website: https://alejandro-usu.github.io/intune-apps/** lists every app with its
download, install and uninstall commands, and detection rule or script, ready to copy into
Intune. See [Website](#website).

**Working with an AI coding agent?** [AGENTS.md](AGENTS.md) gives it this repo's rules and
workflow. Claude Code, Codex, GitHub Copilot's coding agent and Cursor read it on their own; point
any other agent at it before it starts.

## Apps

| App | Installs |
|---|---|
| [Python/3.14](apps/Python/3.14/) | Python 3.14.7, all users, on PATH, with the `py` launcher |
| [Python/3.15](apps/Python/3.15/) | Python 3.15.2, all users, on PATH, with the `py` launcher |
| [PythonPackages/3.15](apps/PythonPackages/3.15/) | numpy, matplotlib, pandas, scipy, sympy, dataretrieval and ipykernel, pinned and installed offline into Python 3.15. Depends on Python/3.15. |
| [PyCharm/2026.2-Python3.14](apps/PyCharm/2026.2-Python3.14/) | PyCharm 2026.2.3, with Python 3.14 as the default interpreter and first-run prompts pre-answered. Depends on Python/3.14. |
| [PyCharm/2026.2-Python3.15](apps/PyCharm/2026.2-Python3.15/) | The same PyCharm 2026.2.3, with Python 3.15 as the default interpreter. Depends on Python/3.15. Assign only one of the two PyCharm apps to a device. |
| [BoxTools/4](apps/BoxTools/4/) | Box Tools 4.32.0.1324, machine-wide, which then updates itself. Needs .NET Framework 4.8, which Windows 10 and 11 already have (enforced with a requirement rule). |
| [Zotero/10](apps/Zotero/10/) | Zotero 10.0.8, x64, all users, with Zotero's own updater |
| [BeekeeperStudio/6](apps/BeekeeperStudio/6/) | Beekeeper Studio 6.3.5, x64, all users, from the vendor's MSI (no self-updates), plus the Visual C++ Redistributable it needs if the device lacks it |
| [NetSupportSchoolStudent/14-Ephraim](apps/NetSupportSchoolStudent/14-Ephraim/) | The NetSupport School 14.00.0015 Student (no Tutor), licensed from the install command, in room Ephraim. Built locally: the MSI is behind NetSupport's customer sign-in. |
| [NetSupportSchoolStudent/14-Nephi](apps/NetSupportSchoolStudent/14-Nephi/) | The same Student in room Nephi. Assign only one of the two NetSupport apps to a device. |
| [PosForDotNet/1.14](apps/PosForDotNet/1.14/) | Microsoft POS for .NET 1.14.1, all users, the point-of-service library Innosoft Fusion's client lists as a prerequisite. Needs .NET Framework 4.8 (requirement rule). |
| [LapLogoff/2](apps/LapLogoff/2/) | LapLogoff 2.0.0: signs out whoever is at the console when a laptop's lid closes, for shared laptops such as testing centers. Our own code, compiled on the device; nothing to download. |
| [ArcCheckinAccount/1](apps/ArcCheckinAccount/1/) | ARC Check-in Account 1.0.2: a local account, ArcCheckin, that signs in automatically and opens Innosoft Fusion (a per-user ClickOnce app) on the Aggie Recreation Center's check-in PCs. Scripts only; nothing to download. |

## Layout

```
AGENTS.md             instructions for AI coding agents (CLAUDE.md points Claude Code to it)
apps/
  <Product>/          for example Python, PyCharm
    <Series>/         one folder per version series, for example 3.14, 2026.2
                      (plus a suffix when one version comes in variants, for example
                      2026.2-Python3.14 and 2026.2-Python3.15)
      app.json        name, version, setup file, installer URLs + SHA-256
      README.md       Intune app settings and what the install does
      logo.png        the app's logo, transparent, for the website (see App logos)
      logo-intune.png the same logo on a square colored from it, for Intune (tools/intune_logo.py)
      Detect.ps1      custom detection script, if the app needs one (uploaded to Intune
                      separately, not packaged)
      source/         scripts and config packaged with the installers, if the app needs them
        Install.ps1
        Uninstall.ps1
        ...
  _template/          starting point for a new app (never built)
tools/
  build.py            builds one or all apps
  intunewin.py        creates, verifies and unpacks .intunewin files on any OS
  test_app.py         installs, detects and uninstalls an app on Windows, like Intune
                      (CI runs it; see With GitHub Actions)
  msi.py              reads an MSI's product details, for intunewin.py and inspect_installer.py
  inspect_installer.py
                      names an installer's type and suggests its Intune commands
  store_check.py      checks whether an app is in the Microsoft Store
  Find-UninstallEntry.ps1
                      for a test device: what an installed app registered, as README rows
  pin_wheels.py       pins a packages app's wheels (see apps/PythonPackages/3.15)
  intune_logo.py      makes logo-intune.png from an app's logo.png (see App logos)
site/
  build.py            generates the website from apps/ (template.html is its page)
.github/workflows/
  build.yml           checks every app, builds and tests the ones a push changed, publishes
                      releases and the website
worker.js, wrangler.jsonc
                      the Cloudflare Worker that also serves the website (see Website)
```

An app is named by its path under `apps/`, such as `Python/3.14`. That's the name `build.py`
and the CI workflow use.

- **Patch releases** (3.14.7 → 3.14.8, 2026.2.3 → 2026.2.4) update their series folder in place.
- **A new series** (Python 3.15, PyCharm 2026.3) gets a new folder next to the old one, usually
  a copy of it. Delete the old folder once that version is retired in Intune.
- **Variants** of the same version get a suffix on the series folder that says how they
  differ, such as `PyCharm/2026.2-Python3.15` (PyCharm 2026.2, defaulting to Python 3.15).

Build output and the download cache are git-ignored:
- `out/<Product>/<Series>/`: everything to upload to Intune for that app: the
  `<setup file>.intunewin`, `Detect.ps1` (if the app has one) and `Intune settings.txt` (the
  README's settings and detection rule as plain text). For example
  `out/PyCharm/2026.2-Python3.15/Install.intunewin`.
- `.cache/downloads/`

## Adding an app

First check whether the Microsoft Store has it:

```sh
python3 tools/store_check.py "Zoom"
```

It lists the Store's matches and how each installs: as a Store package or with the vendor's own
installer, and per user or per machine. If the vendor's own listing installs the way you need,
add it to Intune as a **Microsoft Store app (new)** instead: there's nothing to package, and
Intune keeps it up to date. Package it here when it isn't listed or the listing doesn't fit, for
example because it installs only per user, or the version must be pinned, and say which in the
app's README. (Checked November 2026: none of this repo's apps are in the Store. Its Python
listings stop at 3.13 and install per user, and PyCharm isn't there.)

Then decide whether the app needs scripts:

- **No scripts:** the installer's own command line does everything, and Intune can detect it
  with a built-in rule (MSI product code, file version or registry value). Most MSIs and
  well-behaved EXE installers fit here. [Python/3.14](apps/Python/3.14/) is an example: just
  `app.json`, a README and the logo.
- **Scripts:** the install needs more than one step, such as extra configuration, firewall
  rules or per-user settings, or detection needs logic. [PyCharm/2026.2-Python3.15](apps/PyCharm/2026.2-Python3.15/) is an example.

Then:

1. Copy `apps/_template` to `apps/<Product>/<Series>`, for example `apps/Zoom/6.5`. The product
   folder has no version in its name; the series folder is the version line you'll update in
   place. For an app without scripts, delete `source/` and `Detect.ps1`.
2. Fill in `app.json`:
   - **`downloads`:** each installer's URL and SHA-256. Take the hash from the vendor's
     published checksum where there is one; `python3 tools/inspect_installer.py <URL>`
     downloads the file and prints its SHA-256 to compare. Downloaded files land at the top of
     the package, under the URL's file name, or under `file` if you set it.
     An installer with no public URL, only behind the vendor's customer sign-in, takes
     `"manual"` (where to get it) instead of `"url"`, plus `file` and `sha256`. `build.py`
     then expects the file in `.cache/downloads/` under that name; CI checks the app but never
     builds or tests it, so build it locally (see [Locally](#locally)). The website says so
     on its card. [NetSupportSchoolStudent/14-Ephraim](apps/NetSupportSchoolStudent/14-Ephraim/)
     is an example.
   - **`version`:** used in the CI artifact name.
   - **`setupFile`:** the file Intune runs. For an app without scripts, that's the installer
     (one of the downloads). With scripts, it's normally `Install.ps1`.
   - **`dependsOn`** (optional): the app this one depends on in Intune, by its name here, for
     example `"Python/3.15"`. Its product and version are added to the CI artifact name.
   - **`release`** (optional): `true` to also publish the package as a public GitHub Release,
     for a permanent download on the website. Only set it when the installer's license allows
     redistributing it. The Python apps have it; PyCharm doesn't, because JetBrains' installer
     isn't ours to redistribute.
3. With scripts, write `source/Install.ps1`, `source/Uninstall.ps1` and `Detect.ps1`. The
   template already handles the 64-bit relaunch, logging to the Intune logs folder, and exit
   codes. Detection should check for the exact version this package installs.
4. Fill in `README.md` with the Intune settings: the install and uninstall commands, and the
   detection rule. `python3 tools/inspect_installer.py <Product>/<Series>` names the
   installer's type and prints its commands as README rows, and for an MSI its detection rule
   too (see [Silent install switches](#silent-install-switches)).
5. Add the app's logo, `logo.png` and `logo-intune.png` (see [App logos](#app-logos)).
   `tools/build.py --check` fails without them.
6. Build it locally (below), or push and let CI build it. CI also installs, detects and
   uninstalls it on a Windows runner, so a wrong command or detection rule shows up there first.

Before assigning a new app widely, test it on one pilot device: install, detection, uninstall,
and anything that should happen for users (sign in as a test user). Copy
`tools/Find-UninstallEntry.ps1` to the device and run it after installing: it shows what the
install registered (version, 64- or 32-bit, uninstall command) and prints a registry detection
rule in the README's format. The conventions below come from what went wrong, or nearly did,
while piloting the apps in this repo.

## Intune conventions

### Install and uninstall commands

- **No environment variables in the uninstall command.** Intune doesn't expand them there
  ([Microsoft docs](https://learn.microsoft.com/en-us/intune/app-management/deployment/add-win32)),
  so `%SystemRoot%`, `%ProgramData%` and the like must not appear. Use literal paths, for example
  `/log "C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\<App>-Uninstall.log"`. Keep
  the install command the same way for consistency.
- **Scripts:** use `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1` (and
  `.\Uninstall.ps1`). The Intune agent is 32-bit, so this starts 32-bit PowerShell.
  `%SystemRoot%\System32\...\powershell.exe` doesn't help: Windows redirects a 32-bit
  process's `System32` to `SysWOW64`. Instead, the scripts check for this and relaunch
  themselves through `C:\Windows\Sysnative\...\powershell.exe`, the 64-bit PowerShell, so
  Program Files, HKLM and firewall changes land in the right place. Without the relaunch, a
  script that reads `HKLM:\SOFTWARE\<Vendor>` sees the 32-bit copy of that key: a Kaltura
  Classroom configuration script found no install there, reported nothing to do and exited 0,
  so Intune showed a success with the app unconfigured. Don't put the `Sysnative`
  path in the command itself; it only exists for 32-bit callers and would break if the agent
  ever became 64-bit.
- **To confirm the relaunch,** open the script's transcript in the Intune logs folder. The
  `Host Application` line should show `C:\Windows\Sysnative\WindowsPowerShell\v1.0\powershell.exe`.
- **Installers run directly** (no script) don't involve PowerShell. A 64-bit MSI writes to the
  64-bit registry and Program Files even when a 32-bit process starts it. For an EXE installer,
  confirm where it installed on the pilot device. The Python installer was checked and is fine.
- **A script that runs msiexec should exit with 1618 when msiexec returns it** (another
  installation is in progress), not with 1. Intune's default return codes retry 1618 later, but
  treat 1 as a failure. Windows Installer can still be busy after `msiexec.exe` has exited: on a
  classroom PC, an uninstall's cleanup ran 19 seconds after the next install had already failed
  with 1618.
- **An installer that leaves a program running** never lets `Start-Process -Wait` return,
  because `-Wait` also waits for every process the installer started. 3DxWare's installer leaves
  its tray program running, so a script that waits that way sits until Intune's timeout. Instead,
  start it with `-PassThru`, read `$process.Handle` straight away (otherwise Windows PowerShell
  can lose the exit code and report it as empty), then call `$process.WaitForExit()` and read
  `$process.ExitCode`.
- **Logs** go to `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\`, so Intune's
  "Collect diagnostics" picks them up.

### Silent install switches

Most installers are made with one of a few tools, and each tool has its own switches.
`python3 tools/inspect_installer.py` names the tool from markers in the installer and prints
these commands for it, with a log in the Intune logs folder. Try them on a test device or in
[Windows Sandbox](#trying-an-installer-in-windows-sandbox), since vendors can change or add
switches. The uninstaller's path comes from the app's uninstall entry: run
`tools/Find-UninstallEntry.ps1` on the test device.

| Installer type | Install | Uninstall | Log |
|---|---|---|---|
| MSI | `msiexec /i "<file>.msi" /qn /norestart` | `msiexec /x {<ProductCode>} /qn /norestart` | `/l*v "<log>"` |
| WiX Burn (an EXE bundling MSIs, like Python's) | `<file>.exe /quiet /norestart` | `<file>.exe /quiet /uninstall`, so the EXE stays in the package | `/log "<log>"` |
| NSIS | `<file>.exe /S`, with `/D=<folder>` last and unquoted to choose the folder | `"<folder>\Uninstall.exe" /S`, which returns early (see [Uninstall scripts](#uninstall-scripts)) | none as standard |
| Inno Setup | `<file>.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /ALLUSERS` | `"<folder>\unins000.exe" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART` | `/LOG="<log>"` |
| InstallShield | `setup.exe /s /v"/qn /norestart"`; an InstallScript project needs a response file instead (record with `/r`, then `/s /f1"<file>.iss"`) | the app's uninstall entry | in `/v"..."`: `/l*v \"<log>\"` |
| Advanced Installer | `<file>.exe /exenoui /qn /norestart` | the app's uninstall entry | |
| InstallAnywhere | `<file>.exe -i silent`, with options in `-f <file>.properties` | the app's uninstall entry | |
| Qt Installer Framework | `<file>.exe --root "<folder>" --accept-licenses --accept-messages --confirm-command install`; the `install` at the end is required, and `--default-answer` can't be used with `--accept-messages` | `"<folder>\<maintenance tool>.exe" --accept-messages --confirm-command purge` (the tool is `maintenancetool.exe` unless the vendor renamed it); it exits a few seconds before its own file is deleted | `InstallationLog.txt` in the install folder |
| Squirrel (some Electron apps' `Setup.exe`) | per user only, and updates itself: look for the vendor's machine-wide MSI | | |

### Detection

- **Check for the exact version the package installs,** so devices with an older version count
  as not installed and get the update.
- **Except for apps that update themselves** (browsers, Zoom and the like, with their updater
  left on): compare versions with **Greater than or equal to** instead. With an exact match, a
  device that has updated fails detection, so Intune runs the old installer again, which fails
  or downgrades the app. Every app here is pinned to one version, so they match exactly.
- **Registry rules: always fill in Value name.** Intune doesn't require it, but if it's blank
  the rule compares against the key's empty default value and never matches. The install
  then shows as failed even though it worked.
- **64-bit apps:** set "Associated with a 32-bit app on 64-bit clients" (rules) and "Run script as
  32-bit process" (custom scripts) to **No**. Otherwise Intune looks under `WOW6432Node` and
  the 32-bit Program Files.
- **32-bit apps:** set "Associated with a 32-bit app on 64-bit clients" to **Yes**, and write the
  registry key path without `WOW6432Node`: Intune then looks in the 32-bit registry. A detection
  script can still run as 64-bit, but then has to look in `${env:ProgramFiles(x86)}`, not the
  64-bit Program Files the template's `Detect.ps1` checks. `tools/Find-UninstallEntry.ps1`
  shows which registry an app registered in.
- **Check that the uninstall entry's key stays the same before writing a registry rule for it.**
  Qt Installer Framework apps register under a new GUID on every install: CHITUBOX 1.3.1 got a
  different key in each test, so a rule with the first key would fail on every other device.
  Detect those apps with a `Detect.ps1` that checks the program's file version.
- **"Failed" right after a successful install usually means detection.** Check the installer's
  own log for a success exit code, then
  `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\AppWorkload.log` for what the
  detection rule checked. Intune runs detection before every install attempt, so after fixing
  the rule a sync is enough (Company Portal → Settings → Sync, or restart the Microsoft Intune
  Management Extension service). Nothing needs reinstalling.

### Uninstall scripts

- **Verify the app is gone before removing anything detection checks** (firewall rules,
  registry keys, marker files). Otherwise a failed uninstall makes detection report "not
  installed", and Intune records success.
- **NSIS uninstallers** (`Uninstall.exe /S`, used by JetBrains and many others) copy themselves
  to `%TEMP%` and return before the uninstall finishes, with a meaningless exit code. Wait for
  the app's files to disappear instead of trusting the exit code.

### Dependencies

- Set **Automatically install** to **Yes** on the dependency. Intune then installs it before
  the app on every device the app targets. It doesn't need its own assignment just for that.
- **Do give the dependency its own Required assignment when it supersedes something** (for
  example Python 3.14 replacing 3.13). Supersedence acts on assigned apps; an explicit
  assignment removes any doubt and shows its status separately.
- Company Portal doesn't offer **Uninstall** for an app that has, or is, a dependency.
- **Prerequisites that are part of Windows** (.NET Framework 4.8 on Windows 10 and 11, WebView2
  on Windows 11) aren't dependencies. Add a **requirement rule** that checks
  for them instead, so a device without them shows the app as Not applicable rather than as a
  failed install. [BoxTools/4](apps/BoxTools/4/#net-framework-48) checks .NET Framework 4.8 this
  way.

### Supersedence and updates

- **Never supersede an app that another app depends on.** Microsoft documents this as a
  conflict ("A depends on B, C supersedes B. A will report a conflict state",
  [supersedence docs](https://learn.microsoft.com/en-us/intune/app-management/deployment/configure-win32-supersedence)).
  Update that app in place instead: edit it, upload the new `.intunewin`, and change the
  commands and detection rule. Devices fail the new detection rule and get the update.
- **Replacing a different product, or a version that installs side by side** (Python 3.13 →
  3.14, PyCharm Community Edition → PyCharm): supersede with **Uninstall previous version =
  Yes**. Intune runs the old app's uninstall command first, so check that command works,
  including its folder path. Then remove the old app's Required assignments, or Intune
  reinstalls it.
- **A new version that installs over the old one:** **Uninstall previous version = No**.
- **Package-only changes** (a fixed script, same product version): bump the revision in
  `app.json` (`2026.2.3` → `2026.2.3-2`) so the CI artifact is distinguishable. Upload it to the
  existing Intune app. Change detection only if devices must reinstall.
- **Shared devices** (labs, testing centers): Intune installs and uninstalls in the background
  whenever a device checks in, including during sessions. Roll out to a few devices first, or
  outside opening hours.

### Updating an app in this repo

**Patch release, same series folder:**
1. Change the version, URLs and hashes in `app.json`.
2. Change the version strings in the app's scripts, `Detect.ps1` and README.
3. Push. CI checks and builds it.
4. Update the existing Intune app in place, as above.

**New series:**
1. Copy the current series folder, for example `apps/Python/3.14` to `apps/Python/3.15`.
2. Update the copy as for a patch release, plus anything tied to the series, such as install
   folders and registry keys.
3. Add it to Intune as a new app.
4. Point dependent apps at it, then supersede the old one (see above and the app's README).

## Building

### Locally

Needs Python 3.9+ and `pip install cryptography olefile`. olefile reads MSIs, so only apps whose
setup file is an MSI need it (and `tools/inspect_installer.py`, on an MSI).

```sh
python3 tools/build.py --list              # apps and versions
python3 tools/build.py PyCharm/2026.2-Python3.15
                                           # -> out/PyCharm/2026.2-Python3.15/Install.intunewin
python3 tools/build.py --all
python3 tools/build.py --check             # validate every app.json, no downloads
```

`build.py` takes app names as `--list` shows them (`Python/3.14`), not file system paths.
Downloads are cached in `.cache/downloads/`, so rebuilding doesn't fetch them again. A hash
mismatch stops the build.

For an app with a `"manual"` download (an installer behind a vendor sign-in), get the file
yourself, put it in `.cache/downloads/` under the name in its `app.json`, and build the app as
above. Without the file, `build.py` says where to get it and stops; `--all` skips such apps.

`tools/intunewin.py` writes the same format as Microsoft's Win32 Content Prep Tool, including,
for an MSI setup file, the MSI's product name and details (`MsiInfo`). When the package is
uploaded, Intune uses them to pre-fill the app's name and publisher, plain `msiexec /i` and
`msiexec /x {product code}` commands, and the product code of an MSI detection rule if you add
one. **Replace those commands with the README's**: they lack its switches and log, and don't
run its scripts. Nothing else in the README (restart behavior, requirements, the detection rule)
comes from the package. To use Microsoft's tool on Windows instead, put the downloaded
installers in a folder with the app's `source\` files and run
`IntuneWinAppUtil.exe -c <folder> -s <setupFile> -o out`.

### With GitHub Actions

On every push that touches `apps/`, `tools/`, `site/`, the Worker (`worker.js`,
`wrangler.jsonc`) or the workflow, `build.yml`:
1. checks every `app.json`, and every `.ps1` in `apps/` and `tools/`, for syntax errors
2. builds the apps whose folders changed, plus the apps that depend on them (`dependsOn`), or
   all of them when the build or test itself changed: `tools/build.py`, `tools/intunewin.py`,
   `tools/msi.py`, `tools/test_app.py` or the workflow's `build` or `test` job. It compares a
   push with the commit before it, and a new branch's first push with `main`, so a pull request
   builds only what it changes. The other tools only help write apps, so changing them builds
   nothing. Apps with a `"manual"` download are never built here (CI can't get their
   installer); step 1 still checks them.
3. tests each of those apps on a Windows runner (below), next to the builds, unless that exact
   package already passed
4. on `main` only: publishes a release for each built app with `"release": true`, then
   rebuilds the [website](#website) and deploys it to GitHub Pages and the Cloudflare Worker

### Windows install tests

For each app it builds, CI's **test** job runs `tools/test_app.py` on a GitHub-hosted Windows
runner, a fresh, throwaway machine with admin rights (free for public repos). It works from the
app's README, so it tests what you paste into Intune:

1. builds the `.intunewin` and unpacks it, like the Intune agent does
2. installs the app it depends on (`dependsOn`) first, and checks that app's detection
3. checks the app's detection rule says **not installed**
4. runs the README's **Install command** as SYSTEM, from 32-bit `cmd.exe` in the package
   folder, as the 32-bit Intune agent does, so `powershell.exe` and `msiexec.exe` start as 32-bit
   and the scripts' 64-bit relaunch is exercised; then checks detection says **installed**
5. runs the **Uninstall command** the same way, and checks detection says **not installed** again

Detection is the README's **Detection rule** table (Registry or MSI rules, evaluated like Intune:
the operator, the comparison type, the 32-bit setting) or the app's `Detect.ps1`, run as SYSTEM.
Exit codes follow Intune's defaults: 0, 1707, 3010 and 1641 succeed, and 1618 (another
installation in progress) is retried. Each command's output and the Intune logs folder (where
the apps write their logs) are uploaded as the `test-logs-<Product>-<Series>` artifact.

Before installing anything, the job fingerprints everything the test uses: the unpacked package
and the one it depends on, the README's **Intune app settings** and **Detection rule** tables,
`Detect.ps1`, `tools/test_app.py`, `tools/intunewin.py` and the test job itself. If a package with
that fingerprint already passed, on `main` or earlier on the same branch, the job skips the test
and its summary links the run where it passed. So a change to `tools/build.py` that leaves the
packages the same rebuilds every app but retests none of them, and an edit to an app's README
outside those two tables doesn't retest it. Runs started by hand (**Run workflow**) always test.

What it can't show, so still pilot on a device:
- **Windows 11:** the runners are Windows Server (2025 for `windows-latest`).
- **Signed-in users:** Active Setup, per-user settings, anything at sign-in.
- **Restarts,** and **Intune itself:** retries over hours, dependencies and supersedence as
  Intune applies them, Company Portal, or an app that updates itself later (Box Tools).

The test doesn't hold up the builds, releases or the website; a failure marks the run and the
commit. To run it on your own test VM: `python tools/test_app.py <app>`, as an admin. It really
installs and uninstalls the app, so only on a machine you can throw away.

To skip the builds for a push, put `[skip build]` in its commit message; the checks and the
website still run. It's for build changes that can't change an existing package, such as
support for a kind of installer no app uses yet. For a pull request, put it in the title too:
GitHub copies the title into the merge commit's message.

The workflow also runs once a day, building nothing, to refresh the website.

To build on demand, open **Actions → Build Intune packages → Run workflow** and enter an app
name (`Python/3.14`), `all`, or `none` to only refresh the website. The button only appears once
the workflow is on the default branch.

Each package becomes an artifact named `<Product>-<version>`, followed by
`_<Product>-<version>` of the app it depends on, if any. For example `Python-3.15.2`, or
`PyCharm-2026.2.3-4_Python-3.15.2` for PyCharm with Python 3.15.2 as its default
interpreter. `python3 tools/build.py --list` shows each app's artifact name.
- it's the whole `out/<Product>/<Series>/` folder: the `.intunewin`, `Detect.ps1` (if any) and
  `Intune settings.txt`
- download it from the run page; GitHub delivers it as a .zip, so extract it, then upload the
  `.intunewin` to Intune
- the run summary lists each package's SHA-256
- artifacts are kept for 14 days

Apps with `"release": true` are also published, on `main`, as a GitHub Release with the same
name (for example `Python-3.15.2`), holding the `.intunewin` and `<release name>.zip`, the same
bundle as the artifact. Releases don't expire and anyone can download them. A release that
already exists keeps its `.intunewin`, so publish a changed package under a new version or
revision. Its `.zip` is rebuilt around that published `.intunewin` on every build on `main`, so
changes to the settings, detection script or logo still reach the download.

### Trying an installer in Windows Sandbox

Windows Sandbox (**Turn Windows features on or off → Windows Sandbox**) is a throwaway Windows
that starts clean and is erased when it closes. It's a quick place to find an installer's
switches before writing an app's README, or to try an app that CI can't build. It has no Intune
agent, so it shows what an installer does, not what Intune does. Notes from packaging CHITUBOX
there:

- **Script it with a `.wsb` file:** map a host folder into the Sandbox and give a
  `<LogonCommand>` that runs a script from it. Have that script write its progress to a log in
  the mapped folder before anything else, so a stall can be seen from the host. The mapped
  folder can attach a moment after sign-in, so wait for the script file to exist before running
  it.
- **MSIs and signed installers can crawl or hang** while Smart App Control checks their
  reputation ([Windows-Sandbox#68](https://github.com/microsoft/Windows-Sandbox/issues/68)).
  Run this in the Sandbox before installing anything:
  ```
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy" /v VerifiedAndReputablePolicyState /t REG_DWORD /d 0 /f
  CiTool.exe --refresh --json
  ```
  Keep `--json`: without it CiTool asks for confirmation, and once that signed the Sandbox out,
  which closes it. Without the fix, the check usually finishes within two minutes if networking
  is on (the default), but with networking off it never finishes.
- **Signing out closes the Sandbox,** and everything in it is lost.
- **If the logon command doesn't run** (most often right after a Sandbox was force-closed),
  close it, wait 20 seconds and start it again. Restarting it over and over without a pause
  fails with a "too many sessions" error from the mapped folder.
- **Uninstallers can exit before they're done:** NSIS ones return early (see
  [Uninstall scripts](#uninstall-scripts)), and Qt Installer Framework's deletes its own file a
  few seconds after it exits. Wait for the folder to go before calling an uninstall failed.

## Website

https://alejandro-usu.github.io/intune-apps/ is generated by `site/build.py` on every
run of `build.yml` on `main`, including the daily one that builds nothing, so a CI build drops
off the site once it expires. Between runs, the page itself hides a build whose expiry time has
passed. (GitHub pauses a public repository's scheduled runs after 60 days without activity; the
workflow's page under **Actions** then offers to turn them back on.)

It opens with one card per app, newest first by when their current
version was committed. Clicking a card shows that app's section and clicking it again hides it;
select several to compare them side by side. The selection is kept in the URL
(`…/intune-apps/#python-3-15,python-3-14`), so a comparison can be bookmarked or shared.
The tab icon is the banner's sun (`site/favicon.svg`; `favicon.png` and `apple-touch-icon.png`
are renders of it). For each app it shows:
- the download, one bundle with the `.intunewin`, `Detect.ps1` (if any) and
  `Intune settings.txt`: the release's `.zip` for apps with `"release": true`, otherwise the
  newest CI build from `main` (GitHub sign-in needed; it expires after 14 days, and the site
  then says how to rebuild it). For an app CI can't build (a `"manual"` download), it says
  where to get the installer and how to build it locally instead.
- the **Intune app settings** table from the app's README; clicking a command selects it for
  Ctrl+C (the page never writes to the clipboard, so ClickFix protections stay quiet)
- the **Detection rule** table from the README, or `Detect.ps1` in full, with download
- the app's `logo.png`

Nothing on the site is written separately, so keep those README tables in their current
format: the `## Intune app settings` and `### Detection rule` headings, each followed by a
two-column table.

To preview it locally (downloads show as unavailable without GitHub's data):

```sh
python3 site/build.py      # -> _site/index.html
```

One-time setup: in the repo's **Settings → Pages**, set **Source** to **GitHub Actions**.

The site is also at https://alejandro-usu.dev/intune-apps/, served by a Cloudflare Worker
(`worker.js`, `wrangler.jsonc`) from the copy of `_site/` uploaded with it. The Worker also
redirects the path from before the repo was renamed, `/claude-intune-apps/`, to the same page
there. The `site` job deploys it right after GitHub Pages, on every run on `main` including the
daily one, so both stay the same. It skips that step, and says so in the run's summary, until the
repo has two **Actions secrets** (**Settings → Secrets and variables → Actions → New repository
secret**):
- `CLOUDFLARE_API_TOKEN`: a token from the Cloudflare dashboard's **Account API tokens** page
  (**Create Token**, then **Edit Cloudflare Workers** under **Permission policies**), limited to
  your account and the `alejandro-usu.dev` zone
- `CLOUDFLARE_ACCOUNT_ID`: **Workers & Pages → Account Details → Account ID** in the dashboard

To deploy by hand instead, build `_site/` with GitHub's data as the `site` job does, then run
`npx wrangler deploy`.

## App logos

Every app has two logo files in its folder, both 256×256 PNGs:

- **`logo.png`**, with a transparent background, for the website (which is dark).
- **`logo-intune.png`**, the same logo on a full-bleed square colored from the logo itself, for
  the Intune app's **Logo** (**App information → Select image**). Company Portal draws a light
  gray tile behind every app icon, and transparent pixels let it show through, so a transparent
  logo sits in a gray square; a fully colored square covers it. `tools/intune_logo.py` makes it
  from `logo.png`: the background is a deep radial gradient of the darkest of the logo's main
  saturated colors (Python's blue becomes navy, PyCharm's green a deep teal), with a soft halo
  behind the logo. It's in each download bundle as `Intune logo.png`, and on the website as
  **Intune logo**.

`tools/build.py --check` fails if an app is missing either one.

### Finding a logo (instructions for an AI agent)

Work through these sources in order and stop at the first that gives the real, current logo.
They're ordered by how reliably they give the vendor's own artwork.

1. **The app's own files.** The icon ships with the app, so it's the exact current logo, and
   using it to label that app is what it's for.
   - Look for image files in what the package installs or downloads. For example, PyCharm's
     build has `bin\pycharm.svg` and `bin\pycharm.ico` (in the `pycharm-<version>.win.zip`
     download, or open the `.exe` installer with 7-Zip).
   - Otherwise take the icon from the main program: `pip install icoextract pillow`, then
     `icoextract <app>.exe app.ico`.
2. **The vendor's brand or press page**, on the vendor's own domain. Search for
   "<vendor> brand assets" or "<product> logo press kit", and download the SVG or the largest
   PNG straight from that site.
3. **Wikimedia Commons** for the official mark only, after reading the file page's license and
   trademark notes. **Simple Icons** (simpleicons.org, CC0) has single-color SVGs if a
   monochrome mark is enough.

Don't use image-search results, logo aggregator sites, favicon scrapers or AI-generated
look-alikes. They're often outdated, low-resolution, altered or unlicensed.

Then make the 256×256 PNG with Pillow. For an SVG, render it first: `pip install cairosvg` and
`cairosvg.svg2png(url="logo.svg", write_to="big.png", output_width=512)`, or, if cairo isn't
installed, load it into Chromium with Playwright as a `data:image/svg+xml;base64,...` image at
256×256 and take an element screenshot with `omit_background=True` (that gives the finished PNG
directly). This repo's logos were made that way.

```python
from PIL import Image

im = Image.open("big.png")              # a PNG, or an .ico from step 1
if im.format == "ICO":
    im.size = max(im.info["sizes"])     # the largest icon in the file
im = im.convert("RGBA")
im.thumbnail((256, 256), Image.LANCZOS)
logo = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
logo.paste(im, ((256 - im.width) // 2, (256 - im.height) // 2), im)
logo.save("apps/<Product>/<Series>/logo.png")
```

Then make the Intune version from it (needs Pillow):

```sh
python3 tools/intune_logo.py apps/<Product>/<Series>/logo.png    # -> logo-intune.png
```

Before committing, open both PNGs and look at them:
- it's this product's current logo (for example PyCharm's, not PyCharm Community Edition's or
  an older design)
- it's sharp at 256×256, with a transparent background
- it reads on both the website's dark background and Company Portal's light one

Logos are the vendors' trademarks. Resize them, but don't recolor or edit them. Add a line to
the app's README saying where the logo came from, for example
`Logo: bin\pycharm.svg from pycharm-2026.2.3.win.zip, retrieved 2026-10-30.`
