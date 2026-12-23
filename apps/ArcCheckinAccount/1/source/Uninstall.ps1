<#
.SYNOPSIS
    Intune Win32 uninstall script for ARC Check-in Account 1.0.1.

.DESCRIPTION
    Runs as SYSTEM. Removes the repair task first (it would turn automatic sign-in back on),
    turns automatic sign-in off and deletes the stored password, signs
    ArcCheckin out if it's signed in, deletes its profile (with its copy of Fusion and its Run
    entry) and the account, and removes InnoSoft's certificate from Trusted Publishers.
    The PC is left at the sign-in screen.

    Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\ArcCheckinAccount-Uninstall.log
#>
$ErrorActionPreference = 'Stop'

if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $powershell64 = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    & $powershell64 -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @args
    exit $LASTEXITCODE
}

$AppLogName = 'ArcCheckinAccount'
$LogDir = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
Start-Transcript -Path (Join-Path $LogDir "$AppLogName-Uninstall.log") -Append | Out-Null

$UserName = 'ArcCheckin'
$CertThumbprint = 'CA37E578BA36E0DFEDC0018FA76986431803E141'
$StateKey = 'HKLM:\SOFTWARE\USU\ARC Check-in Account'
$Winlogon = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
$RepairDir = Join-Path $env:ProgramFiles 'USU\ARC Check-in Account'
$TaskPath = '\USU\'
$TaskName = 'ARC Check-in Account - repair auto sign-in'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ArcLsaSecretRemove {
    [StructLayout(LayoutKind.Sequential)] struct LSA_UNICODE_STRING { public ushort Length; public ushort MaximumLength; public IntPtr Buffer; }
    [StructLayout(LayoutKind.Sequential)] struct LSA_OBJECT_ATTRIBUTES { public int Length; public IntPtr RootDirectory; public IntPtr ObjectName; public uint Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService; }
    [DllImport("advapi32.dll")] static extern uint LsaOpenPolicy(IntPtr SystemName, ref LSA_OBJECT_ATTRIBUTES ObjectAttributes, uint DesiredAccess, out IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] static extern uint LsaStorePrivateData(IntPtr PolicyHandle, ref LSA_UNICODE_STRING KeyName, IntPtr PrivateData);
    [DllImport("advapi32.dll")] static extern uint LsaClose(IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] static extern int LsaNtStatusToWinError(uint status);
    public static void Delete(string key) {
        var attrs = new LSA_OBJECT_ATTRIBUTES(); IntPtr policy;
        uint st = LsaOpenPolicy(IntPtr.Zero, ref attrs, 0x00000020, out policy); // POLICY_CREATE_SECRET
        if (st != 0) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(st));
        var k = new LSA_UNICODE_STRING();
        k.Buffer = Marshal.StringToHGlobalUni(key); k.Length = (ushort)(key.Length * 2); k.MaximumLength = (ushort)(key.Length * 2 + 2);
        try {
            st = LsaStorePrivateData(policy, ref k, IntPtr.Zero);
            // 0xC0000034: STATUS_OBJECT_NAME_NOT_FOUND, already gone
            if (st != 0 && st != 0xC0000034) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(st));
        } finally { LsaClose(policy); Marshal.FreeHGlobal(k.Buffer); }
    }
}
public static class ArcWts {
    [DllImport("wtsapi32.dll", SetLastError = true)] public static extern bool WTSLogoffSession(IntPtr hServer, int sessionId, bool bWait);
}
'@

$exitCode = 0
try {
    $user = Get-LocalUser -Name $UserName -ErrorAction SilentlyContinue
    $sid = if ($user) { $user.SID.Value } else { $null }

    # The repair task first: it would turn automatic sign-in back on.
    if (Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Confirm:$false
        Write-Output "Removed the task '$TaskPath$TaskName'."
    }
    if (Test-Path -LiteralPath $RepairDir) {
        Remove-Item -LiteralPath $RepairDir -Recurse -Force
        Write-Output "Removed $RepairDir."
    }
    $usuDir = Split-Path $RepairDir
    if ((Test-Path -LiteralPath $usuDir) -and -not (Get-ChildItem -LiteralPath $usuDir -Force)) { Remove-Item -LiteralPath $usuDir }

    # Automatic sign-in off next, so ArcCheckin doesn't sign straight back in.
    if ((Get-ItemProperty -Path $Winlogon -Name DefaultUserName -ErrorAction SilentlyContinue).DefaultUserName -eq $UserName) {
        Set-ItemProperty -Path $Winlogon -Name AutoAdminLogon -Value '0'
        Remove-ItemProperty -Path $Winlogon -Name DefaultPassword -ErrorAction SilentlyContinue
        [ArcLsaSecretRemove]::Delete('DefaultPassword')
        Write-Output "Automatic sign-in off; stored password deleted."
    } else {
        Write-Output "Automatic sign-in isn't set for $UserName; left as it is."
    }

    if ($sid) {
        # Sign ArcCheckin out, so its profile can be deleted.
        $sessions = @(Get-CimInstance Win32_Process -Filter "Name = 'explorer.exe'" | Where-Object {
            (Invoke-CimMethod -InputObject $_ -MethodName GetOwnerSid).Sid -eq $sid
        } | Select-Object -ExpandProperty SessionId -Unique)
        foreach ($session in $sessions) {
            Write-Output "Signing $UserName out of session $session."
            if (-not [ArcWts]::WTSLogoffSession([IntPtr]::Zero, $session, $true)) {
                Write-Output "  WTSLogoffSession failed: error $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
            }
        }

        # Its profile, with Fusion's ClickOnce copy. Windows can take a few seconds to unload it.
        $userProfile = Get-CimInstance Win32_UserProfile -Filter "SID = '$sid'"
        if ($userProfile) {
            for ($i = 0; $i -lt 30 -and (Get-CimInstance Win32_UserProfile -Filter "SID = '$sid'").Loaded; $i++) { Start-Sleep -Seconds 2 }
            Remove-CimInstance -InputObject (Get-CimInstance Win32_UserProfile -Filter "SID = '$sid'")
            Write-Output "Deleted profile $($userProfile.LocalPath)"
        }

        Remove-LocalUser -SID $sid
        Write-Output "Deleted account $UserName."
    } else {
        Write-Output "Account $UserName doesn't exist."
    }

    $certPath = "Cert:\LocalMachine\TrustedPublisher\$CertThumbprint"
    if (Test-Path $certPath) {
        Remove-Item -Path $certPath
        Write-Output 'Removed InnoSoft''s certificate from Trusted Publishers.'
    }

    # Last, so detection keeps saying "installed" if anything above failed.
    if (Test-Path $StateKey) { Remove-Item -Path $StateKey -Recurse }
    $usuKey = Split-Path $StateKey
    if ((Test-Path $usuKey) -and -not (Get-ChildItem $usuKey) -and -not (Get-ItemProperty $usuKey).PSObject.Properties.Name.Where({ $_ -notlike 'PS*' })) {
        Remove-Item -Path $usuKey
    }

    Write-Output 'Uninstall complete.'
} catch {
    Write-Error $_ -ErrorAction Continue
    $exitCode = 1
} finally {
    Stop-Transcript | Out-Null
}
exit $exitCode
