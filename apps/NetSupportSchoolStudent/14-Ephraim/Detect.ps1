<#
.SYNOPSIS
    Intune custom detection script for NetSupport School Student 14.00.0015, room Ephraim.

.DESCRIPTION
    Intune treats the app as installed when this script writes to stdout and exits 0. Both must
    hold:
      - NetSupport School 14.00.0015 is installed: its uninstall entry, in the 32-bit registry
        (the MSI is 32-bit)
      - the Student's room is Ephraim: RoomSpec in the [Client] section of client32u.ini
    So a device in another room counts as not installed, and Intune runs Install.ps1, which moves
    it to this room.
    Set "Run script as 32-bit process on 64-bit clients" to No.
#>
$ProductCode = '{9BD114C3-6A02-4D95-9047-915CF0AD0CDA}'
$Version = '14.00.0015'
$Room = 'Ephraim'

try {
    $key = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\$ProductCode"
    $installed = (Get-ItemProperty -LiteralPath $key -Name DisplayVersion -ErrorAction Stop).DisplayVersion
    if ($installed -ne $Version) { exit 1 }

    $ini = Join-Path ${env:ProgramFiles(x86)} 'NetSupport\NetSupport School\client32u.ini'
    if (-not (Test-Path -LiteralPath $ini)) { exit 1 }
    $section = ''
    $roomSpec = $null
    foreach ($line in Get-Content -LiteralPath $ini) {
        if ($line -match '^\s*\[(.+)\]\s*$') { $section = $Matches[1]; continue }
        if ($section -eq 'Client' -and $line -match '^\s*RoomSpec\s*=(.*)$') { $roomSpec = $Matches[1].Trim(); break }
    }
    if ($roomSpec -ne $Room) { exit 1 }

    Write-Output "NetSupport School Student $Version detected, room $Room"
    exit 0
} catch {
    exit 1
}
