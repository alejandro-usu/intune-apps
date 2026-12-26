# AGENTS.md

Instructions for AI coding agents working in this repo. [README.md](README.md) is the full
reference; the sections linked below explain each rule.

## What this repo is

Intune Win32 app packages. Each app is a folder `apps/<Product>/<Series>/` with:
- `app.json`: its installers, pinned by URL and SHA-256 (or, for an installer behind a vendor
  sign-in, by where to get it and SHA-256: a `"manual"` download)
- `README.md`: the Intune settings a person pastes into Intune, and why
- `logo.png` and `logo-intune.png`: the app's logo, for the website and for Intune
- `source/` (optional): scripts packaged with the installers
- `Detect.ps1` (optional): a custom detection script

`tools/build.py` downloads the installers, checks their hashes and builds the `.intunewin`. CI
(`.github/workflows/build.yml`) builds each changed app, installs, detects and uninstalls it on a
Windows runner, and publishes releases and the website from the READMEs. A person uploads the
package to Intune and pilots it; nothing in this repo talks to Intune.

## Rules

- **Never commit installers or packages** (`.exe`, `.msi`, `.intunewin`, `out/`, `.cache/`).
  Builds download them.
- **Treat downloaded installers as untrusted.** Don't run them on your own machine.
  `tools/inspect_installer.py` reads them without running them. CI's Windows test runs them on
  a throwaway VM; run `tools/test_app.py` yourself only on a VM you can throw away.
- **Pin every download by SHA-256** from the vendor's published checksum, or, when there is
  none, confirm it against an independent source such as the app's winget manifest. Say which
  in the app's README.
- **Set `"release": true` only when the installer's license allows redistribution.** It
  publishes the package as a public GitHub Release. If you can't confirm that, leave it off and
  say so (Box Tools and PyCharm are off).
- **An installer with no public URL** (behind a vendor's customer sign-in) is a `"manual"`
  download: `{"manual": "where to get it", "file": "<name>", "sha256": "..."}`. A person puts it
  in `.cache/downloads/` and builds the app locally; CI checks the app but can't build or test
  it, and it can't have `"release": true`. With no vendor checksum, check the file's Authenticode
  signature and say so ([NetSupportSchoolStudent/14-Ephraim](apps/NetSupportSchoolStudent/14-Ephraim/)).
- **License keys and serial numbers never go in the repo.** Put placeholders such as
  `"<SERIAL>"` in the README's command, have the script refuse them, and tell the person to
  fill them in in Intune.
- **Keep the README tables machine-readable.** `tools/build.py`, `tools/test_app.py` and
  `site/build.py` parse the `## Intune app settings` and `### Detection rule` sections: each
  heading followed by a two-column table, commands in backticks, and row names as the existing
  READMEs have them ([the template](apps/_template/README.md) for settings,
  [Python/3.15](apps/Python/3.15/README.md) for a registry detection rule).
- **Don't hand-edit generated files:** `logo-intune.png` (`tools/intune_logo.py`),
  `apps/PythonPackages/*/source/requirements.txt` (`tools/pin_wheels.py`), `out/`, `_site/`.
- **Nothing tenant-specific** (tenant or group IDs, device or group names, credentials): the
  repo is public.
- **Say when a change makes devices reinstall or re-evaluate an app,** such as a new detection
  rule on an app that's already in Intune.

## Intune lessons

From pilots and failures; [Intune conventions](README.md#intune-conventions) has the reasons.
- **Commands:** literal paths, no environment variables (Intune doesn't expand them in the
  uninstall command). Logs go to `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\`.
  MSIs: `/qn /norestart /l*v "<log>"`. Scripts:
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install.ps1`. Keep the template's
  64-bit relaunch header in every script, and don't put `Sysnative` in the command.
- **Detection:** the exact version, except for apps that update themselves, which use
  **Greater than or equal to** on a value every release rewrites, never an MSI product code
  (see [BoxTools/4](apps/BoxTools/4/README.md)). Always fill in **Value name** on registry
  rules. For 64-bit apps, both 32-bit settings are **No**.
- **Uninstall scripts** confirm the app is gone before removing anything detection checks.
- **Scripts that run installers** exit with msiexec's 1618 unchanged, so Intune retries. For an
  installer that leaves a program running, wait with `-PassThru` and `WaitForExit()`:
  `Start-Process -Wait` also waits for that program.
- **Windows components** (.NET Framework 4.8, WebView2) get a requirement rule, not a
  dependency.
- **Never supersede an app another app depends on;** update it in place.
- **MSI packages:** Intune pre-fills its own `msiexec` commands on upload. Tell the person to
  replace them with the README's.

## Adding or updating an app

Follow [Adding an app](README.md#adding-an-app) and
[Updating an app in this repo](README.md#updating-an-app-in-this-repo). In short:
1. `python3 tools/store_check.py "<name>"`. If the Microsoft Store has a listing that installs
   the way it's needed, recommend that instead of a package.
2. Start from the closest existing app or `apps/_template`: [Python/3.15](apps/Python/3.15/)
   (an EXE, no scripts), [BoxTools/4](apps/BoxTools/4/) (an MSI that updates itself),
   [PyCharm/2026.2-Python3.15](apps/PyCharm/2026.2-Python3.15/) (scripts and a dependency),
   [NetSupportSchoolStudent/14-Ephraim](apps/NetSupportSchoolStudent/14-Ephraim/) (an MSI behind
   a sign-in, licensed from the install command, detected by script).
3. `python3 tools/inspect_installer.py <URL, file or Product/Series>` prints the SHA-256, the
   installer type and suggested commands.
4. Write the README like the existing ones: where each file came from (URL, hash source, date
   checked), the settings and detection tables, what the install does, and how to update,
   uninstall and troubleshoot it.
5. A change to the package alone (a fixed script, same installer) bumps the revision in
   `app.json` (`4.32.0.1324` → `4.32.0.1324-2`), and the README says what changed.
6. Every app needs a logo: make `logo.png` by following
   [Finding a logo](README.md#finding-a-logo-instructions-for-an-ai-agent), then
   `logo-intune.png` from it with `tools/intune_logo.py`. `tools/build.py --check` fails
   without them.

## Checking your work

- With Python 3.9+ and `pip install cryptography olefile`: `python3 tools/build.py --check`
  (every manifest, no downloads), then `python3 tools/build.py <Product>/<Series>` (downloads,
  checks hashes, builds and verifies the package). A `"manual"` app builds only with its file in
  `.cache/downloads/`; `--all` skips it otherwise.
- Work on a branch and open a pull request. CI's `check`, `build (<app>)` and `test (<app>)`
  jobs must pass. When `test` fails, its `test-logs-<Product>-<Series>` artifact has each
  command's output and the apps' own logs.
- Changes to `tools/build.py`, `tools/intunewin.py`, `tools/msi.py`, `tools/test_app.py` or the
  workflow's build or test job rebuild every app, but the Windows test only reruns for packages
  whose fingerprint changed (what it installs, the README's settings and detection tables,
  `Detect.ps1`, the test itself). Put `[skip build]` in the commit message and PR title for
  changes that can't affect a package.
- Commit messages: a short summary, prefixed with the app or area when it helps, for example
  `Box Tools: uninstall copes with a self-update in progress (revision 2)`.
- Finish by telling the person what to change in Intune and what to pilot on one device. CI
  can't test Windows 11, signed-in users, restarts or Intune itself.
