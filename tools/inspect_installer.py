#!/usr/bin/env python3
"""Name an installer's type and suggest its Intune commands, for writing a new app's README.

Give it an app (its path under apps/, whose downloads it fetches and hash-checks as build.py does),
an installer file, or an https URL (downloaded to .cache/inspect/). For each installer it prints:
  - its type: MSI, MSIX, or for an EXE, the tool that built it (WiX Burn, NSIS, Inno Setup,
    InstallShield, Advanced Installer, InstallAnywhere, Qt Installer Framework or Squirrel), from
    markers in the file.
    It only reads the file; it never runs it.
  - its SHA-256, and the product name and version the file carries. Those aren't always the
    release's (Notepad++ 8.9.9.1 calls itself 8.991), so take the version from the vendor.
  - "Install command" and "Uninstall command" rows for the README's "Intune app settings" table,
    with the type's silent switches and a log in the Intune logs folder
  - for an MSI (needs olefile): its product code, version and platform, and a "Detection rule"
    table

The rows are a starting point. Try them on a test device, and run tools/Find-UninstallEntry.ps1
there for the uninstaller's path and the registry details. See "Silent install switches" in the
repo README.

Usage:
    python3 tools/inspect_installer.py Python/3.15                     an app's downloads
    python3 tools/inspect_installer.py setup.exe --log-name Zoom-6.5.1  a file
    python3 tools/inspect_installer.py https://vendor.example.com/app-1.2.msi
"""
import argparse
import json
import os
import shutil
import struct
import sys
import urllib.parse
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build  # noqa: E402

LOGS = r"C:\ProgramData\Microsoft\IntuneManagementExtension\Logs"
INSPECT_CACHE = os.path.join(build.REPO, ".cache", "inspect")
INSTALLER_EXTENSIONS = (".exe", ".msi", ".msix", ".msixbundle", ".appx", ".appxbundle")
OLE_MAGIC = bytes.fromhex("D0CF11E0A1B11AE1")
PAYLOAD_SCAN = 4 * 1024 * 1024  # how far past the program itself to look for markers
UNINSTALLER = "<uninstaller from Find-UninstallEntry.ps1>"
# Squirrel's own markers; any one alone also turns up in apps that merely mention Squirrel.
SQUIRREL = (b"SquirrelTemp", b"squirrel-install", b"squirrel-updated", b"squirrel-firstrun")
# Qt Installer Framework's installerbase: both, since apps built with Qt can mention the framework.
QT_IFW = (b"Qt Installer Framework", b"QInstaller")


def pe_sections(data):
    """(section names, offset where the program's sections end) for a Windows program, else (None, 0).
    Installers append their payload after that offset."""
    if data[:2] != b"MZ" or len(data) < 0x40:
        return None, 0
    offset = struct.unpack_from("<I", data, 0x3C)[0]
    if data[offset:offset + 4] != b"PE\0\0" or len(data) < offset + 24:
        return None, 0
    count, = struct.unpack_from("<H", data, offset + 6)
    optional_size, = struct.unpack_from("<H", data, offset + 20)
    table = offset + 24 + optional_size
    names, end = [], 0
    for i in range(count):
        entry = data[table + 40 * i: table + 40 * (i + 1)]
        if len(entry) < 40:
            break
        names.append(entry[:8].rstrip(b"\0").decode("latin-1"))
        raw_size, raw_offset = struct.unpack_from("<II", entry, 16)
        end = max(end, raw_offset + raw_size)
    return names, end


def read_head(path):
    """What identifies the file: a program plus the start of its payload, or the first 4 MB."""
    with open(path, "rb") as f:
        head = f.read(PAYLOAD_SCAN)
        sections, end = pe_sections(head)
        if sections is not None and end + PAYLOAD_SCAN > len(head):
            head += f.read(end + PAYLOAD_SCAN - len(head))
    return head


def identify(path, head):
    """The installer type. Markers and their order follow jasonulbright/app-packager-desktop's
    InstallerSignatureScanner (MIT)."""
    if head[:8] == OLE_MAGIC:
        return "MSI"
    sections, _ = pe_sections(head)
    if sections is None:
        if zipfile.is_zipfile(path):
            with zipfile.ZipFile(path) as z:
                names = set(z.namelist())
            if names & {"AppxManifest.xml", "AppxMetadata/AppxBundleManifest.xml"}:
                return "MSIX"
            return "ZIP"
        return "unknown"
    if ".wixburn" in sections or b"WixBundleManifest" in head:
        return "WiX Burn"
    if b"NullsoftInst" in head or b"Nullsoft.NSIS" in head:
        return "NSIS"
    if all(marker in head for marker in QT_IFW):
        return "Qt Installer Framework"
    for marker, kind in ((b"Inno Setup", "Inno Setup"), (b"InstallShield", "InstallShield"),
                         (b"Advanced Installer", "Advanced Installer"), (b"InstallAnywhere", "InstallAnywhere")):
        if marker in head:
            return kind
    if sum(marker in head for marker in SQUIRREL) >= 2:
        return "Squirrel"
    return "EXE of an unrecognized type"


def version_string(image, key):
    """A value from a program's version resource (UTF-16 key, padding, UTF-16 value), or ''."""
    pattern = (key + "\0").encode("utf-16-le")
    i = image.rfind(pattern)
    if i < 0:
        return ""
    start = i + len(pattern)
    while image[start:start + 2] == b"\0\0":
        start += 2
    end = start
    while end < len(image) - 1 and image[end:end + 2] != b"\0\0":
        end += 2
    return image[start:end].decode("utf-16-le", "replace").strip()


def code(text):
    return f"`{text}`"


def suggestions(kind, file, log, msi=None):
    """(Intune app settings rows, detection rule rows, notes) for an installer of this type. Row values
    are markdown, as in the README's tables."""
    install_log, uninstall_log = f"{LOGS}\\{log}-Install.log", f"{LOGS}\\{log}-Uninstall.log"
    from_entry = f"{code(UNINSTALLER)} with its silent switch"
    if kind == "MSI":
        product_code = msi["product_code"] if msi else "{<ProductCode>}"
        version = msi["product_version"] if msi else "<ProductVersion>"
        rows = [("Install command", code(f'msiexec /i "{file}" /qn /norestart /l*v "{install_log}"')),
                ("Uninstall command", code(f'msiexec /x {product_code} /qn /norestart /l*v "{uninstall_log}"'))]
        rule = [("Rule type", "MSI"), ("MSI product code", code(product_code)), ("MSI product version check", "Yes"),
                ("Operator", "Equals"), ("Value", code(version))]
        notes = []
        if msi and not msi["machine_install"]:
            notes.append("It installs per user by default. Add ALLUSERS=1 to the install command if the MSI "
                         "supports a per-machine install; otherwise set the app's install behavior to User.")
        if msi and msi["platform"] == "x86":
            notes.append("A 32-bit MSI: see 32-bit apps under Detection in the repo README.")
        return rows, rule, notes
    if kind == "WiX Burn":
        return ([("Install command", code(f'{file} /quiet /norestart /log "{install_log}"')),
                 ("Uninstall command", code(f'{file} /quiet /uninstall /log "{uninstall_log}"'))], [],
                ["The uninstall command runs the same bundle, so it stays in the package (as in the Python apps).",
                 "Bundles often take options of their own, such as Python's InstallAllUsers=1: check the vendor's docs."])
    if kind == "NSIS":
        return ([("Install command", code(f"{file} /S")), ("Uninstall command", code(f'"{UNINSTALLER}" /S'))], [],
                ["To choose the install folder, add /D=<folder> last, unquoted even if it has spaces.",
                 "The NSIS uninstaller returns before it finishes, with a meaningless exit code. Uninstall with a "
                 "script that waits for the files to go: see Uninstall scripts in the repo README, and the PyCharm apps."])
    if kind == "Inno Setup":
        return ([("Install command", code(f'{file} /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /ALLUSERS /LOG="{install_log}"')),
                 ("Uninstall command", code(f'"{UNINSTALLER}" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG="{uninstall_log}"'))],
                [], ["/ALLUSERS picks the all-users install when the installer also offers a per-user one; "
                     "otherwise it has no effect.",
                     "The uninstaller is usually unins000.exe in the app's folder."])
    if kind == "InstallShield":
        return ([("Install command", code(f'{file} /s /v"/qn /norestart /l*v \\"{install_log}\\""')),
                 ("Uninstall command", from_entry)], [],
                ["Those switches are for Basic MSI and InstallScript MSI projects. A pure InstallScript "
                 "project needs a response file: record one with /r on a test device, then install with "
                 '/s /f1"<file>.iss".'])
    if kind == "Advanced Installer":
        return ([("Install command", code(f"{file} /exenoui /qn /norestart")), ("Uninstall command", from_entry)], [], [])
    if kind == "InstallAnywhere":
        return ([("Install command", code(f"{file} -i silent")), ("Uninstall command", from_entry)], [],
                ["Options such as the install folder go in an installer.properties file (-f <file>)."])
    if kind == "Qt Installer Framework":
        return ([("Install command", code(f'{file} --root "C:\\Program Files\\<App>" --accept-licenses '
                                          '--accept-messages --confirm-command install')),
                 ("Uninstall command", code('"C:\\Program Files\\<App>\\maintenancetool.exe" --accept-messages '
                                            '--confirm-command purge'))], [],
                ["The command (install or purge) is required: with options alone it exits with 1. Don't add "
                 "--default-answer: it can't be used with --accept-messages.",
                 "The uninstaller is the maintenance tool in the install folder, maintenancetool.exe unless the "
                 "vendor renamed it (CHITUBOX's is Uninstall.exe). It deletes its own file a few seconds after "
                 "it exits.",
                 "Its uninstall entry's key is a new GUID on every install, so detect it with a Detect.ps1 on "
                 "the program's file version, not a registry rule. It logs to InstallationLog.txt in the "
                 "install folder."])
    if kind == "Squirrel":
        return [], [], ["Squirrel installs per user into %LocalAppData% and updates itself, so it doesn't suit "
                        "an Intune app installed as System. Look for the vendor's machine-wide MSI."]
    if kind == "MSIX":
        return [], [], ["Add it to Intune as a line-of-business app (MSIX), not as a Win32 app."]
    if kind == "ZIP":
        return [], [], ["A ZIP archive, not an installer: an app that ships as one needs an Install.ps1 that unpacks it."]
    return [], [], [f"Not recognized. On a test device, try {file} /?, or open it with 7-Zip to see what's inside."]


def table_rows(rows):
    return [f"| {key} | {value} |" for key, value in rows]


def report(path, name, log, url=None):
    head = read_head(path)
    kind = identify(path, head)
    digest = build.sha256(path)
    print(f"\n== {name}")
    print(f"Type:       {kind}")
    print(f"SHA-256:    {digest}")
    print(f"Size:       {os.path.getsize(path):,} bytes")
    sections, end = pe_sections(head)
    if sections:
        product, version, company = (version_string(head[:end], key)
                                     for key in ("ProductName", "ProductVersion", "CompanyName"))
        if product or version:
            print(f"File says:  {product} {version}".rstrip() + (f" ({company})" if company else ""))
    msi = None
    if kind == "MSI":
        try:
            import msi as msi_reader
            msi = msi_reader.product_details(path)
        except ImportError as e:
            if e.name != "olefile":
                raise
            print("MSI:        pip install olefile to read its product code and version")
        except ValueError as e:
            print(f"MSI:        not readable: {e}")
        if msi:
            scope = "per machine" if msi["machine_install"] else "per user"
            print(f"MSI:        {msi['product_name']} {msi['product_version']} by {msi['publisher']}, "
                  f"{msi['platform'] or 'platform not stated'}, installs {scope} (ALLUSERS={msi['all_users'] or 'unset'})")
    if url:
        print("For app.json, once the SHA-256 matches the vendor's published checksum:")
        print("    " + json.dumps({"url": url, "sha256": digest}))

    rows, rule, notes = suggestions(kind, name, log, msi)
    if rows:
        print("\nIntune app settings rows:")
        print("\n".join(table_rows(rows)))
    if rule:
        print("\n### Detection rule\n\n| Field | Value |\n|---|---|")
        print("\n".join(table_rows(rule)))
    for note in notes:
        print(f"- {note}")


def download(url):
    """Download to .cache/inspect/ (git-ignored) and return (path, file name)."""
    name = os.path.basename(urllib.parse.urlparse(url).path) or "download"
    os.makedirs(INSPECT_CACHE, exist_ok=True)
    path = os.path.join(INSPECT_CACHE, name)
    print(f"downloading {url}")
    with build.open_url(url) as response, open(path + ".part", "wb") as f:
        shutil.copyfileobj(response, f, build.CHUNK)
    os.replace(path + ".part", path)
    return path, name


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("targets", nargs="+", metavar="app|file|url", help="an app (Product/Series), a file, or an https URL")
    parser.add_argument("--log-name", help='start of the log file names, e.g. "Zoom-6.5.1" (default: <Product>-<version> '
                                           "for an app, else <App>-<version>)")
    args = parser.parse_args()
    known = build.app_names()
    for target in args.targets:
        if target in known:
            manifest = build.load_manifest(target)
            downloads = manifest.get("downloads", [])
            installers = [dl for dl in downloads if build.download_name(dl).lower().endswith(INSTALLER_EXTENSIONS)]
            if len(installers) < len(downloads):
                print(f"{target}: skipping {len(downloads) - len(installers)} downloads that aren't installers")
            if not installers:
                print(f"{target}: none of its downloads is an installer")
            log = args.log_name or f"{target.split('/')[0]}-{manifest['version']}"
            for dl in installers:
                report(build.fetch(dl), build.download_name(dl), log)
        elif target.startswith("https://"):
            report(*download(target), args.log_name or "<App>-<version>", url=target)
        elif os.path.isfile(target):
            report(target, os.path.basename(target), args.log_name or "<App>-<version>")
        else:
            sys.exit(f"'{target}' isn't an app ({', '.join(known)}), a file, or an https URL")


if __name__ == "__main__":
    main()
