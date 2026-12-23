<#
.SYNOPSIS
    Intune custom detection script for ARC Check-in Account 1.0.2.

.DESCRIPTION
    Intune treats the app as installed when this script writes to stdout and exits 0.
    Installed means all of these:
      - HKLM\SOFTWARE\USU\ARC Check-in Account, Version = 1.0.2
      - the local account ArcCheckin exists and is enabled
      - automatic sign-in is on for <this PC's name>\ArcCheckin, with the password in the LSA
        secret DefaultPassword and no plain-text DefaultPassword in the registry
      - InnoSoft's certificate is in the machine's Trusted Publishers
    So a PC whose automatic sign-in was turned off or pointed at another account, or that was
    renamed, counts as not installed, and Intune runs the install again. ArcCheckin's own
    registry (the Run entry, DisableLockWorkstation) isn't checked: its hive is only loaded
    while it's signed in.
    Runs as SYSTEM (reading the LSA secret needs it). Set "Run script as 32-bit process on
    64-bit clients" to No.
#>
$UserName = 'ArcCheckin'
$CertThumbprint = 'CA37E578BA36E0DFEDC0018FA76986431803E141'
$Winlogon = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'

try {
    if ((Get-ItemProperty -Path 'HKLM:\SOFTWARE\USU\ARC Check-in Account' -Name Version -ErrorAction Stop).Version -ne '1.0.2') { exit 1 }

    $user = Get-LocalUser -Name $UserName -ErrorAction Stop
    if (-not $user.Enabled) { exit 1 }

    $w = Get-ItemProperty -Path $Winlogon -ErrorAction Stop
    if ($w.AutoAdminLogon -ne '1' -or $w.DefaultUserName -ne $UserName -or $w.DefaultDomainName -ne $env:COMPUTERNAME) { exit 1 }
    if ($null -ne $w.DefaultPassword -or $null -ne $w.AutoLogonCount) { exit 1 }

    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ArcLsaSecretCheck {
    [StructLayout(LayoutKind.Sequential)] struct LSA_UNICODE_STRING { public ushort Length; public ushort MaximumLength; public IntPtr Buffer; }
    [StructLayout(LayoutKind.Sequential)] struct LSA_OBJECT_ATTRIBUTES { public int Length; public IntPtr RootDirectory; public IntPtr ObjectName; public uint Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService; }
    [DllImport("advapi32.dll")] static extern uint LsaOpenPolicy(IntPtr SystemName, ref LSA_OBJECT_ATTRIBUTES ObjectAttributes, uint DesiredAccess, out IntPtr PolicyHandle);
    [DllImport("advapi32.dll")] static extern uint LsaRetrievePrivateData(IntPtr PolicyHandle, ref LSA_UNICODE_STRING KeyName, out IntPtr PrivateData);
    [DllImport("advapi32.dll")] static extern uint LsaFreeMemory(IntPtr Buffer);
    [DllImport("advapi32.dll")] static extern uint LsaClose(IntPtr PolicyHandle);
    // True when the secret exists and holds a value. The value itself is never returned.
    public static bool HasValue(string key) {
        var attrs = new LSA_OBJECT_ATTRIBUTES(); IntPtr policy;
        if (LsaOpenPolicy(IntPtr.Zero, ref attrs, 0x00000004, out policy) != 0) return false; // POLICY_GET_PRIVATE_INFORMATION
        var k = new LSA_UNICODE_STRING();
        k.Buffer = Marshal.StringToHGlobalUni(key); k.Length = (ushort)(key.Length * 2); k.MaximumLength = (ushort)(key.Length * 2 + 2);
        IntPtr data;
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
}
'@
    if (-not [ArcLsaSecretCheck]::HasValue('DefaultPassword')) { exit 1 }

    if (-not (Test-Path "Cert:\LocalMachine\TrustedPublisher\$CertThumbprint")) { exit 1 }

    Write-Output 'ARC Check-in Account 1.0.2 detected'
    exit 0
} catch {
    exit 1
}
