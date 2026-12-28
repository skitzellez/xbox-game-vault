# Copyright (c) 2026 Skitzelles - part of Game Vault, https://github.com/skitzellez/xbox-game-vault
# All rights reserved. Free to use, not to sell or change; see LICENSE on the page above.
# Small jobs for the setup window (Setup-Window.ps1), each in its own process so the window never stands still.
# Every result is one line in the -Events file; the last line is "end".
#   find              the Xboxes in Dev Mode on this home network (only after the player clicks Find My Xbox)
#   drives            the drives of this PC
#   bios  -Path E:    BIOS files of the player's own on that drive; their paths also go into the -Out file
#   grant -Path E:,F: lets the Xbox apps read these drives (nothing is erased)
param([ValidateSet("find", "drives", "bios", "grant")][string]$Task, [string]$Path, [string]$Events, [string]$Out)
$ErrorActionPreference = "Continue"
function Ev([string]$line) {
    for ($n = 0; $n -lt 20; $n++) {
        try { [IO.File]::AppendAllText($Events, ($line -replace '[\r\n]+', ' ') + "`n"); return } catch { Start-Sleep -Milliseconds 50 }
    }
}
function AppsCanRead($root) { ((cmd /c "icacls $root 2>&1") -join "`n") -match 'S-1-15-2-1:\(OI\)\(CI\)|ALL APPLICATION PACKAGES:\(OI\)\(CI\)' }

function FindXbox {
    # only the home network this PC is on, and only the port of the Xbox's own Device Portal
    $mine = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
        Where-Object { $_.OperationalStatus -eq "Up" -and $_.GetIPProperties().GatewayAddresses.Count } |
        ForEach-Object { $_.GetIPProperties().UnicastAddresses } |
        Where-Object { $_.Address.AddressFamily -eq "InterNetwork" } | ForEach-Object { $_.Address.ToString() } |
        Where-Object { $_ -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)' })
    foreach ($net in ($mine | ForEach-Object { $_ -replace '\.\d+$', '' } | Select-Object -Unique)) {
        $tries = foreach ($n in 1..254) {
            $c = New-Object Net.Sockets.TcpClient
            try { @{ C = $c; Ip = "$net.$n"; Wait = $c.BeginConnect("$net.$n", 11443, $null, $null) } } catch { $c.Close() }
        }
        $until = (Get-Date).AddSeconds(4)
        while ((Get-Date) -lt $until -and @($tries | Where-Object { -not $_.Wait.IsCompleted }).Count) { Start-Sleep -Milliseconds 100 }
        foreach ($t in $tries) {
            $open = $t.Wait.IsCompleted -and $t.C.Client -and $t.C.Connected
            try { $t.C.Close() } catch { }
            if (-not $open) { continue }
            $head = (curl.exe -sk -m 6 -o NUL -D - "https://$($t.Ip):11443/") -join "`n"
            if ($head -match 'Windows Device Portal') { Ev "found|$($t.Ip)" }
        }
    }
}

function Drives {
    $usb = @()
    try { $usb = @(Get-Disk -ErrorAction Stop | Where-Object { $_.BusType -eq "USB" } | Get-Partition | Where-Object { $_.DriveLetter } | ForEach-Object { "$($_.DriveLetter)" }) } catch { }
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        if (-not $d.IsReady -or @("Fixed", "Removable") -notcontains "$($d.DriveType)") { continue }
        $l = $d.Name.Substring(0, 1)
        $isUsb = $usb -contains $l -or "$($d.DriveType)" -eq "Removable"
        $ready = if ($isUsb -and $d.DriveFormat -eq "NTFS") { [bool](AppsCanRead $d.Name) } else { $false }
        Ev "drive|${l}:|$($d.VolumeLabel -replace '\|', ' ')|$($d.DriveFormat)|$([math]::Round($d.TotalSize / 1GB))|$(if ($isUsb) { 'usb' } else { 'pc' })|$(if ($ready) { 'ready' } else { 'no' })"
    }
}

# The same names and sizes GameVault-Setup.ps1 goes by (step 4); it checks every file again before it sends one.
$names = @{
    "scph1001.bin" = "ps1"; "scph5500.bin" = "ps1"; "scph5501.bin" = "ps1"; "scph5502.bin" = "ps1"; "scph7001.bin" = "ps1"
    "sega_101.bin" = "saturn"; "mpr-17933.bin" = "saturn"; "saturn_bios.bin" = "saturn"
    "bios_cd_u.bin" = "segacd"; "bios_cd_e.bin" = "segacd"; "bios_cd_j.bin" = "segacd"
    "32x_g_bios.bin" = "32x"; "32x_m_bios.bin" = "32x"; "32x_s_bios.bin" = "32x"
    "gba_bios.bin" = "gba"; "gbc_bios.bin" = "gbc"; "gb_bios.bin" = "gb"; "bios.gg" = "gamegear"
    "bios7.bin" = "ds"; "bios9.bin" = "ds"; "firmware.bin" = "ds"
    "5200.rom" = "atari5200"; "7800 bios (u).rom" = "atari7800"; "lynxboot.img" = "lynx"; "syscard3.pce" = "pcenginecd"
    "dc_boot.bin" = "dreamcast"; "dc_flash.bin" = "dreamcast"
    "naomi.zip" = "naomi"; "naomibios.zip" = "naomi"; "naomi2.zip" = "naomi"; "awbios.zip" = "atomiswave"
}
function BiosKind($f) {
    $low = $f.Name.ToLower()
    if ($names.ContainsKey($low)) { return $names[$low] }
    if ($f.Length -eq 4194304 -and $low -match 'scph|ps2' -and $low -match '\.bin$') { return "ps2" }
    if ($f.Length -eq 512 -and (Get-FileHash -LiteralPath $f.FullName -Algorithm MD5).Hash -eq "d49c52a4102f6df7bcf8d0617ac475ed") { return "xbox" }
    if (@(262144, 524288, 1048576) -contains $f.Length -and $low -match '\.(bin|rom)$' -and
        ($low -match 'complex|cromwell|evox|xbox|4627|4034|4817|5101|5530|5713|5838|xecuter' -or $f.DirectoryName -match 'xbox|xemu') -and
        $low -notmatch '^(scph|sega|mpr-|saturn|bios_cd|dc_)|spiritboot|oxos|bios_v0.|bios_1.6_v0.') { return "xbox" }
    return $null
}
function FindBios($folder) {
    if ($folder -match '^[A-Za-z]:?$') { $folder = $folder.Substring(0, 1) + ":\" }
    $list = New-Object Collections.Generic.List[string]
    Get-ChildItem -LiteralPath $folder -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -le 16MB } | ForEach-Object {
        $k = BiosKind $_
        if ($k) { $list.Add($_.FullName); Ev "bios|$k|$($_.Name)" }
    }
    [IO.File]::WriteAllLines($Out, $list)
}

function Grant($letters) {
    foreach ($l in ($letters -split ',' | Where-Object { $_ -match '^[A-Za-z]:$' })) {
        $root = "$l\"
        cmd /c "icacls $root /grant *S-1-15-2-1:(OI)(CI)RX /T /C /Q 2>&1" | Out-Null
        if (-not (AppsCanRead $root)) {
            # a drive's top folder usually belongs to the administrators: Windows asks once (its usual Yes/No window)
            try { Start-Process -FilePath "icacls.exe" -ArgumentList "$root /grant *S-1-15-2-1:(OI)(CI)RX /T /C /Q" -Verb RunAs -Wait } catch { }
        }
        Ev "granted|$l|$(if (AppsCanRead $root) { 'ok' } else { 'no' })"
    }
}

switch ($Task) {
    "find"   { FindXbox }
    "drives" { Drives }
    "bios"   { FindBios $Path }
    "grant"  { Grant $Path }
}
Ev "end"
