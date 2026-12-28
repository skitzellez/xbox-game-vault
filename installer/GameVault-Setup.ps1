# Copyright (c) 2026 Skitzelles - part of Game Vault, https://github.com/skitzellez/xbox-game-vault
# All rights reserved. Free to use, not to sell or change; see LICENSE on the page above.
# Game Vault all-in-one setup for an Xbox Series X|S or Xbox One in Dev Mode. Run it on a Windows PC that is
# on the same network as the console (double-click "Install Game Vault.bat").
#
# What it does, through the console's Device Portal:
#   1. installs or updates Game Vault and xemu (from their GitHub releases) and the emulators Game Vault starts:
#      RetroArch, Dolphin, XBSX2, PPSSPP (ours), Flycast, (Series X|S) Xenia, Cemu, Flash, OpenBOR, Flycast (NAOMI), RPCS3 (PS3), PS Vita and Visual Pinball for Game Vault, Web for Game Vault, and Moonlight for streaming
#      games from your PC. On a Series X|S, RetroArch and XBSX2 are our own builds
#      ("RetroArch for Game Vault", "XBSX2 for Game Vault": any USB drive works, saves live on it), and what the
#      original RetroArch / XBSX2 apps held (settings, saves, states, BIOS files, memory cards) is copied over;
#      the others come from their own projects;
#   2. puts the free PlayStation BIOS (OpenBIOS) in place, and any BIOS files of your own that it finds in a
#      folder or drive you point it at;
#   3. tells Game Vault which BIOS files are there, so it can pick the right emulator for each system.
# Nothing copyrighted is downloaded or included: no games and no console BIOS files.
#
# Options (all optional; without them the script asks):
#   -Console <address>   -User <name>   -Password <password>
#   -BiosFolder <path>   a folder or drive letter to search for your own BIOS files ("none" to skip)
#   -Skip <names>        components to leave out, e.g. -Skip RetroArch,Dolphin
#   -Force <names>       install these again even when the console already has that version
#   -Yes                 do not ask for confirmation
param(
    [string]$Console, [string]$User, [string]$Password, [string]$BiosFolder,
    [string[]]$Skip = @(), [string[]]$Force = @(), [switch]$Yes,
    # old switches, still taken so older shortcuts work: the PC's hourly update task is gone (Game Vault updates
    # itself and its emulators on the console now); every run removes the task, -RemoveAutoUpdate only does that
    [switch]$AutoUpdate, [switch]$NoAutoUpdate, [switch]$RemoveAutoUpdate,
    # used by the setup window (Setup-Window.ps1), which shows this script's work: -Events is a text file that gets
    # one line per thing that happens; -Only check stops after the list of apps, -Only open just opens Game Vault;
    # -BiosList is a text file with the BIOS files the window has already found
    [string]$Events, [ValidateSet("", "check", "open")][string]$Only = "", [string]$BiosList
)
$ErrorActionPreference = "Stop"
# started through the .bat file, "-Skip A,B" arrives as one piece of text
$Skip = @($Skip | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$Force = @($Force | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$work = Join-Path $env:LOCALAPPDATA "GameVaultSetup"
$cache = Join-Path $work "downloads"
New-Item -ItemType Directory -Force $cache | Out-Null
$jar = Join-Path $work "portal_cookies.txt"
Remove-Item -LiteralPath $jar -ErrorAction SilentlyContinue      # a stale cookie file makes the console answer 403

function Json($text) { if ($text) { (($text | Out-String) | ConvertFrom-Json) } }
function Say($text, $color = "Gray") { Write-Host $text -ForegroundColor $color }
function Ev([string]$line) {
    if (-not $Events) { return }
    # the window may be reading the file at this very moment
    for ($n = 0; $n -lt 20; $n++) {
        try { [IO.File]::AppendAllText($Events, ($line -replace '[\r\n]+', ' ') + "`n"); return } catch { Start-Sleep -Milliseconds 50 }
    }
}
function Head($text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan; Ev "head|$text" }
# A Windows program's error text (icacls "Access is denied") must not end the setup: with $ErrorActionPreference
# "Stop", Windows PowerShell 5.1 turns any line a program writes to its error output into a stop (a player's setup
# ended at step 6, YouTube 11-24, before steps 7 and 8). cmd puts the error lines in with the rest instead.
function Run([string]$line) {
    $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { cmd /c "$line 2>&1" } catch { } finally { $ErrorActionPreference = $prev }
}

# ---------------------------------------------------------------------------------------------------
# The PC's automatic updates (a scheduled task, 2026-11-13 to 11-25) are retired: Game Vault now updates itself and
# its emulators on the console (Options > Console > Automatic Updates). Every run takes the old task and its saved
# console password off this PC.
$autoDir = Join-Path $env:LOCALAPPDATA "GameVaultSetup\autoupdate"
$autoTask = "Game Vault automatic updates"
Run "schtasks.exe /Delete /TN `"$autoTask`" /F" | Out-Null
Run "schtasks.exe /Delete /TN `"$autoTask (sign-in)`" /F" | Out-Null
Remove-Item -LiteralPath $autoDir -Recurse -Force -ErrorAction SilentlyContinue
if ($AutoUpdate) { exit 0 }
if ($RemoveAutoUpdate) { Say "The PC's automatic updates are off (Game Vault updates itself on the console now)." "Green"; exit 0 }

Say ""
Say "Game Vault setup, by Skitzelles" "White"
Say "Installs Game Vault, xemu and the emulators it uses on an Xbox in Dev Mode."
Say "No games and no console BIOS files are downloaded or included."

# ---------------------------------------------------------------------------------------------------
Head "1. The console"
if (-not $Console) {
    Say "On the Xbox: Dev Home > Remote Access Settings > enable Xbox Device Portal, and set a user name and"
    Say "password there. Dev Home shows the console's address at the top left (for example 192.168.0.25)."
    $Console = Read-Host "Console address"
}
$Console = ($Console -replace '^https?://', '') -replace '[:/].*$', ''
if (-not $User -and $env:GV_SETUP_USER) { $User = $env:GV_SETUP_USER }
if (-not $User) { $User = Read-Host "Device Portal user name" }
# Game Vault Setup.exe hands the password over in the environment (never on the command line, where other programs
# could read it)
if (-not $Password -and $env:GV_SETUP_PASSWORD) { $Password = $env:GV_SETUP_PASSWORD; $env:GV_SETUP_PASSWORD = $null }
if (-not $Password) {
    $sec = Read-Host "Device Portal password" -AsSecureString
    $Password = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}
$B = "https://${Console}:11443"
$cred = "${User}:${Password}"

function Portal { curl.exe -sk -u $cred -b $jar -c $jar @args }
function Token {
    Portal "$B/api/os/info" | Out-Null
    $t = ""
    if (Test-Path -LiteralPath $jar) {
        foreach ($line in Get-Content -LiteralPath $jar) {
            $p = $line -split "`t"
            if ($p.Count -ge 7 -and $p[5] -eq "CSRF-Token") { $t = $p[6] }
        }
    }
    return $t
}

$info = $null
try { $info = Json (Portal -m 15 "$B/api/os/info") } catch { }
if (-not $info -or -not $info.Platform) {
    if ($Events) { Ev "noconnect|$(Portal -m 15 -o NUL -w '%{http_code}' "$B/api/os/info")" }
    Say "Could not reach the console's Device Portal at $B." "Red"
    Say "Check: the console is on and in Dev Mode, the address is right, Device Portal is enabled in Dev Home,"
    Say "and the user name and password are the ones set there. Then run this again."
    exit 1
}
Say "Connected: $($info.Platform) `"$($info.ComputerName)`"" "Green"
$series = $info.Platform -match "Series"
Ev "connected|$($info.Platform)|$($info.ComputerName)"


# Dev Home's "treat UWP apps as games by default" (Device Portal setting DefaultUWPContentTypeToGame): apps
# installed after it is on (and the console restarted) start as type Game with full memory, instead of the
# player changing App type by hand for each. Nothing else on the console changes.
try {
    $st = Json (Portal -m 15 "$B/ext/settings")
    $gameType = $st.Settings | Where-Object { $_.Name -eq "DefaultUWPContentTypeToGame" } | Select-Object -First 1
    if (-not $Only -and $gameType -and $gameType.Value -ne "true") {
        # the body from a file: Windows PowerShell 5.1 drops the quotes inside an argument passed to curl
        $body = Join-Path $env:TEMP "gamevault-setting.json"
        [IO.File]::WriteAllText($body, '{"Value":"true"}')
        $tok = Token
        Portal -m 15 -X PUT -H "X-CSRF-Token: $tok" -H "Content-Type: application/json" --data-binary "@$body" "$B/ext/settings/DefaultUWPContentTypeToGame" -o NUL
        Remove-Item -LiteralPath $body -ErrorAction SilentlyContinue
        Say "   new apps will start as type Game (takes effect after the console restarts)" "DarkGray"
    }
} catch { }

function Packages { (Json (Portal "$B/api/app/packagemanager/packages")).InstalledPackages }
# the NEWEST copy: right after an update the console lists the old version next to the new one, and starting the old
# one never hands the new one to the player (Game Vault then shows the update again and again, 2026-11-17)
# (Game Vault itself is asked for with the "_" after its name: the PS1 app is GamerDad.GameVaultPS1)
function Installed($prefix) {
    Packages | Where-Object { $_.PackageFullName -like "$prefix*" } |
        Sort-Object { [version]("{0}.{1}.{2}.{3}" -f $_.Version.Major, $_.Version.Minor, $_.Version.Build, $_.Version.Revision) } -Descending |
        Select-Object -First 1
}

if ($Only -eq "open") {
    $v = Installed "GamerDad.GameVault_"
    if (-not $v) { Ev "open|no"; exit 1 }
    $enc = { param($s) [uri]::EscapeDataString([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($s))) }
    $tok = Token
    $code = Portal -m 60 -X POST -H "X-CSRF-Token: $tok" -H "Content-Length: 0" "$B/api/taskmanager/app?appid=$(& $enc $v.PackageRelativeId)&package=$(& $enc $v.PackageFullName)" -o NUL -w "%{http_code}"
    if ("$code" -match '^2') { Ev "open|ok"; exit 0 }
    Ev "open|no"; exit 1
}

# ---------------------------------------------------------------------------------------------------
# Downloads. A finished download leaves a ".ok" file next to it, so an interrupted one is fetched again.
function Fetch($url, $name) {
    $file = Join-Path $cache $name
    if ((Test-Path -LiteralPath "$file.ok") -and (Test-Path -LiteralPath $file)) { return $file }
    Remove-Item -LiteralPath $file, "$file.ok" -ErrorAction SilentlyContinue
    Say "   downloading $name"
    curl.exe -L --fail --retry 3 -# -o $file $url
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $file)) { throw "download failed: $url" }
    Set-Content -LiteralPath "$file.ok" -Value $url
    return $file
}
function Releases($repo, $count = 30) {   # $count: a shared download repository holds many projects
    $json = curl.exe -sL -m 30 -H "User-Agent: GameVaultSetup" "https://api.github.com/repos/$repo/releases?per_page=$count"
    $r = Json $json
    if (-not $r -or ($r -isnot [array] -and $r.message -and -not $r.tag_name)) { throw "could not read the release list of $repo (GitHub may be limiting requests; try again in an hour)" }
    # newest first by publishing time: GitHub's own order follows the date of the release's commit, which
    # is the same for releases made from an unchanged branch
    return @($r | Sort-Object { $_.published_at } -Descending)
}
# The same from GitHub's ordinary web pages, when its list service refuses: that one allows 60 questions an hour for a
# whole internet connection, and one run of this setup asks about 20 (a player 12-18: "can't connect to github", then
# "nothing to install"). The release marked "Latest" first, which is never a test release; then the releases page, where
# test releases say "Pre-release".
$script:noApi = $false
function FromGitHubPages($repo, $pattern) {
    $tags = @()
    # (RetroArch: "Latest" stays on the big package with every core in it, the newer one is small)
    $last = if ($repo -ne "skitzellez/RetroArch-GameVault") { curl.exe -sIL -m 30 -o NUL -w "%{url_effective}" "https://github.com/$repo/releases/latest" }
    if ("$last" -match '/releases/tag/([^/?#]+)$') { $tags += $Matches[1] }
    for ($page = 0; $page -le 3; $page++) {
        if ($page) {
            $html = (curl.exe -sL -m 30 "https://github.com/$repo/releases?page=$page") -join "`n"
            foreach ($part in ($html -split '<section' | Select-Object -Skip 1)) {
                if ($part -notmatch '>\s*Pre-release\s*<' -and $part -match '/releases/tag/([^"/?#]+)"' -and $tags -notcontains $Matches[1]) { $tags += $Matches[1] }
            }
        }
        foreach ($tag in $tags) {
            if ($script:pagesSeen["$repo $tag"]) { $files = $script:pagesSeen["$repo $tag"] }
            else {
                $files = @([regex]::Matches(((curl.exe -sL -m 30 "https://github.com/$repo/releases/expanded_assets/$tag") -join "`n"),
                                            'href="(/[^"]+/releases/download/[^"]+)"') | ForEach-Object { $_.Groups[1].Value })
                $script:pagesSeen["$repo $tag"] = $files
            }
            foreach ($f in $files) {
                $name = [uri]::UnescapeDataString(($f -split '/')[-1])
                if ($name -notmatch $pattern) { continue }
                $ver = if ($name -match '(\d+(\.\d+)+)') { $Matches[1] } else { $tag -replace '^[^\d]*', '' }
                $len = [regex]::Matches(((curl.exe -sIL -m 30 "https://github.com$f") -join "`n"), '(?im)^content-length:\s*(\d+)') | Select-Object -Last 1
                $mb = if ($len) { [int]([double]$len.Groups[1].Value / 1MB) } else { 0 }
                return @{ Url = "https://github.com$f"; Name = $name; Version = $ver; Size = $mb }
            }
        }
    }
    return $null
}
$script:pagesSeen = @{}
# Newest release of a GitHub project that has a file matching $pattern: its version text and download address.
# Test releases (pre-releases) are skipped: a test Xenia build was the newest release for hours on 10-27.
function FromGitHub($repo, $pattern, $count = 30) {
    $rels = $null
    if (-not $script:noApi) { try { $rels = Releases $repo $count } catch { $script:noApi = $true } }
    if ($script:noApi) {
        $web = FromGitHubPages $repo $pattern
        if ($web) { return $web }
        throw "could not read the releases of $repo. Check this PC's internet connection, or try again in an hour"
    }
    foreach ($rel in ($rels | Where-Object { -not $_.prerelease })) {
        $a = $rel.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1
        if ($a) {
            $ver = if ($a.name -match '(\d+(\.\d+)+)') { $Matches[1] } else { $rel.tag_name -replace '^[^\d]*', '' }
            return @{ Url = $a.browser_download_url; Name = $a.name; Version = $ver; Size = [int]($a.size / 1MB) }
        }
    }
    throw "no file matching $pattern in the releases of $repo"
}

$components = @(
    @{ Key = "GameVault"; Title = "Game Vault (the launcher)"; Prefix = "GamerDad.GameVault_"; Game = $true
       Get = { FromGitHub "skitzellez/xbox-game-vault" '^GameVault_.*x64\.appx$' } },
    # Original Xbox: xbased for Game Vault (Series X|S only, crazyriddler's emulator), the main one since 0.16.1.3203;
    # xemu stays as the backup for what xbased doesn't do yet
    @{ Key = "xbased"; Title = "xbased for Game Vault (original Xbox)"; Prefix = "GamerDad.xbased"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/xbased-GameVault" '^xbasedForGameVault_.*_x64\.appx$' } },
    @{ Key = "xemu"; Title = "xemu (original Xbox, backup)"; Prefix = "GamerDad.Xemu"; Game = $true
       Get = { FromGitHub "skitzellez/xemu-uwp" '^Xemu_.*x64\.appx$' } },
    # Xbox 360: Xenia for Game Vault (Series X|S only): our build of DanP's Xenia Canary port. It reads 360 games
    # from any USB drive through Game Vault and makes its own profile.
    @{ Key = "Xenia"; Title = "Xenia for Game Vault (Xbox 360)"; Prefix = "GamerDad.XeniaForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/Xenia-GameVault" '^XeniaForGameVault_.*_x64\.appx$' } },
    # Series X|S: our builds (any USB drive, saves on it). Xbox One: the original ones, built for its older CPU.
    @{ Key = "RetroArch"; Title = "RetroArch (PlayStation, cartridge and CD systems)"; Game = $true
       Prefix = $(if ($series) { "GamerDad.RetroArchForGameVault" } else { "1e4cf179-f3c2-404f-b9f3-cb2070a5aad8" })
       Get = { if ($series) { FromGitHub "skitzellez/RetroArch-GameVault" '^RetroArch-for-GameVault_.*x64\.appx$' }
               else { $r = FromGitHub "XboxEmulationHub/RetroArch" '^RetroArch-XboxOne-AllCores\.appx$'; $r.Version = ""; $r } } },
    # Dolphin for Game Vault: the Xbox Dolphin 1.1.9 with Game Vault's fix (games started from Game Vault no longer
    # crash back to Dev Home); its own link, so an original Dolphin installed by hand stays as it is.
    @{ Key = "Dolphin"; Title = "Dolphin for Game Vault (GameCube, Wii)"; Prefix = "GamerDad.DolphinForGameVault"; Game = $true
       Get = { FromGitHub "skitzellez/Dolphin-GameVault" '^DolphinForGameVault_.*_x64\.appx$' } },
    # Wii U: Cemu for Game Vault (Series X|S only): built on PrismFox67's Xbox port of Cemu (MPL-2.0)
    @{ Key = "Cemu"; Title = "Cemu for Game Vault (Wii U)"; Prefix = "GamerDad.CemuForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/Cemu-GameVault" '^CemuForGameVault_.*_x64\.appx$' } },
    # Flash games: Flash for Game Vault (Ruffle in the console's web engine), tested on Series X|S only
    @{ Key = "Flash"; Title = "Flash for Game Vault (Flash games)"; Prefix = "GamerDad.FlashForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/Flash-GameVault" '^FlashForGameVault_.*_x64\.appx$' } },
    # OpenBOR beat 'em ups: OpenBOR for Game Vault, tested on Series X|S only
    @{ Key = "OpenBOR"; Title = "OpenBOR for Game Vault (beat 'em up games)"; Prefix = "GamerDad.OpenBORForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/OpenBOR-GameVault" '^OpenBORForGameVault_.*_x64\.appx$' } },
    # Websites from Game Vault's WEB menu: Web for Game Vault (the console's web engine, played with the controller)
    @{ Key = "Web"; Title = "Web for Game Vault (websites in the WEB menu)"; Prefix = "GamerDad.WebForGameVault"
       Get = { FromGitHub "skitzellez/Web-GameVault" '^WebForGameVault_.*_x64\.appx$' } },
    # NAOMI, NAOMI 2 and Atomiswave arcade games: Flycast for Game Vault (NAOMI 2 at full speed, the BIOS found on
    # the games drive), tested on Series X|S only. Dreamcast games stay with Flycast below.
    @{ Key = "FlycastGV"; Title = "Flycast for Game Vault (NAOMI and Atomiswave arcade games)"; Prefix = "GamerDad.FlycastForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/Flycast-GameVault" '^FlycastForGameVault_.*_x64\.appx$' } },
    # PlayStation 3: RPCS3 for Game Vault (Series X|S only). Was only on the phone update page; owner 2026-11-13:
    # "add everything to the setup ... so its SUPER SIMPLE".
    @{ Key = "RPCS3"; Title = "RPCS3 for Game Vault (PlayStation 3)"; Prefix = "GamerDad.RPCS3ForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/RPCS3-GameVault" '^RPCS3ForGameVault_.*_x64\.appx$' } },
    # PlayStation Vita: Game Vault · PS Vita (our build of Vitox / Vita3K; Series X|S only), 2026-11-13
    @{ Key = "Vita"; Title = "Game Vault · PS Vita (PlayStation Vita)"; Prefix = "GamerDad.VitaForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/Vita-GameVault" '^VitaForGameVault_.*_x64\.appx$' } },
    # Pinball tables (.vpx): Game Vault · Visual Pinball (Visual Pinball X with PinMAME), tested on Series X|S only
    @{ Key = "VPinball"; Title = "Game Vault · Visual Pinball (pinball tables)"; Prefix = "GamerDad.VPinballForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/VPinball-GameVault" '^VPinballForGameVault_.*_x64\.appx$' } },
    # Sega Saturn: Game Vault · Ymir (our Xbox build of Ymir, GPL-3.0), tested on Series X|S only
    @{ Key = "Ymir"; Title = "Game Vault · Ymir (Sega Saturn)"; Prefix = "GamerDad.YmirForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/Ymir-GameVault" '^YmirForGameVault_.*_x64\.appx$' } },
    # Nintendo 3DS: Game Vault · Azahar (our Xbox build of Azahar, GPL-2.0), tested on Series X|S only
    @{ Key = "Azahar"; Title = "Game Vault · Azahar (Nintendo 3DS)"; Prefix = "GamerDad.AzaharForGameVault"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/Azahar-GameVault" '^AzaharForGameVault_.*_x64\.appx$' } },
    # PlayStation: DuckStation for Game Vault (our Xbox build of DuckStation's GPL-3.0 code), tested on Series X|S only
    @{ Key = "PS1"; Title = "DuckStation for Game Vault (PlayStation)"; Prefix = "GamerDad.GameVaultPS1"; Game = $true
       SeriesOnly = $true
       Get = { FromGitHub "skitzellez/PS1-GameVault" '^GameVaultPS1_.*_x64\.appx$' } },
    @{ Key = "XBSX2"; Title = "XBSX2 (PlayStation 2)"; Game = $true
       Prefix = $(if ($series) { "GamerDad.XBSX2ForGameVault" } else { "595c25f0-b370-4d7a-9b14-3027fbd69ecf" })
       Get = { if ($series) { FromGitHub "skitzellez/XBSX2-GameVault" '^XBSX2-for-GameVault_.*\.msixbundle$' }
               else { FromGitHub "XboxEmulationHub/XBSX2" 'SSE4\.msixbundle$' } } },
    # PSP: PPSSPP for Game Vault (our build of PPSSPP, GPL-2.0+), its own app next to the original PPSSPP
    @{ Key = "PPSSPP"; Title = "PPSSPP for Game Vault (PSP)"; Prefix = "GamerDad.PPSSPPForGameVault"; Game = $true
       Get = { FromGitHub "skitzellez/PPSSPP-GameVault" '^PPSSPPForGameVault_.*_x64\.appx$' } },
    @{ Key = "Flycast"; Title = "Flycast (Dreamcast)"; Prefix = "AF75D068-D5AC-3D3C-B52A-2791C2F3491A"; Game = $true
       Get = { FromGitHub "flyinghead/flycast" '^flycast-.*\.appx$' } },
    # Moonlight (TheElixZammuto/moonlight-xbox, GPL-3.0, not ours): streams games from a PC running Sunshine or
    # GeForce Experience. Its Dev Mode build also needs Microsoft's XAML runtime, which comes in the same release.
    @{ Key = "Moonlight"; Title = "Moonlight (stream games from your PC)"; Prefix = "50497EliaZammuto.MoonlightUWP"
       Get = { $pkg = '^moonlight-xbox-dx_.*_x64\.msixbundle$'; $xaml = '^Microsoft\.UI\.Xaml\..*\.appx$'
               $rel = Releases "TheElixZammuto/moonlight-xbox" | Where-Object { ($_.assets.name -match $pkg) -and ($_.assets.name -match $xaml) } |
                      Select-Object -First 1
               if (-not $rel) { throw "no Dev Mode build in the releases of TheElixZammuto/moonlight-xbox" }
               $a = $rel.assets | Where-Object { $_.name -match $pkg } | Select-Object -First 1
               $x = $rel.assets | Where-Object { $_.name -match $xaml } | Select-Object -First 1
               $ver = if ($a.name -match '(\d+(\.\d+)+)') { $Matches[1] } else { $rel.tag_name }
               @{ Url = $a.browser_download_url; Name = $a.name; Version = $ver; Size = [int]($a.size / 1MB)
                  Extra = @{ Url = $x.browser_download_url; Name = $x.name } } } }
)

# ---------------------------------------------------------------------------------------------------
Head "2. What will be installed"
$plan = @()
# the setup window asks twice (the list, then the install): what the first run read from GitHub is kept for an hour
$seenFile = Join-Path $work "releases-seen.json"
$seen = @{}
if ($Events -and $Only -ne "check" -and (Test-Path -LiteralPath $seenFile) -and (Get-Item -LiteralPath $seenFile).LastWriteTime -gt (Get-Date).AddHours(-1)) {
    try { foreach ($x in @(Json (Get-Content -LiteralPath $seenFile -Raw))) { if ($x.Series -eq [bool]$series) { $seen[$x.Key] = $x.Src } } } catch { $seen = @{} }
}
$found = @()
foreach ($c in $components) {
    if ($Skip -contains $c.Key) { Say ("   {0,-52} left out (-Skip)" -f $c.Title); continue }
    if ($c.SeriesOnly -and -not $series) { Say ("   {0,-52} needs an Xbox Series X|S" -f $c.Title) "DarkGray"; Ev "plan|$($c.Key)|series"; continue }
    try { $src = if ($seen[$c.Key]) { $seen[$c.Key] } else { & $c.Get } }
    catch { Say ("   {0,-52} cannot be checked: {1}" -f $c.Title, $_.Exception.Message) "Yellow"; Ev "plan|$($c.Key)|error"; continue }
    $found += @{ Key = $c.Key; Series = [bool]$series; Src = $src }
    $have = Installed $c.Prefix
    $haveVer = if ($have) { "{0}.{1}.{2}.{3}" -f $have.Version.Major, $have.Version.Minor, $have.Version.Build, $have.Version.Revision } else { "" }
    # "2.7" on the download page and "2.7.1.0" on the console are the same release
    $same = $have -and (($src.Version -eq "") -or $haveVer.StartsWith($src.Version))
    # a newer one than the download (a test build) stays: the console refuses an older version anyway
    if ($have -and -not $same) {
        try { if ([version]$haveVer -gt [version](($src.Version -replace '[^0-9.]', '') -replace '\.+$', '')) { $same = $true } } catch { }
    }
    if ($same -and ($Force -notcontains $c.Key)) {
        Say ("   {0,-52} already installed ({1})" -f $c.Title, $haveVer) "DarkGray"
        Ev "plan|$($c.Key)|same|$haveVer"
    } else {
        $what = if ($have) { "update $haveVer -> $($src.Version)" } else { "install $($src.Version)" }
        Say ("   {0,-52} {1}, {2} MB" -f $c.Title, $what, $src.Size) "White"
        Ev "plan|$($c.Key)|$(if ($have) { 'update' } else { 'new' })|$($src.Version)|$($src.Size)"
        $plan += @{ C = $c; Src = $src; New = -not $have }
    }
}
if ($Only -eq "check") {
    Set-Content -LiteralPath $seenFile -Value (ConvertTo-Json @($found) -Depth 6) -Encoding UTF8
    Ev "checked"
    exit 0
}
# Choose what to install. Windows: a small window with a tick box per app, all ticked; untick, then Install.
# If the window cannot open (no desktop, an old .NET), the same choice by typing numbers in this window.
# Game Vault itself is always installed when it is in the list: without the launcher nothing else starts.
function PickWindow($plan) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $bg = [Drawing.Color]::FromArgb(20, 24, 31); $card = [Drawing.Color]::FromArgb(30, 36, 46)
    $fg = [Drawing.Color]::FromArgb(236, 240, 245); $dim = [Drawing.Color]::FromArgb(140, 150, 165)
    $blue = [Drawing.Color]::FromArgb(47, 124, 246)
    $font = New-Object Drawing.Font("Segoe UI", 10)

    $f = New-Object Windows.Forms.Form
    $f.Text = "Game Vault Setup"; $f.BackColor = $bg; $f.ForeColor = $fg; $f.Font = $font
    $f.FormBorderStyle = "FixedDialog"; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.StartPosition = "CenterScreen"; $f.TopMost = $true; $f.AutoScaleMode = "Dpi"
    $f.ClientSize = New-Object Drawing.Size(620, 600)

    $h = New-Object Windows.Forms.Label
    $h.Text = "Choose What to Install"; $h.Font = New-Object Drawing.Font("Segoe UI Semibold", 16)
    $h.AutoSize = $true; $h.Location = New-Object Drawing.Point(24, 18)
    $s = New-Object Windows.Forms.Label
    $s.Text = "Untick what you don't want. Run the setup again to add more later."
    $s.ForeColor = $dim; $s.AutoSize = $true; $s.Location = New-Object Drawing.Point(26, 58)

    $list = New-Object Windows.Forms.Panel
    $list.Location = New-Object Drawing.Point(24, 90); $list.Size = New-Object Drawing.Size(572, 410)
    $list.BackColor = $card; $list.AutoScroll = $true

    $total = New-Object Windows.Forms.Label
    $total.ForeColor = $dim; $total.AutoSize = $true; $total.Location = New-Object Drawing.Point(26, 512)

    $boxes = @()
    $y = 10
    foreach ($p in $plan) {
        $cb = New-Object Windows.Forms.CheckBox
        $cb.Text = $p.C.Title; $cb.Checked = $true; $cb.AutoSize = $false
        $cb.Location = New-Object Drawing.Point(14, $y); $cb.Size = New-Object Drawing.Size(400, 26)
        $cb.Tag = $p; $cb.ForeColor = $fg; $cb.FlatStyle = "Flat"; $cb.Cursor = "Hand"
        $note = New-Object Windows.Forms.Label
        $note.ForeColor = $dim; $note.AutoSize = $false; $note.TextAlign = "MiddleRight"
        $note.Location = New-Object Drawing.Point(410, $y); $note.Size = New-Object Drawing.Size(130, 26)
        $kind = if ($p.New) { "New" } else { "Update" }
        $note.Text = "$kind  $($p.Src.Size) MB"
        if ($p.C.Key -eq "GameVault") { $cb.AutoCheck = $false; $cb.Cursor = "Default"; $note.Text = "Always Installed" }
        $list.Controls.Add($cb); $list.Controls.Add($note)
        $boxes += $cb
        $y += 32
    }
    $count = {
        $on = @($boxes | Where-Object { $_.Checked })
        $mb = ($on | ForEach-Object { [int]$_.Tag.Src.Size } | Measure-Object -Sum).Sum
        $total.Text = "{0} of {1} selected, about {2:N0} MB" -f $on.Count, $boxes.Count, $mb
        $go.Enabled = $on.Count -gt 0
    }

    function Btn($text, $x, $w, $accent) {
        $b = New-Object Windows.Forms.Button
        $b.Text = $text; $b.FlatStyle = "Flat"; $b.Cursor = "Hand"
        $b.Location = New-Object Drawing.Point($x, 548); $b.Size = New-Object Drawing.Size($w, 36)
        $b.FlatAppearance.BorderColor = if ($accent) { $blue } else { $dim }
        $b.BackColor = if ($accent) { $blue } else { $bg }; $b.ForeColor = $fg
        $b
    }
    $all = Btn "Select All" 24 110 $false
    $none = Btn "Select None" 144 110 $false
    $cancel = Btn "Cancel" 366 110 $false
    $go = Btn "Install" 486 110 $true
    $all.Add_Click({ foreach ($b in $boxes) { if ($b.AutoCheck) { $b.Checked = $true } } })
    $none.Add_Click({ foreach ($b in $boxes) { if ($b.AutoCheck) { $b.Checked = $false } } })
    $cancel.DialogResult = "Cancel"; $go.DialogResult = "OK"
    $f.AcceptButton = $go; $f.CancelButton = $cancel
    foreach ($b in $boxes) { $b.Add_CheckedChanged($count) }
    & $count
    $f.Controls.AddRange(@($h, $s, $list, $total, $all, $none, $cancel, $go))
    $f.Add_Shown({ $f.Activate(); $go.Focus() })

    $r = $f.ShowDialog()
    $keys = @($boxes | Where-Object { $_.Checked } | ForEach-Object { $_.Tag.C.Key })
    $f.Dispose()
    if ($r -ne "OK") { return ,@() }
    return ,$keys
}

function PickTyped($plan) {
    $pickable = @($plan | Where-Object { $_.C.Key -ne "GameVault" })
    Say ""
    for ($i = 0; $i -lt $pickable.Count; $i++) { Say ("   {0,2}. {1}" -f ($i + 1), $pickable[$i].C.Title) "White" }
    if ($plan | Where-Object { $_.C.Key -eq "GameVault" }) { Say "   Game Vault (the launcher) is always installed." "DarkGray" }
    while ($true) {
        $s = (Read-Host "Type the numbers you want, like 1,3,5 or 2-6 (Enter = all, N = none)").Trim()
        if (-not $s) { return ,@($plan | ForEach-Object { $_.C.Key }) }
        if ($s -match '^[nN]') { return ,@() }
        $want = @(); $bad = $false
        foreach ($part in ($s -split '[,; ]+' | Where-Object { $_ })) {
            if ($part -match '^(\d+)-(\d+)$') { $want += [int]$Matches[1]..[int]$Matches[2] }
            elseif ($part -match '^\d+$') { $want += [int]$part }
            else { $bad = $true }
        }
        if ($bad -or ($want | Where-Object { $_ -lt 1 -or $_ -gt $pickable.Count })) {
            Say "   Please use numbers from 1 to $($pickable.Count)." "Yellow"; continue
        }
        return ,(@("GameVault") + @($want | ForEach-Object { $pickable[$_ - 1].C.Key }))
    }
}

if ($plan.Count -and -not $Yes) {
    Say ""
    $keep = $null
    try {
        Say "   A window opened: tick the ones you want, then click Install." "White"
        $keep = PickWindow $plan
    } catch {
        Say "   (the choice window could not open: $($_.Exception.Message))" "DarkGray"
        $keep = PickTyped $plan
    }
    # Cancel (or N) installs nothing at all, Game Vault included
    $plan = @($plan | Where-Object { $keep -contains $_.C.Key })
    if ($plan.Count) {
        Say "   Installing:" "White"
        foreach ($p in $plan) { Say "      $($p.C.Title)" "White" }
        Say "   Anything left out can be added later: run this setup again." "DarkGray"
    } else { Say "   Nothing chosen, so nothing is installed." "Yellow" }
}

# The Visual C++ runtime package every one of these apps depends on. It comes inside PPSSPP's official
# download (signed by Microsoft); the console keeps one copy for all apps.
$vclibs = $null
function VcLibs {
    if ($script:vclibs) { return $script:vclibs }
    # the newer runtime first (14.0.33519, Windows SDK copy kept on its own release): XBSX2 2.0.9.14+ needs it, and
    # PPSSPP's copy is the older 14.0.30704 (the PS2 update was refused on consoles that only had that one)
    try {
        $script:vclibs = Fetch "https://github.com/skitzellez/xbox-game-vault/releases/download/runtime-vclibs/Microsoft.VCLibs.x64.14.00.appx" "Microsoft.VCLibs.x64.14.00-33519.appx"
        return $script:vclibs
    } catch { Say "   (the newer runtime could not be downloaded; using PPSSPP's copy)" }
    # the original PPSSPP's download (not installed any more: Game Vault has its own PPSSPP)
    $tag = ((Releases "hrydgard/ppsspp") | Where-Object { -not $_.prerelease } | Select-Object -First 1).tag_name -replace '^v', ''
    $pp = @{ Url = "https://www.ppsspp.org/files/$($tag -replace '\.', '_')/ppsspp_uwp.zip"; Name = "ppsspp_uwp_$tag.zip" }
    $dir = Unpack (Fetch $pp.Url $pp.Name)
    $script:vclibs = (Get-ChildItem -LiteralPath $dir -Recurse -Filter "Microsoft.VCLibs.x64*.appx" | Where-Object { $_.FullName -match '\\x64\\' } | Select-Object -First 1).FullName
    return $script:vclibs
}
function Unpack($zip) {
    $dir = "$zip.files"
    if (-not (Test-Path -LiteralPath $dir)) { Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force }
    return $dir
}

function InstallPackage($file, [string[]]$dependencies) {   # the runtime packages it needs go with it
    $tok = Token
    $form = @("-F", "f=@$file")
    $i = 0
    foreach ($d in $dependencies) { if ($d) { $form += @("-F", "dep$(if ($i) { $i })=@$d"); $i++ } }
    $name = [uri]::EscapeDataString((Split-Path -Leaf $file))
    Portal -m 1800 -H "X-CSRF-Token: $tok" -H "Expect:" @form "$B/api/app/packagemanager/package?package=$name" -o NUL
    for ($i = 0; $i -lt 300; $i++) {
        Start-Sleep -Seconds 2
        $s = Portal "$B/api/app/packagemanager/state"
        if (-not $s -or $s -match 'in progress') { continue }
        try { return (Json $s) } catch { return @{ Success = $false; Reason = "$s" } }
    }
    return @{ Success = $false; Reason = "the console did not finish within ten minutes" }
}

Head "3. Installing"
$failed = @()
if (-not $plan.Count) { Say "   nothing to install" "DarkGray" }
$firstStart = @()   # new installs to start once (below)
$fresh = @()        # apps this run installed for the first time
foreach ($p in $plan) {
    $c = $p.C; $src = $p.Src
    Say " - $($c.Title)" "White"
    Ev "download|$($c.Key)|$($src.Name)"
    try {
        $file = Fetch $src.Url $src.Name
        if ($src.Zip) {
            # the package inside the download, not the runtime packages in its Dependencies folder
            $file = (Get-ChildItem -LiteralPath (Unpack $file) -Recurse -File |
                     Where-Object { $_.Extension -match '^\.(msix|msixbundle|appx)$' -and $_.FullName -notmatch 'Dependencies' } |
                     Select-Object -First 1).FullName
            if (-not $file) { throw "no package found inside the download" }
        }
        Say "   sending to the console and installing (large ones take a few minutes)"
        Ev "send|$($c.Key)"
        $deps = @(VcLibs)
        if ($src.Extra) { $deps += Fetch $src.Extra.Url $src.Extra.Name }   # Moonlight: the XAML runtime
        $r = InstallPackage $file $deps
        # believe the console's package list, not only its answer
        if ($r.Success -and (Installed $c.Prefix)) {
            Say "   done" "Green"
            Ev "ok|$($c.Key)"
            # every emulator Game Vault starts (Game Vault itself is started at the end)
            if ($c.Game -and $c.Key -ne "GameVault") { $firstStart += $c }
            if ($p.New) { $fresh += $c.Key }
        }
        else { Say "   FAILED: $($r.Reason) $($r.CodeText)" "Red"; $failed += $c.Title; Ev "fail|$($c.Key)|$($r.Reason)" }
    } catch { Say "   FAILED: $($_.Exception.Message)" "Red"; $failed += $c.Title; Ev "fail|$($c.Key)|$($_.Exception.Message)" }
}

function StartApp($p) {
    $tok = Token
    Portal -X POST -H "X-CSRF-Token: $tok" -H "Content-Length: 0" "$B/api/taskmanager/app?appid=$(B64 $p.PackageRelativeId)&package=$(B64 $p.PackageFullName)" -o NUL
}
function StopApp($p) {
    $tok = Token
    Portal -X DELETE -H "X-CSRF-Token: $tok" "$B/api/taskmanager/app?package=$(B64 $p.PackageFullName)" -o NUL
}
function B64($s) { [uri]::EscapeDataString([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($s))) }
# $false only when the console lists the app for its own DefaultAccount and no player account
function ReadyForPlayer($p) {
    $users = @($p.RegisteredUsers)
    if (-not $p.RegisteredUsers) { return $true }
    return [bool]($users | Where-Object { $_.UserDisplayName -notmatch 'DefaultAccount$' })
}

# A Device Portal install is ready only for the console's own account until the app is started once; until then
# Game Vault cannot start it for the player (the console says 0x80070002). One start through the portal does it.
# Also every emulator that was ALREADY on the console but is still only the console's own (an install by an older
# setup, the old hourly PC update or a phone; 11-25 the owner's Flash, OpenBOR and Visual Pinball showed as "not installed").
foreach ($c in $components) {
    if (-not $c.Game -or $c.Key -eq "GameVault" -or ($firstStart | Where-Object { $_.Key -eq $c.Key })) { continue }
    $p = Installed $c.Prefix
    if ($p -and -not (ReadyForPlayer $p)) { $firstStart += $c }
}
Ev "starting|$($firstStart.Count)"
foreach ($c in $firstStart) {
    $p = Installed $c.Prefix
    if (-not $p) { continue }
    Say "   starting $($c.Title) once so the console makes it ready for you" "DarkGray"
    StartApp $p
    Start-Sleep -Seconds 10
    StopApp $p
}


# Game Vault's Install Emulators button (press RT in Game Vault): the console lets an app install others only after
# this one setting, made from a PC. Game Vault alone gets it. Without it everything else works as before.
function InstallButton {
    $gv = Installed "GamerDad.GameVault_"
    if (-not $gv) { return }
    $n = $gv.PackageFullName -split '_'
    $askFile = Join-Path $env:TEMP "gamevault-ask.cmd"
    $ok = $false
    try {
        $dev = Json (Portal -m 15 "$B/ext/smb/developerfolder")
        $ssh = Join-Path $env:SystemRoot "System32\OpenSSH\ssh.exe"
        if (-not (Test-Path -LiteralPath $ssh)) { $ssh = (Get-Command ssh.exe -ErrorAction Stop).Source }
        # the console's own password goes over in the environment, never in a file or on a command line
        [IO.File]::WriteAllText($askFile, "@powershell -NoProfile -Command `"[Console]::Out.Write(`$env:GV_ASK)`"`r`n")
        $i = New-Object Diagnostics.ProcessStartInfo $ssh
        $i.Arguments = "-o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL -o LogLevel=ERROR -o ConnectTimeout=10 " +
            "-o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 $($dev.Username)@$Console " +
            "`"CheckNetIsolation LoopbackExempt -a -n=$($n[0])_$($n[-1])`""
        $i.UseShellExecute = $false; $i.CreateNoWindow = $true
        $i.RedirectStandardInput = $true; $i.RedirectStandardOutput = $true
        $i.EnvironmentVariables["GV_ASK"] = $dev.Password
        $i.EnvironmentVariables["SSH_ASKPASS"] = $askFile
        $i.EnvironmentVariables["SSH_ASKPASS_REQUIRE"] = "force"
        $i.EnvironmentVariables["DISPLAY"] = "gamevault:0"
        $run = [Diagnostics.Process]::Start($i)
        $run.StandardInput.Close()
        if ($run.WaitForExit(40000)) { $ok = $run.ExitCode -eq 0 } else { $run.Kill() }
    } catch { }
    Remove-Item -LiteralPath $askFile -Force -ErrorAction SilentlyContinue
    Ev "button|$(if ($ok) { 'ok' } else { 'no' })"
    if ($ok) { Say "   Game Vault's Install Emulators button is on: press RT in Game Vault to install or update emulators" "Green" }
    else { Say "   Game Vault's Install Emulators button could not be turned on; your phone and this setup still work" "Yellow" }
}
InstallButton

# ---------------------------------------------------------------------------------------------------
# Files into an app's own folder on the console.
function Enc($path) { ($path -split '\\' | ForEach-Object { [uri]::EscapeDataString($_) }) -join '%5C' }
$script:made = @{}
function MakeDir($pfn, $path) {      # \LocalState\a\b, one level at a time
    $parts = $path.TrimStart('\') -split '\\'
    for ($i = 1; $i -lt $parts.Count; $i++) {
        $parent = '\' + ($parts[0..($i - 1)] -join '\'); $key = "$pfn|$parent\$($parts[$i])"
        if ($script:made[$key]) { continue }
        $tok = Token
        Portal -X POST -H "X-CSRF-Token: $tok" -H "Content-Length: 0" "$B/api/filesystem/apps/folder?knownfolderid=LocalAppData&packagefullname=$pfn&path=$(Enc $parent)&newfoldername=$([uri]::EscapeDataString($parts[$i]))" -o NUL
        $script:made[$key] = $true
    }
}
function PutFile($pfn, $dir, $file, $as) {
    MakeDir $pfn $dir
    $tmp = Join-Path $work "upload"; New-Item -ItemType Directory -Force $tmp | Out-Null
    $copy = Join-Path $tmp $as; Copy-Item -LiteralPath $file $copy -Force
    $tok = Token
    # quoted: a comma or semicolon in the name would cut it up
    $code = Portal -m 600 -H "X-CSRF-Token: $tok" -H "Expect:" -F "f=@`"$($copy -replace '\\', '/')`"" "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$pfn&path=$(Enc $dir)" -o NUL -w "%{http_code}"
    Remove-Item -LiteralPath $copy
    return $code -eq "200"
}
function Md5($file) { (Get-FileHash -LiteralPath $file -Algorithm MD5).Hash.ToLower() }

function Items($pfn, $dir) {
    $j = Json (Portal -m 60 "$B/api/filesystem/apps/files?knownfolderid=LocalAppData&packagefullname=$pfn&path=$(Enc $dir)")
    if ($j -and $j.Items) { return @($j.Items) }
    return @()
}
# Copies folders and files of an app's LocalState into another app's, leaving alone what the new one has.
# Settings files get the old package's folder names replaced by the new one's.
function CopyAppData($from, $to, [string[]]$names) {
    $tmp = Join-Path $work "move"; New-Item -ItemType Directory -Force $tmp | Out-Null
    $oldFam = $from.PackageFamilyName; $newFam = $to.PackageFamilyName
    $count = 0
    $queue = New-Object System.Collections.Queue
    foreach ($i in (Items $from.PackageFullName '\LocalState')) {
        if ($names -contains $i.Name) { $queue.Enqueue(@('\LocalState', $i)) }
    }
    $have = @{}
    while ($queue.Count) {
        $dir, $i = $queue.Dequeue()
        $path = "$dir\$($i.Name)"
        if ($i.Type -band 16) {
            MakeDir $to.PackageFullName $path
            foreach ($c in (Items $from.PackageFullName $path)) { $queue.Enqueue(@($path, $c)) }
            continue
        }
        if (-not $have.ContainsKey($dir)) { $have[$dir] = @((Items $to.PackageFullName $dir) | ForEach-Object { $_.Name.ToLower() }) }
        if ($have[$dir] -contains $i.Name.ToLower()) { continue }
        $f = Join-Path $tmp $i.Name
        Portal -m 1800 "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$($from.PackageFullName)&filename=$([uri]::EscapeDataString($i.Name))&path=$(Enc $dir)" -o $f
        if ($i.Name -match '\.(cfg|ini|opt|lpl|rmp)$' -and $oldFam -and $newFam) {
            $t = [IO.File]::ReadAllText($f); [IO.File]::WriteAllText($f, $t.Replace($oldFam, $newFam), (New-Object Text.UTF8Encoding $false))
        }
        $tok = Token
        $code = Portal -m 1800 -H "X-CSRF-Token: $tok" -H "Expect:" -F "f=@`"$($f -replace '\\', '/')`"" "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$($to.PackageFullName)&path=$(Enc $dir)" -o NUL -w "%{http_code}"
        Remove-Item -LiteralPath $f -ErrorAction SilentlyContinue
        if ($code -eq "200") { $count++ } else { Say "   could not copy $path" "Yellow" }
    }
    return $count
}
# Only into a new app this run installed for the first time: one already in use keeps its own settings (they
# would be replaced by the old app's). A mark in the new app's own storage says it was done, so a second
# computer or a cleared cache never does it again. The new app's storage exists once it has run; its first
# settings file makes way for the old one.
#
# Every app gets a line saying what happened: the step used to print its heading and nothing else when there was
# nothing to move, and a player thought he had deleted his RetroArch files by accident (YouTube 11-24). An app
# installed by an earlier run (or updated by Game Vault itself) still gets the old app's files once, but then
# only the ones it does not have: its own settings stay.
function MoveOver($key, $oldPrefix, $newPrefix, $title, $settingsDir, $settingsFile, [string[]]$names) {
    $new = Installed $newPrefix
    if (-not $new) { return }   # not chosen in this setup
    $old = Installed $oldPrefix
    if (-not $old) { Say " - ${title}: the original app is not on this console, nothing to move" "DarkGray"; return }
    # Moved over before: the old app is looked at again, but only files the new app does not have yet are added
    # (memory cards, states and cheats a player made in the old app since then). Nothing of the new app's is
    # replaced. (Discord 11-24: a player kept using the original XBSX2 and wanted those files in ours too.)
    if (Items $new.PackageFullName '\LocalState' | Where-Object { $_.Name -eq "gamevault-moved.txt" }) {
        Say " - ${title}: moved over before; adding anything new from the original app"
        $n = CopyAppData $old $new $names
        Ev "moved|$key|$n"
        if ($n) { Say "   $n new files copied from the original app (your files in the new app were kept)" "Green" }
        else { Say "   nothing new in the original app" "DarkGray" }
        return
    }
    Say " - $title"
    $isFresh = $fresh -contains $key
    if (-not (Items $new.PackageFullName '\LocalState').Count) {
        StartApp $new; Start-Sleep -Seconds 12; StopApp $new; Start-Sleep -Seconds 2
        $isFresh = $true   # never started: nothing of its own to keep
    }
    if ($isFresh) {
        $tok = Token
        Portal -X DELETE -H "X-CSRF-Token: $tok" "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$($new.PackageFullName)&filename=$settingsFile&path=$(Enc $settingsDir)" -o NUL
    }
    $n = CopyAppData $old $new $names
    Ev "moved|$key|$n"
    if ($n) {
        Say "   $n files copied from the original app (it stays installed; you can remove it in Dev Home)" "Green"
        if (-not $isFresh) { Say "   (your settings in the new app were kept; only files it did not have were added)" "DarkGray" }
    } else { Say "   the original app had nothing to copy (no saves, states, settings or BIOS files)" "DarkGray" }
    $done = Join-Path $work "moved-$newPrefix.txt"
    Set-Content -LiteralPath $done -Value (Get-Date)
    PutFile $new.PackageFullName '\LocalState' $done "gamevault-moved.txt" | Out-Null
}
if ($series) {
    Head "3b. Moving over what the original apps had"
    MoveOver "RetroArch" "1e4cf179-f3c2-404f-b9f3-cb2070a5aad8" "GamerDad.RetroArchForGameVault" "RetroArch: settings, saves, states, BIOS files" '\LocalState' "retroarch.cfg" @("retroarch.cfg", "config", "saves", "states", "system", "playlists")
    MoveOver "XBSX2" "595c25f0-b370-4d7a-9b14-3027fbd69ecf" "GamerDad.XBSX2ForGameVault" "XBSX2: settings, BIOS files, memory cards, states, cheats" '\LocalState\inis' "PCSX2.ini" @("inis", "bios", "memcards", "sstates", "gamesettings", "inputprofiles", "cheats", "cheats_ws", "patches")
}
# every console: Dolphin for Game Vault takes the place of the original Dolphin (memory cards, Wii saves, states)
MoveOver "Dolphin" "3143e227-cbe5-41c4-aaa9-cf40132a1b22" "GamerDad.DolphinForGameVault" "Dolphin: settings, memory cards, Wii saves, states" '\LocalState\Config' "Dolphin.ini" @("Config", "GC", "Wii", "StateSaves", "GameSettings")

Head "4. BIOS files"
$ra = (Installed $(if ($series) { "GamerDad.RetroArchForGameVault" } else { "1e4cf179-f3c2-404f-b9f3-cb2070a5aad8" })).PackageFullName
$xbsx2 = (Installed $(if ($series) { "GamerDad.XBSX2ForGameVault" } else { "595c25f0-b370-4d7a-9b14-3027fbd69ecf" })).PackageFullName
$flycast = (Installed "AF75D068-D5AC-3D3C-B52A-2791C2F3491A").PackageFullName
$flycastGV = (Installed "GamerDad.FlycastForGameVault").PackageFullName   # ours: NAOMI / Atomiswave
$xemu = (Installed "GamerDad.Xemu").PackageFullName
$vault = (Installed "GamerDad.GameVault_").PackageFullName
$sys = '\LocalState\system'
$status = @{}       # what Game Vault is told: system -> what is there

if (-not $BiosFolder) {
    Say "Some systems need BIOS files that are copyrighted and must come from consoles you own: PlayStation 2,"
    Say "Saturn and Sega CD. PlayStation and the original Xbox get free replacements (Xbox: offline play only;"
    Say "your own Xbox boot ROM and BIOS add online play)."
    Say "If you have such files, type the folder or drive ON THIS PC they are in (a USB stick plugged into this PC,"
    Say "for example E:). Every folder inside it is searched too, so the drive letter alone is enough."
    # (a player typed E:\Xemu, the folder on his drive as he knew it from the Xbox, and it was skipped: YouTube 11-24)
    $drives = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.Root -match '^[A-Z]:\\$' } |
                ForEach-Object { $_.Root.Substring(0, 2) })
    if ($drives.Count) { Say "Drives on this PC: $($drives -join '  ')" "DarkGray" }
    for ($try = 1; $try -le 3; $try++) {
        $BiosFolder = (Read-Host "Folder or drive to search, or just Enter to skip").Trim().Trim('"')
        if ($BiosFolder -match '^[A-Za-z]:?$') { $BiosFolder = $BiosFolder.Substring(0, 1) + ":\" }
        if (-not $BiosFolder -or (Test-Path -LiteralPath $BiosFolder)) { break }
        $drive = if ($BiosFolder -match '^[A-Za-z]:') { $BiosFolder.Substring(0, 2) + "\" } else { "" }
        if ($drive -and (Test-Path -LiteralPath $drive)) {
            Say "   $BiosFolder is not on this PC, but $drive is: type $($drive.TrimEnd('\')) to search the whole drive" "Yellow"
        } else { Say "   $BiosFolder is not on this PC (it has to be plugged into this PC, not the Xbox)" "Yellow" }
    }
}
if ($BiosFolder -eq 'none') { $BiosFolder = '' }   # Game Vault Setup.exe: the player chose no BIOS folder
if ($BiosFolder -match '^[A-Za-z]:?$') { $BiosFolder = $BiosFolder.Substring(0, 1) + ":\" }

# name on your drive (lower case) -> where it goes. Names are the ones the emulators look for.
$byName = @{
    "scph1001.bin" = @("ps1"); "scph5500.bin" = @("ps1"); "scph5501.bin" = @("ps1"); "scph5502.bin" = @("ps1"); "scph7001.bin" = @("ps1")
    "sega_101.bin" = @("saturn"); "mpr-17933.bin" = @("saturn"); "saturn_bios.bin" = @("saturn")
    "bios_cd_u.bin" = @("segacd"); "bios_cd_e.bin" = @("segacd"); "bios_cd_j.bin" = @("segacd")
    "32x_g_bios.bin" = @("32x"); "32x_m_bios.bin" = @("32x"); "32x_s_bios.bin" = @("32x")
    "gba_bios.bin" = @("gba"); "gbc_bios.bin" = @("gbc"); "gb_bios.bin" = @("gb"); "bios.gg" = @("gamegear")
    "bios7.bin" = @("ds"); "bios9.bin" = @("ds"); "firmware.bin" = @("ds")
    "5200.rom" = @("atari5200"); "7800 bios (u).rom" = @("atari7800"); "lynxboot.img" = @("lynx"); "syscard3.pce" = @("pcenginecd")
    "dc_boot.bin" = @("dreamcast"); "dc_flash.bin" = @("dreamcast")
}
$found = 0
if ($BiosFolder -and $BiosFolder -ne "none" -and (Test-Path -LiteralPath $BiosFolder)) {
    Say "   searching $BiosFolder"
    $files = if ($BiosList) { Get-Content -LiteralPath $BiosList -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { Get-Item -LiteralPath $_ -ErrorAction SilentlyContinue } }
             else { Get-ChildItem -LiteralPath $BiosFolder -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -le 16MB } }
    foreach ($f in $files) {
        $low = $f.Name.ToLower(); $ok = $null; $what = $null
        # arcade BIOS sets for Flycast (NAOMI, NAOMI 2, Atomiswave): it looks for them in its own data folder only,
        # under these names ("naomibios.zip" as some packs call it goes in as naomi.zip)
        $arcade = @{ "naomi.zip" = "naomi.zip"; "naomibios.zip" = "naomi.zip"; "naomi2.zip" = "naomi2.zip"; "awbios.zip" = "awbios.zip" }
        if ($arcade.ContainsKey($low) -and ($flycast -or $flycastGV -or $ra)) {
            $as = $arcade[$low]; $what = "$($f.Name)  ->  Flycast ($as)"
            $ok = $true
            if ($flycast) { $ok = PutFile $flycast '\LocalState\data' $f.FullName $as }
            if ($flycastGV) { $ok = (PutFile $flycastGV '\LocalState\data' $f.FullName $as) -or $ok }
            if ($ra) { PutFile $ra "$sys\dc" $f.FullName $as | Out-Null }
            if ($ok) { $status[$(if ($as -eq "awbios.zip") { "atomiswave" } else { "naomi" })] = "yes" }
        } elseif ($byName.ContainsKey($low) -and $ra) {
            $system = $byName[$low][0]; $what = "$($f.Name)  ->  RetroArch ($system)"
            $dir = if ($system -eq "dreamcast") { "$sys\dc" } else { $sys }
            $ok = PutFile $ra $dir $f.FullName $f.Name
            if ($system -eq "dreamcast" -and $flycast) { PutFile $flycast '\LocalState\data' $f.FullName $f.Name | Out-Null }
            if ($ok) { $status[$system] = "yes" }
        } elseif ($f.Length -eq 4194304 -and $low -match 'scph|ps2' -and $low -match '\.bin$' -and $xbsx2) {
            $what = "$($f.Name)  ->  XBSX2 (PlayStation 2)"; $ok = PutFile $xbsx2 '\LocalState\bios' $f.FullName $f.Name
            if ($ok) { $status["ps2"] = "yes" }
        } elseif ($f.Length -eq 512 -and $xemu -and (Md5 $f.FullName) -eq "d49c52a4102f6df7bcf8d0617ac475ed") {
            $what = "$($f.Name)  ->  xemu (Xbox boot ROM)"; $ok = PutFile $xemu '\LocalState\xemu\xemu' $f.FullName "mcpx_1.0.bin"
            if ($ok) { $status["xboxmcpx"] = "yes" }
        } elseif (@(262144, 524288, 1048576) -contains $f.Length -and $low -match '\.(bin|rom)$' -and $xemu -and
                  ($low -match 'complex|cromwell|evox|xbox|4627|4034|4817|5101|5530|5713|5838|xecuter' -or $f.DirectoryName -match 'xbox|xemu') -and
                  $low -notmatch '^(scph|sega|mpr-|saturn|bios_cd|dc_)|spiritboot|oxos|bios_v0.|bios_1.6_v0.' -and -not $status["xboxbios"]) {
            $what = "$($f.Name)  ->  xemu (Xbox BIOS)"; $ok = PutFile $xemu '\LocalState\xemu\xemu' $f.FullName "bios.bin"
            if ($ok) { $status["xboxbios"] = "yes" }
        }
        if ($what) { Ev "bios|$($f.Name)|$(if ($ok) { 'ok' } else { 'no' })"; $found++; if ($ok) { Say "   $what" "Green" } else { Say "   $what  FAILED" "Red" } }
    }
    if (-not $found) { Say "   no BIOS files recognised there (they are found by the names the emulators expect)" "Yellow" }
} elseif ($BiosFolder -and $BiosFolder -ne "none") {
    Say "   $BiosFolder does not exist; skipped" "Yellow"
}

# Flycast's arcade buttons (NAOMI, Atomiswave): its own layout leaves the cabinet's Test button unset and puts
# Service on the Xbox button, which the console keeps - a first NAOMI start sat in the board's System Menu with no
# way out (2026-11-07). Ours: L3 Test, View Coin, R3 Flycast's menu, the rest as Flycast has them. Only when the
# player has no arcade layout of their own; the name is the one Flycast gives every Xbox controller.
if ($flycast) {
    $layout = "SDL_Xbox One Game Controller_arcade.cfg"
    $have = Json (Portal "$B/api/filesystem/apps/files?knownfolderid=LocalAppData&packagefullname=$flycast&path=$(Enc '\LocalState\mappings')")
    if (-not ($have -and ($have.Items | Where-Object { $_.Name -eq $layout }))) {
        $src = Join-Path $here "files\flycast-arcade.cfg"
        if ((Test-Path -LiteralPath $src) -and (PutFile $flycast '\LocalState\mappings' $src $layout)) {
            Say "   Flycast arcade buttons: L3 Test, View Coin, R3 menu" "Green"
        }
    }
}

# PlayStation: the free OpenBIOS (PCSX-Redux project, MIT licence) unless a real BIOS was just installed.
if ($ra -and -not $status["ps1"]) {
    $ob = Join-Path $here "files\openbios.bin"; $opt = Join-Path $here "files\SwanStation.opt"
    if ((Test-Path -LiteralPath $ob) -and (PutFile $ra $sys $ob "openbios.bin") -and (PutFile $ra '\LocalState\config\SwanStation' $opt "SwanStation.opt")) {
        Say "   PlayStation: free OpenBIOS installed (no file of yours needed)" "Green"
        $status["ps1"] = "openbios"
    } else { Say "   PlayStation: the free OpenBIOS could not be installed" "Yellow" }
}
# ScummVM: the engine data files and themes the libretro ScummVM core needs (free, from libretro's own server).
# Without them some games stop at "Unable to locate the ... engine data file". The marker file says which
# pack is installed, so it is uploaded once.
$scummUrl = "https://buildbot.libretro.com/assets/system/ScummVM.zip"
if ($ra) {
    $mark = Join-Path $work "scummvm-mark.tmp"; Remove-Item -LiteralPath $mark -ErrorAction SilentlyContinue
    $code = Portal -m 60 "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$ra&filename=gamevault-scummvm.txt&path=$(Enc "$sys\scummvm")" -o $mark -w "%{http_code}"
    if ($code -ne "200") {
        try {
            $dir = Unpack (Fetch $scummUrl "ScummVM.zip")
            $files = Get-ChildItem -LiteralPath (Join-Path $dir "scummvm") -Recurse -File
            $ok = 0
            foreach ($f in $files) {
                $rel = $f.DirectoryName.Substring((Join-Path $dir "scummvm").Length)
                if (PutFile $ra "$sys\scummvm$rel" $f.FullName $f.Name) { $ok++ }
            }
            $note = Join-Path $work "gamevault-scummvm.txt"; Set-Content -LiteralPath $note -Value $scummUrl
            if ($ok -eq $files.Count -and (PutFile $ra "$sys\scummvm" $note "gamevault-scummvm.txt")) {
                Say "   ScummVM: engine data installed ($ok files)" "Green"
            } else { Say "   ScummVM: only $ok of $($files.Count) engine data files could be installed" "Yellow" }
        } catch { Say "   ScummVM: engine data could not be downloaded ($_)" "Yellow" }
    }
}
if ($xemu -and -not $status["xboxmcpx"]) {
    Say "   Original Xbox: games play with the free BIOS that comes with xemu (offline only). For online play,"
    Say "   put your own boot ROM and BIOS on the games USB drive; Game Vault picks them up by itself."
}

# Tell Game Vault. Lines of system=value; a system that is not listed keeps what an earlier run said.
if ($vault) {
    $old = @{}
    $tmpOld = Join-Path $work "bios_old.txt"
    Portal "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$vault&filename=bios.txt&path=%5CLocalState" -o $tmpOld
    if (Test-Path -LiteralPath $tmpOld) {
        foreach ($l in Get-Content -LiteralPath $tmpOld) { if ($l -match '^([a-z0-9]+)=([a-z]+)$') { $old[$Matches[1]] = $Matches[2] } }
    }
    foreach ($k in $status.Keys) { $old[$k] = $status[$k] }
    $bios = Join-Path $work "bios.txt"
    Set-Content -LiteralPath $bios -Value (($old.Keys | Sort-Object | ForEach-Object { "$_=$($old[$_])" }) -join "`n") -Encoding ascii
    if (PutFile $vault '\LocalState' $bios "bios.txt") { Say "   Game Vault told what is installed" "DarkGray" }
}

# ---------------------------------------------------------------------------------------------------
Head "5. Controllers"
# XBSX2 (PlayStation 2) writes its first settings file with no buttons assigned (seen with 2.0.9.1): nothing
# on the controller does anything in a game. Its settings file gets the usual layout for two controllers
# here: A = Cross, B = Circle, X = Square, Y = Triangle, Menu = Start, View = Select. (Pressing both sticks
# in opens XBSX2's own menu; that one it sets up by itself.)
function GetText($pfn, $dir, $name) {
    $f = Join-Path $work "fetched.tmp"
    if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f }
    $code = Portal -m 60 "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$pfn&filename=$([uri]::EscapeDataString($name))&path=$(Enc $dir)" -o $f -w "%{http_code}"
    if ($code -ne "200" -or -not (Test-Path -LiteralPath $f)) { return $null }
    return [IO.File]::ReadAllText($f)
}
function PadButtons($n) {
    $names = "Up=DPadUp", "Right=DPadRight", "Down=DPadDown", "Left=DPadLeft", "Triangle=FaceNorth", "Circle=FaceEast",
             "Cross=FaceSouth", "Square=FaceWest", "Select=Back", "Start=Start", "L1=LeftShoulder", "L2=+LeftTrigger",
             "R1=RightShoulder", "R2=+RightTrigger", "L3=LeftStick", "R3=RightStick", "LUp=-LeftY", "LRight=+LeftX",
             "LDown=+LeftY", "LLeft=-LeftX", "RUp=-RightY", "RRight=+RightX", "RDown=+RightY", "RLeft=-RightX",
             "LargeMotor=LargeMotor", "SmallMotor=SmallMotor"
    $names | ForEach-Object { $kv = $_ -split '=', 2; "$($kv[0]) = SDL-$n/$($kv[1])" }
}
# The settings text with buttons added to controller ports 1 and 2, where a port has none. $null: nothing to add.
function AddPadButtons($text) {
    $nl = "`n"; if ($text.Contains("`r`n")) { $nl = "`r`n" }
    $changed = $false
    foreach ($n in 0, 1) {
        $m = [regex]::Match($text, "(?ms)^\[Pad$($n + 1)\]\r?\n(.*?)(?=^\[|\z)")
        if (-not $m.Success) { continue }
        $lines = @($m.Groups[1].Value -split '\r?\n' | Where-Object { $_.Trim() })
        if ($lines | Where-Object { $_ -match '^Cross\s*=' }) { continue }           # has buttons already
        $type = ($lines | Where-Object { $_ -match '^Type\s*=' } | Select-Object -First 1) -replace '^Type\s*=\s*', ''
        if ($n -eq 1 -and $type -eq "None") {
            # a second controller: the same kind and settings as the first
            $first = [regex]::Match($text, "(?ms)^\[Pad1\]\r?\n(.*?)(?=^\[|\z)").Groups[1].Value
            $lines = @($first -split '\r?\n' | Where-Object { $_.Trim() -and $_ -notmatch 'SDL-' })
            $type = "DualShock2"
        }
        if ($type -ne "DualShock2") { continue }
        $section = (@("[Pad$($n + 1)]") + $lines + (PadButtons $n) + @("", "", "")) -join $nl
        $text = $text.Substring(0, $m.Index) + $section + $text.Substring($m.Index + $m.Length)
        $changed = $true
    }
    if ($changed) { return $text }
    return $null
}

$xp = Installed $(if ($series) { "GamerDad.XBSX2ForGameVault" } else { "595c25f0-b370-4d7a-9b14-3027fbd69ecf" })
if (-not $xp) { Say "   XBSX2 is not installed: nothing to do" "DarkGray" }
else {
    $inis = '\LocalState\inis'
    $ini = GetText $xp.PackageFullName $inis "PCSX2.ini"
    if (-not $ini -or $ini -notmatch '(?m)^\[Pad1\]') {
        # XBSX2 writes its settings the first time it runs
        Say "   starting XBSX2 for a moment so that it writes its settings"
        StartApp $xp
        for ($i = 0; $i -lt 10; $i++) {
            Start-Sleep -Seconds 3
            $ini = GetText $xp.PackageFullName $inis "PCSX2.ini"
            if ($ini -and $ini -match '(?m)^\[Pad1\]') { Start-Sleep -Seconds 2; $ini = GetText $xp.PackageFullName $inis "PCSX2.ini"; break }
        }
        StopApp $xp; Start-Sleep -Seconds 2
    }
    if (-not $ini -or $ini -notmatch '(?m)^\[Pad1\]') {
        Say "   XBSX2's settings could not be read. Start XBSX2 once on the console, close it, and run this again." "Yellow"
    } else {
        $new = AddPadButtons $ini
        if (-not $new) { Say "   XBSX2 (PlayStation 2): buttons are set up already" "DarkGray" }
        else {
            StopApp $xp; Start-Sleep -Seconds 2      # a running XBSX2 would write its old settings back
            $f = Join-Path $work "PCSX2.ini"
            [IO.File]::WriteAllText($f, $new, (New-Object Text.UTF8Encoding $false))
            if (PutFile $xp.PackageFullName $inis $f "PCSX2.ini") { Say "   XBSX2 (PlayStation 2): buttons set up for two controllers" "Green" }
            else { Say "   XBSX2 (PlayStation 2): the settings could not be written" "Yellow" }
        }
    }
}

# ---------------------------------------------------------------------------------------------------
# Games drives plugged into this PC. Our own builds read any drive through Game Vault, but other emulators
# (Cemu for Wii U, the original Xenia for Xbox 360) open game files directly: on a drive that does not let apps
# read it, the console asks a permission question it never shows and the emulator never gets the game. Read access
# for apps ("ALL APPLICATION PACKAGES", S-1-15-2-1) fixes that for good. Nothing is erased; only NTFS drives have it.
Head "6. Games drives on this PC"
# needed on an Xbox One (the original emulators), with Cemu (Wii U games: Game Vault tells players to come here)
# or with the original Xenia Canary app; on a Series X|S the other builds read every drive through Game Vault
# (the setup window has done its drives already, while the player was still at the PC)
$needDrives = (-not $Events) -and ((-not $series) -or (Installed "GamerDad.CemuForGameVault") -or
              (-not (Installed "GamerDad.XeniaForGameVault") -and (Installed "27d6ba69-e4f1-4b69-b391-8238bab5a431")))
$usb = @()
if (-not $needDrives) {
    Say "   not needed: Game Vault and its emulators read games from any USB drive" "DarkGray"
} else {
    try {
        $usb = @(Get-Disk | Where-Object { $_.BusType -eq 'USB' } | Get-Partition | Get-Volume |
                 Where-Object { $_.DriveLetter } | Sort-Object DriveLetter)
    } catch { }
    if (-not $usb.Count) {
        Say "   No USB drive is plugged into this PC. To make a games drive ready, plug it in here and run the setup"
        Say "   again (it only needs this once per drive)." "DarkGray"
    }
}
function AppsCanRead($root) { ((Run "icacls $root") -join "`n") -match 'ALL APPLICATION PACKAGES:\(OI\)\(CI\)' }
foreach ($v in $usb) {
  try {
    $root = "$($v.DriveLetter):\"
    $label = if ($v.FileSystemLabel) { " `"$($v.FileSystemLabel)`"" } else { "" }
    $size = "{0:N0} GB" -f ($v.Size / 1GB)
    if ($v.FileSystem -ne 'NTFS') {
        Say "   $root$label ($($v.FileSystem), $size): Wii U and Xbox 360 games need an NTFS drive; the other systems play from it as it is." "DarkGray"
        continue
    }
    if (AppsCanRead $root) { Say "   $root$label ($size): ready" "DarkGray"; continue }
    $ok = $Yes
    if (-not $Yes) { $ok = (Read-Host "   $root$label ($size): let the Xbox apps read games on it? Nothing is erased. [Y/n]") -notmatch '^[nN]' }
    if (-not $ok) { Say "   $root left as it is" "DarkGray"; continue }
    Say "   $root giving apps read access (on a big drive this takes a minute)"
    Run "icacls $root /grant *S-1-15-2-1:(OI)(CI)RX /T /C /Q" | Out-Null
    if (-not (AppsCanRead $root)) {
        # a drive's top folder usually belongs to the administrators: ask Windows once (its usual Yes/No window)
        Say "   Windows asks for permission to change the drive: choose Yes in its window"
        try {
            Start-Process -FilePath "icacls.exe" -ArgumentList "$root /grant *S-1-15-2-1:(OI)(CI)RX /T /C /Q" `
                -Verb RunAs -Wait -WindowStyle Hidden
        } catch { }
    }
    if (AppsCanRead $root) { Say "   $root ready" "Green" }
    else { Say "   $root could not be changed (Windows said no, or the drive is read-only). Game Vault still finds the games on it." "Yellow" }
  } catch { Say "   $root could not be checked ($($_.Exception.Message)); the setup goes on" "Yellow" }
}

# ---------------------------------------------------------------------------------------------------
Head "7. What to do on the console"
Say "a) Give the apps full memory. In Dev Home > Games and apps, for each of these: select it, View details,"
Say "   and change App type from App to Game:"
foreach ($c in $components) { if (Installed $c.Prefix) { Say "      $($c.Title)" "White" } }
Say "   (A new install starts as type App, which is too little memory for most of them. If it already says Game,"
Say "   there is nothing to do: this setup turns on Dev Home's 'treat apps as games' setting for new installs.)"
if ($series) {
    Say "b) Put your games on any USB drive (FAT32, exFAT or NTFS) and plug it in. Game Vault makes a Game Vault"
    Say "   folder on it for your saves and BIOS files; new BIOS files go in Game Vault\bios."
    if (-not (Installed "GamerDad.XeniaForGameVault") -and (Installed "27d6ba69-e4f1-4b69-b391-8238bab5a431")) {
        # the original Xenia Canary port (installed by hand): it opens games itself and asks for a profile
        Say "   With the original Xenia Canary app, Xbox 360 games need an NTFS drive that step 6 has prepared; open"
        Say "   it once from Dev Home and choose Create Profile. Xenia for Game Vault (this setup) needs neither."
    }
} else {
    Say "b) Games go on a USB drive formatted NTFS, with access for apps. On this PC, with the drive as X: (the"
    Say "   first command erases the drive):"
    Say "      format X: /FS:NTFS /Q" "White"
    Say "      icacls X:\ /grant `"*S-1-15-2-1:(OI)(CI)F`"" "White"
}
# ---------------------------------------------------------------------------------------------------

Say ""
Ev "done|$($failed.Count)"
if ($failed.Count) { Say "Finished, but these did not install: $($failed -join ', '). Run the setup again to retry." "Yellow"; exit 2 }
Say "Finished. Start Game Vault on the console and plug in your games." "Green"
