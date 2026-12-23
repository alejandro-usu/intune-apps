<#
.SYNOPSIS
    Intune Win32 install script for ARC Check-in Account 1.0.2.

.DESCRIPTION
    Runs as SYSTEM. Sets up a check-in PC for Innosoft Fusion, whose client is a per-user
    ClickOnce app:
      1. Creates (or resets) the standard local account ArcCheckin with a new random password
         that nobody sees, and makes sure it isn't an administrator.
      2. Turns on automatic sign-in as ArcCheckin, with the password stored only as the LSA
         secret DefaultPassword (as Sysinternals Autologon does), never in the registry.
      3. Trusts InnoSoft's code signing certificate for ClickOnce (Trusted Publishers), so
         Fusion installs without a security prompt.
      4. In ArcCheckin's own registry (creating its profile first if it has never signed in):
         - a Run entry that opens Fusion from InnoSoft's ClickOnce link at sign-in, which the
           first time installs it. (Started from a scheduled task instead, ClickOnce's
           launcher exits without doing anything.)
         - policies that remove Lock and Sign out for ArcCheckin: nobody knows its password, so
           once locked or signed out it only comes back with a restart.
      5. Leaves a repair task (see -Repair) for 24 hours.
    A restart puts it into effect.

    Running it again (Intune reinstall) gives ArcCheckin a new password and keeps its profile,
    so Fusion isn't downloaded again.

    -Repair is what the repair task runs, from a copy of this script in
    C:\Program Files\USU\ARC Check-in Account. When Windows setup (OOBE) finishes, it turns
    automatic sign-in off and empties the stored password, whoever set them. So when Intune
    installs this app during Autopilot's Enrollment Status Page, setup undoes step 2 a few
    minutes later. Setup can also restart the PC first, and then sign ArcCheckin in for its
    last minute, so ArcCheckin having signed in doesn't mean setup is done. The task therefore
    runs every 5 minutes for 24 hours after the install, and at startup. Each time:
      - In the first 5 minutes after the PC starts: nothing yet. Winlogon signs someone in
        (ArcCheckin, or setup's defaultuser0) in that time.
      - Windows setup running (a defaultuser0 session): wait for it to finish.
      - Automatic sign-in turned off: set steps 1 and 2 up again.
      - Nobody signed in, and ArcCheckin hasn't signed in since automatic sign-in was last set
        up (by this repair, or by an install at the sign-in screen): restart the PC so
        ArcCheckin signs in, at most twice per install. Winlogon signs in automatically only
        at startup, not after a sign-out.
      - After the 24 hours: the task removes itself.

    Logs: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\ArcCheckinAccount-Install.log
          C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\ArcCheckinAccount-Repair.log
#>
param([switch]$Repair)
$ErrorActionPreference = 'Stop'

# The Intune Management Extension can start a 32-bit PowerShell. Relaunch as 64-bit so that
# Program Files and HKLM are not redirected to their WOW64 copies.
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $powershell64 = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    $forward = @(); if ($Repair) { $forward += '-Repair' }
    & $powershell64 -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @forward
    exit $LASTEXITCODE
}

$AppLogName = 'ArcCheckinAccount'
$Version = '1.0.2'
$LogDir = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null

$UserName = 'ArcCheckin'
$FullName = 'ARC Check-in'
$Description = 'Signs in automatically and opens Innosoft Fusion'  # at most 48 characters
$FusionUrl = 'https://utahclick.innosoftfusion.com/FusionClient.Application'
$CertFile = Join-Path $PSScriptRoot 'InnoSoft-Canada-Inc-2027.cer'
$CertThumbprint = 'CA37E578BA36E0DFEDC0018FA76986431803E141'
$RunValueName = 'Innosoft Fusion'
$RunCommand = "$env:SystemRoot\System32\rundll32.exe dfshim.dll,ShOpenVerbApplication $FusionUrl"  # no spaces in the path, so no quotes
$StateKey = 'HKLM:\SOFTWARE\USU\ARC Check-in Account'
$Winlogon = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
# The repair task and its copy of this script. Under Program Files, so only admins can change
# what the SYSTEM task runs.
$RepairDir = Join-Path $env:ProgramFiles 'USU\ARC Check-in Account'
$RepairScript = Join-Path $RepairDir 'Install.ps1'
$TaskPath = '\USU\'
$TaskName = 'ARC Check-in Account - repair auto sign-in'
$MaxRepairRestarts = 2
$SetupUserName = 'defaultuser0'  # the account Windows setup (OOBE) runs as
$RepairWindow = New-TimeSpan -Hours 24   # how long the repair task keeps checking after an install
$BootSettle = New-TimeSpan -Minutes 5    # after startup, Winlogon signs someone in first
$TimeFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'" # InstalledAt, in UTC: setup can change the time zone

# LSA private data ("secrets"): the same store Winlogon reads DefaultPassword from.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class ArcLsaSecret {
    [StructLayout(LayoutKind.Sequential)] struct LSA_UNICODE_STRING { public ushort Length; public ushort MaximumLength; public IntPtr Buffer; }
    [StructLayout(LayoutKind.Sequential)] struct LSA_OBJECT_ATTRIBUTES { public int Length; public IntPtr RootDirectory; public IntPtr ObjectName; public uint Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService; }
    [DllImport("advapi32.dll")] static extern uint LsaOpenPolicy(IntPtr SystemName, ref LSA_OBJECT_ATTRIBUTES ObjectAttributes, uint DesiredAccess, out IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] static extern uint LsaStorePrivateData(IntPtr PolicyHandle, ref LSA_UNICODE_STRING KeyName, IntPtr PrivateData);
    [DllImport("advapi32.dll")] static extern uint LsaRetrievePrivateData(IntPtr PolicyHandle, ref LSA_UNICODE_STRING KeyName, out IntPtr PrivateData);
    [DllImport("advapi32.dll")] static extern uint LsaFreeMemory(IntPtr Buffer);
    [DllImport("advapi32.dll")] static extern uint LsaClose(IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] static extern int LsaNtStatusToWinError(uint status);
    static LSA_UNICODE_STRING Make(string s) {
        var u = new LSA_UNICODE_STRING();
        u.Buffer = Marshal.StringToHGlobalUni(s); u.Length = (ushort)(s.Length * 2); u.MaximumLength = (ushort)(s.Length * 2 + 2);
        return u;
    }
    static IntPtr Open(uint access) {
        var attrs = new LSA_OBJECT_ATTRIBUTES(); IntPtr policy;
        uint st = LsaOpenPolicy(IntPtr.Zero, ref attrs, access, out policy);
        if (st != 0) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(st));
        return policy;
    }
    // True when the secret exists and holds a value. The value itself is never returned.
    public static bool HasValue(string key) {
        IntPtr policy = Open(0x00000004); // POLICY_GET_PRIVATE_INFORMATION
        var k = Make(key); IntPtr data;
        try {
            if (LsaRetrievePrivateData(policy, ref k, out data) != 0) return false;
            bool has = false;
            if (data != IntPtr.Zero) {
                var v = (LSA_UNICODE_STRING)Marshal.PtrToStructure(data, typeof(LSA_UNICODE_STRING));
                has = v.Length > 0;
                LsaFreeMemory(data);
            }
            return has;
        } finally { LsaClose(policy); Marshal.FreeHGlobal(k.Buffer); }
    }
    // value == null deletes the secret.
    public static void Store(string key, string value) {
        IntPtr policy = Open(0x00000020); // POLICY_CREATE_SECRET
        var k = Make(key); IntPtr data = IntPtr.Zero; var v = new LSA_UNICODE_STRING();
        try {
            if (value != null) { v = Make(value); data = Marshal.AllocHGlobal(Marshal.SizeOf(v)); Marshal.StructureToPtr(v, data, false); }
            uint st = LsaStorePrivateData(policy, ref k, data);
            if (st != 0) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(st));
        } finally {
            LsaClose(policy); Marshal.FreeHGlobal(k.Buffer);
            if (value != null) { Marshal.ZeroFreeGlobalAllocUnicode(v.Buffer); Marshal.FreeHGlobal(data); }
        }
    }
}
public static class ArcProfile {
    // Creates a user's profile (from the Default profile) before their first sign-in.
    [DllImport("userenv.dll", CharSet = CharSet.Unicode)]
    public static extern int CreateProfile(string pszUserSid, string pszUserName, System.Text.StringBuilder pszProfilePath, uint cchProfilePath);
}
public static class ArcSessions {
    [StructLayout(LayoutKind.Sequential)] struct WTS_SESSION_INFO { public int SessionId; public IntPtr WinStationName; public int State; }
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool WTSEnumerateSessions(IntPtr hServer, int Reserved, int Version, out IntPtr ppSessionInfo, out int pCount);
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool WTSQuerySessionInformation(IntPtr hServer, int SessionId, int WTSInfoClass, out IntPtr ppBuffer, out int pBytesReturned);
    [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr pMemory);
    // The user names of all sessions someone is signed in to, active or disconnected.
    public static string[] UserNames() {
        var names = new List<string>(); IntPtr info; int count;
        if (!WTSEnumerateSessions(IntPtr.Zero, 0, 1, out info, out count)) throw new System.ComponentModel.Win32Exception();
        try {
            int size = Marshal.SizeOf(typeof(WTS_SESSION_INFO));
            for (int i = 0; i < count; i++) {
                var s = (WTS_SESSION_INFO)Marshal.PtrToStructure(new IntPtr(info.ToInt64() + (long)i * size), typeof(WTS_SESSION_INFO));
                IntPtr buffer; int bytes;
                if (WTSQuerySessionInformation(IntPtr.Zero, s.SessionId, 5, out buffer, out bytes)) { // 5 = WTSUserName
                    string name = Marshal.PtrToStringUni(buffer); WTSFreeMemory(buffer);
                    if (!String.IsNullOrEmpty(name)) names.Add(name);
                }
            }
        } finally { WTSFreeMemory(info); }
        return names.ToArray();
    }
}
'@

function New-RandomPassword {
    # 32 characters from a cryptographic RNG, with every character class Windows' complexity
    # rule counts. Nobody needs to know it: Winlogon reads it from the LSA secret.
    $sets = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!#%+-=?@^_~'
    $all = -join $sets
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] 4
    $pick = {
        param([string]$from)
        $rng.GetBytes($bytes)
        $from[[BitConverter]::ToUInt32($bytes, 0) % $from.Length]
    }
    do {
        $chars = 1..32 | ForEach-Object { & $pick $all }
        $password = -join $chars
        $complete = ($sets | Where-Object { $set = $_; -not ($chars | Where-Object { $set.Contains([string]$_) }) }).Count -eq 0
    } until ($complete)
    $rng.Dispose()
    return $password
}

function Test-GroupMember([string]$GroupSid, [string]$MemberSid) {
    # Through ADSI rather than Get-LocalGroupMember, which fails on Entra-joined devices when a
    # group holds Entra SIDs it can't resolve.
    $groupName = ([Security.Principal.SecurityIdentifier]$GroupSid).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
    $group = [ADSI]"WinNT://$env:COMPUTERNAME/$groupName,group"
    foreach ($member in @($group.Invoke('Members'))) {
        $sidBytes = $member.GetType().InvokeMember('objectSid', 'GetProperty', $null, $member, $null)
        if ((New-Object Security.Principal.SecurityIdentifier($sidBytes, 0)).Value -eq $MemberSid) { return $true }
    }
    return $false
}

# Steps 1 and 2: the account with a new random password, and automatic sign-in with that
# password in the LSA secret only. Returns the account's SID; messages go to the host (and
# so to the install transcript).
function Set-AccountAndAutoSignIn {
    $password = New-RandomPassword
    $secure = ConvertTo-SecureString $password -AsPlainText -Force
    $user = Get-LocalUser -Name $UserName -ErrorAction SilentlyContinue
    if ($user) {
        Set-LocalUser -Name $UserName -Password $secure -FullName $FullName -Description $Description `
            -PasswordNeverExpires $true -UserMayChangePassword $false -AccountNeverExpires
        if (-not $user.Enabled) { Enable-LocalUser -Name $UserName }
        Write-Host "Account $UserName existed: password reset to a new random one, settings updated."
    } else {
        New-LocalUser -Name $UserName -Password $secure -FullName $FullName -Description $Description `
            -PasswordNeverExpires -UserMayNotChangePassword -AccountNeverExpires | Out-Null
        Write-Host "Created account $UserName."
    }
    $sid = (Get-LocalUser -Name $UserName).SID.Value

    if (-not (Test-GroupMember 'S-1-5-32-545' $sid)) {
        Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $sid
        Write-Host 'Added it to Users.'
    }
    if (Test-GroupMember 'S-1-5-32-544' $sid) {
        Remove-LocalGroupMember -SID 'S-1-5-32-544' -Member $sid
        Write-Host 'Removed it from Administrators: it must be a standard user.'
    }

    [ArcLsaSecret]::Store('DefaultPassword', $password)
    $password = $null
    if (-not [ArcLsaSecret]::HasValue('DefaultPassword')) { throw 'The LSA secret DefaultPassword is empty after storing it.' }
    foreach ($name in 'DefaultPassword', 'AutoLogonCount') {
        # DefaultPassword: never leave a plain-text copy (Winlogon would use it instead of the
        # LSA secret). AutoLogonCount: Windows turns automatic sign-in off once it counts down,
        # which an unattended Windows setup can leave behind.
        if ($null -ne (Get-ItemProperty -Path $Winlogon -Name $name -ErrorAction SilentlyContinue)) {
            Remove-ItemProperty -Path $Winlogon -Name $name
            Write-Host "Removed Winlogon value $name."
        }
    }
    Set-ItemProperty -Path $Winlogon -Name DefaultUserName -Value $UserName
    Set-ItemProperty -Path $Winlogon -Name DefaultDomainName -Value $env:COMPUTERNAME
    Set-ItemProperty -Path $Winlogon -Name AutoAdminLogon -Value '1'
    Write-Host "Automatic sign-in on for $env:COMPUTERNAME\$UserName (password in the LSA secret only)."
    return $sid
}

# The same checks as Detect.ps1 makes for automatic sign-in.
function Test-AutoSignIn {
    $w = Get-ItemProperty -Path $Winlogon
    if ($w.AutoAdminLogon -ne '1' -or $w.DefaultUserName -ne $UserName -or $w.DefaultDomainName -ne $env:COMPUTERNAME) { return $false }
    if ($null -ne $w.DefaultPassword -or $null -ne $w.AutoLogonCount) { return $false }
    return [ArcLsaSecret]::HasValue('DefaultPassword')
}

function Save-Registry {
    # Write the registry to disk now. Windows flushes it lazily: in testing, a power cut seconds
    # after the install kept the new password (SAM) but lost the auto sign-in settings and the
    # certificate (SOFTWARE), and the PC stopped at the sign-in screen.
    foreach ($hiveName in 'SOFTWARE', 'SECURITY', 'SAM') {
        try {
            $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($hiveName)
            if ($key) { $key.Flush(); $key.Close() }
        } catch {
            Write-Host "Warning: couldn't flush HKLM\$hiveName to disk: $_"
        }
    }
}

function Remove-RepairTask {
    if (Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Confirm:$false
    }
    if (Test-Path -LiteralPath $RepairDir) { Remove-Item -LiteralPath $RepairDir -Recurse -Force -ErrorAction SilentlyContinue }
    $usuDir = Split-Path $RepairDir
    if ((Test-Path -LiteralPath $usuDir) -and -not (Get-ChildItem -LiteralPath $usuDir -Force)) { Remove-Item -LiteralPath $usuDir }
}

function Register-RepairTask {
    New-Item -ItemType Directory -Path $RepairDir -Force | Out-Null
    Copy-Item -LiteralPath $PSCommandPath -Destination $RepairScript -Force
    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $action = New-ScheduledTaskAction -Execute $powershell `
        -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$RepairScript`" -Repair"
    # Every 5 minutes for a little over the repair window, so a run after the window removes the
    # task. At startup too, in case the PC was off when the window ended.
    $triggers = @(
        New-ScheduledTaskTrigger -AtStartup
        New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration ($RepairWindow + (New-TimeSpan -Minutes 10))
    )
    $principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Action $action -Trigger $triggers `
        -Principal $principal -Settings $settings -Force `
        -Description 'Turns ArcCheckin''s automatic sign-in back on if Windows setup turned it off, and restarts into it when nobody is signed in. Removes itself 24 hours after the install.' | Out-Null
}

# Times in the app's registry key, in UTC: InstalledAt (the last install) and AutoSignInSetAt
# (the last time the install or the repair task set up automatic sign-in).
function Set-StateTime([string]$Name) {
    Set-ItemProperty -Path $StateKey -Name $Name -Value ([datetime]::UtcNow.ToString($TimeFormat, [Globalization.CultureInfo]::InvariantCulture))
}
function Get-StateTime([string]$Name) {
    $value = (Get-ItemProperty -Path $StateKey -Name $Name -ErrorAction SilentlyContinue).$Name
    $parsed = [datetime]::MinValue
    $styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
    if ($value -and [datetime]::TryParseExact($value, $TimeFormat, [Globalization.CultureInfo]::InvariantCulture, $styles, [ref]$parsed)) { return $parsed }
    return $null  # missing or unreadable
}

if ($Repair) {
    $repairLog = Join-Path $LogDir "$AppLogName-Repair.log"
    # One line per action, not per run: the task runs every 5 minutes for a day.
    function Write-RepairLog([string]$Message) { Add-Content -Path $repairLog -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Message" }
    try {
        if (-not (Get-LocalUser -Name $UserName -ErrorAction SilentlyContinue) -or -not (Test-Path $StateKey)) {
            Write-RepairLog "$UserName or the app's registry key is gone (uninstalled?): removing the repair task."
            Remove-RepairTask
            exit 0
        }
        # Not removed as soon as ArcCheckin signs in: during Autopilot, Windows setup can restart
        # the PC after the install, sign ArcCheckin in for its last minute, and only then turn
        # automatic sign-in off. So the task keeps checking for a fixed time instead.
        $installedAt = Get-StateTime 'InstalledAt'
        $windowOver = ($null -eq $installedAt) -or ([datetime]::UtcNow -ge $installedAt.Add($RepairWindow))

        # Just started: Winlogon is about to sign someone in (ArcCheckin, or setup's
        # defaultuser0). Changing anything or restarting now could cut into that.
        $uptime = (Get-Date) - (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime
        if ($uptime -lt $BootSettle) {
            if ($windowOver) {
                Write-RepairLog "The repair task's $($RepairWindow.TotalHours) hours since the install are over: removing it."
                Remove-RepairTask
            }
            exit 0
        }

        $signedIn = @([ArcSessions]::UserNames())
        # Windows setup is still running; it turns automatic sign-in off when it ends.
        if ($signedIn -contains $SetupUserName) { exit 0 }

        $repaired = $false
        if (-not (Test-AutoSignIn)) {
            Write-RepairLog "Automatic sign-in for $UserName was off (Windows setup turns it off when it finishes). Setting it up again."
            Set-AccountAndAutoSignIn 6>$null | Out-Null
            Set-StateTime 'AutoSignInSetAt'
            Save-Registry 6>$null
            Write-RepairLog "Automatic sign-in is on again, with a new password in the LSA secret."
            $repaired = $true
        }

        # Winlogon signs in automatically only at startup, not after a sign-out (tested). So when
        # automatic sign-in was set up (by the install or a repair) and ArcCheckin hasn't signed
        # in since, a PC at the sign-in screen needs a restart. That covers a repair after
        # Windows setup, and Intune reinstalling the app while the PC waits at the sign-in screen.
        $people = @($signedIn | Where-Object { $_ -ne 'WsiAccount' })  # Windows' own web sign-in account isn't a person
        $setAt = Get-StateTime 'AutoSignInSetAt'
        $lastLogon = (Get-LocalUser -Name $UserName).LastLogon
        $notSignedInSince = ($null -ne $setAt) -and ($null -eq $lastLogon -or $lastLogon.ToUniversalTime() -lt $setAt)
        if ($people.Count -gt 0) {
            if ($repaired) { Write-RepairLog "Not restarting: signed in: $($people -join ', '). $UserName signs in at the next restart." }
        } elseif ($notSignedInSince) {
            $restarts = [int](Get-ItemProperty -Path $StateKey -Name RepairRestarts -ErrorAction SilentlyContinue).RepairRestarts
            if ($restarts -ge $MaxRepairRestarts) {
                if ($repaired) { Write-RepairLog "Not restarting: this task already restarted the PC $restarts times. $UserName signs in at the next restart." }
            } else {
                Set-ItemProperty -Path $StateKey -Name RepairRestarts -Value ($restarts + 1) -Type DWord
                Save-Registry 6>$null
                Write-RepairLog "Nobody is signed in, and $UserName hasn't signed in since automatic sign-in was set up ($($setAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss'))): restarting in 30 seconds so $UserName signs in."
                & shutdown.exe /r /t 30 /d p:4:1 /c 'ARC Check-in Account: restarting so ArcCheckin signs in automatically.'
            }
        }

        if ($windowOver) {
            Write-RepairLog "The repair task's $($RepairWindow.TotalHours) hours since the install are over: removing it."
            Remove-RepairTask
        }
        exit 0
    } catch {
        Write-RepairLog "Error: $_"
        exit 1
    }
}

Start-Transcript -Path (Join-Path $LogDir "$AppLogName-Install.log") -Append | Out-Null
$exitCode = 0
try {
    # 1 and 2. The account, with a new random password, and automatic sign-in.
    $sid = Set-AccountAndAutoSignIn

    # 3. Trust InnoSoft's signing certificate for ClickOnce.
    $cert = New-Object Security.Cryptography.X509Certificates.X509Certificate2($CertFile)
    if ($cert.Thumbprint -ne $CertThumbprint) { throw "$CertFile has thumbprint $($cert.Thumbprint), expected $CertThumbprint." }
    if (-not (Test-Path "Cert:\LocalMachine\TrustedPublisher\$CertThumbprint")) {
        # X509Store, not Import-Certificate: as SYSTEM, Import-Certificate fails with "Access is denied".
        $store = New-Object Security.Cryptography.X509Certificates.X509Store('TrustedPublisher', 'LocalMachine')
        $store.Open('ReadWrite')
        try { $store.Add($cert) } finally { $store.Close() }
    }
    Write-Output "Trusted Publishers has $($cert.Subject) (expires $($cert.NotAfter.ToString('yyyy-MM-dd')))."

    # 4. ArcCheckin's own registry. Its profile has to exist for that, so create it if ArcCheckin
    #    has never signed in. reg.exe, not the registry provider: PowerShell keeps keys open,
    #    and an open key stops a loaded hive from unloading.
    $profilePath = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" -Name ProfileImagePath -ErrorAction SilentlyContinue).ProfileImagePath
    if (-not $profilePath) {
        $buffer = New-Object System.Text.StringBuilder 260
        $hr = [ArcProfile]::CreateProfile($sid, $UserName, $buffer, $buffer.Capacity)
        if ($hr -ne 0) { throw ('CreateProfile failed: 0x{0:X8}' -f $hr) }
        $profilePath = $buffer.ToString()
        Write-Output "Created $UserName's profile at $profilePath (it has never signed in)."
    }

    $loaded = Test-Path "Registry::HKEY_USERS\$sid"
    $hive = if ($loaded) { "HKU\$sid" } else { 'HKU\ArcCheckinAccount-Install' }
    if (-not $loaded) {
        $out = & reg.exe load $hive (Join-Path $profilePath 'NTUSER.DAT') 2>&1
        if ($LASTEXITCODE -ne 0) { throw "reg load of $profilePath\NTUSER.DAT failed: $out" }
    }
    try {
        # Opens Fusion at sign-in. Explorer starts Run entries when the user signs in.
        $out = & reg.exe add "$hive\Software\Microsoft\Windows\CurrentVersion\Run" /v $RunValueName /t REG_SZ /d $RunCommand /f 2>&1
        if ($LASTEXITCODE -ne 0) { throw "Couldn't set the Run entry: $out" }
        # Nobody knows ArcCheckin's password, so a locked or signed-out ArcCheckin can only be
        # brought back by restarting. These remove Lock (Win+L, Ctrl+Alt+Del), Sign out (Start
        # menu, Win+X, Ctrl+Alt+Del) and Change a password for ArcCheckin only. They're under
        # Policies, which a standard user can read but not change. (Group Policy: Ctrl+Alt+Del
        # Options > Remove Lock Computer, Remove Logoff and Remove Change Password; Start Menu
        # and Taskbar > Remove Logoff on the Start Menu.)
        $policies = @(
            @{ Key = 'System'; Name = 'DisableLockWorkstation' }
            @{ Key = 'System'; Name = 'DisableChangePassword' }
            @{ Key = 'Explorer'; Name = 'NoLogoff' }
            @{ Key = 'Explorer'; Name = 'StartMenuLogOff' }
        )
        foreach ($policy in $policies) {
            $out = & reg.exe add "$hive\Software\Microsoft\Windows\CurrentVersion\Policies\$($policy.Key)" /v $policy.Name /t REG_DWORD /d 1 /f 2>&1
            if ($LASTEXITCODE -ne 0) { throw "Couldn't set $($policy.Name): $out" }
        }
        Write-Output "Set $UserName's Run entry '$RunValueName', and removed Lock and Sign out for it."
    } finally {
        if (-not $loaded) {
            [GC]::Collect()
            for ($i = 0; $i -lt 10; $i++) {
                $out = & reg.exe unload $hive 2>&1
                if ($LASTEXITCODE -eq 0) { break }
                Start-Sleep -Seconds 1
            }
            if ($LASTEXITCODE -ne 0) { Write-Output "Warning: reg unload $hive failed: $out" }
        }
    }

    # A Fusion shortcut put in ArcCheckin's Startup folder by hand would open Fusion a second time.
    $startup = Join-Path $profilePath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup'
    Get-ChildItem -LiteralPath $startup -Filter 'Fusion*.appref-ms' -ErrorAction SilentlyContinue | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Force
        Write-Output "Removed $($_.FullName): the Run entry opens Fusion now."
    }

    New-Item -Path $StateKey -Force | Out-Null
    Set-ItemProperty -Path $StateKey -Name Version -Value $Version
    Set-ItemProperty -Path $StateKey -Name RepairRestarts -Value 0 -Type DWord
    Set-StateTime 'InstalledAt'
    Set-StateTime 'AutoSignInSetAt'

    # 5. The repair task: Windows setup turns automatic sign-in off when it finishes, which
    #    undoes step 2 when this runs during Autopilot.
    Register-RepairTask
    Write-Output "Registered the task '$TaskPath$TaskName': for $($RepairWindow.TotalHours) hours it turns automatic sign-in back on if Windows setup turns it off, and restarts the PC when nobody is signed in so $UserName signs in. Then it removes itself."

    Save-Registry
    Write-Output "Install complete. Restart to put it into effect."
} catch {
    Write-Error $_ -ErrorAction Continue
    $exitCode = 1
} finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
