# Copyright (c) 2026 Skitzelles - part of Game Vault, https://github.com/skitzellez/xbox-game-vault
# All rights reserved. Free to use, not to sell or change; see LICENSE on the page above.
# The setup's window. It only asks and shows: GameVault-Setup.ps1 does the work, Setup-Tasks.ps1 the small jobs, each in
# its own process that writes what happens into a text file this window reads. Its picture is Setup-Window.xaml.
# Exit code 9 = the window could not open; "Install Game Vault.bat" then starts the questions in the text window.
param([switch]$NoShow)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$work = Join-Path $env:LOCALAPPDATA "GameVaultSetup"
New-Item -ItemType Directory -Force $work | Out-Null
try {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
    $files = "file:///" + ((Join-Path $here "files").Replace("\", "/")) + "/"
    $xaml = [IO.File]::ReadAllText((Join-Path $here "Setup-Window.xaml"))
    # the Game Vault symbol, twice (big and small)
    $xaml = [regex]::Replace($xaml, '\{\{SYMBOL (\w+) (\d+)\}\}', '<Viewbox Width="$2" Height="$2"><Canvas Width="100" Height="100"><Path Fill="{StaticResource Body}" Stroke="{StaticResource Metal}" StrokeThickness="6.5" StrokeLineJoin="Round" Data="M22,7 H78 Q87,7 87,16 V79 H80 V93 H20 V79 H13 V16 Q13,7 22,7 Z"/><Path Stroke="#6CC4FF" StrokeThickness="5.5" Data="M31,81 v8 M40.5,81 v8 M50,81 v8 M59.5,81 v8 M69,81 v8"/><Canvas><Canvas.RenderTransform><RotateTransform x:Name="Dial$1" CenterX="50" CenterY="44"/></Canvas.RenderTransform><Ellipse Canvas.Left="26.25" Canvas.Top="20.25" Width="47.5" Height="47.5" Fill="#141A26" Stroke="{StaticResource Metal}" StrokeThickness="5.5"/><Path Stroke="#86D3FF" StrokeThickness="6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Data="M50,44 V16 M50,44 L74.2,58 M50,44 L25.8,58"/><Ellipse Canvas.Left="42.5" Canvas.Top="36.5" Width="15" Height="15" Fill="#8ED8FF"/></Canvas></Canvas></Viewbox>')
    $xaml = $xaml.Replace("{{FILES}}", [Security.SecurityElement]::Escape($files))
    $W = [Windows.Markup.XamlReader]::Parse($xaml)
} catch { Write-Host "The setup window could not open: $($_.Exception.Message)" -ForegroundColor Yellow; exit 9 }
try { $W.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([uri]($files + "gamevault.ico")) } catch { }
$ui = @{}
foreach ($m in [regex]::Matches($xaml, 'x:Name="(\w+)"')) { $e = $W.FindName($m.Groups[1].Value); if ($e) { $ui[$m.Groups[1].Value] = $e } }

# small screens: the whole window is made smaller, nothing is cut off
$area = [Windows.SystemParameters]::WorkArea
$fit = [math]::Min(1, [math]::Min(($area.Width - 20) / 1040, ($area.Height - 20) / 680))
$W.Width = 1040 * $fit; $W.Height = 680 * $fit

$conv = New-Object Windows.Media.BrushConverter
function Brush($c) { $conv.ConvertFromString($c) }
function Text($t, $size = 15, $color = "#F1F6FC", $bold = $false) {
    $b = New-Object Windows.Controls.TextBlock
    $b.Text = $t; $b.FontSize = $size; $b.Foreground = Brush $color; $b.TextWrapping = "Wrap"
    if ($bold) { $b.FontWeight = "SemiBold" }
    $b
}
function Tick($color = "#FFFFFF", $w = 14) {
    $p = New-Object Windows.Shapes.Path
    $p.Data = [Windows.Media.Geometry]::Parse("M1,6 L5,10 L13,1"); $p.Stroke = Brush $color; $p.StrokeThickness = 2.4
    $p.StrokeStartLineCap = "Round"; $p.StrokeEndLineCap = "Round"; $p.Stretch = "Uniform"; $p.Width = $w; $p.VerticalAlignment = "Center"
    $p
}
function Mark($kind) {   # yes, no (not there), wait
    if ($kind -eq "yes") { return Tick "#8FD8FF" 20 }
    $e = New-Object Windows.Shapes.Ellipse
    $e.Width = 18; $e.Height = 18; $e.StrokeThickness = 2; $e.VerticalAlignment = "Center"
    $e.Stroke = Brush $(if ($kind -eq "no") { "#FFC24D" } elseif ($kind -eq "now") { "#45B4FF" } else { "#6D86A6" })
    if ($kind -eq "now") { $e.Fill = Brush "#45B4FF" }
    $e
}
# a line of a list: mark, two texts, and what it says at the end
function Row($kind, $title, $sub, $end = "", $height = 56) {
    $b = New-Object Windows.Controls.Border
    $b.BorderBrush = Brush "#2B4364"; $b.BorderThickness = "0,0,0,1"; $b.MinHeight = $height
    $d = New-Object Windows.Controls.DockPanel
    $m = New-Object Windows.Controls.Border; $m.Width = 24; $m.Margin = "0,0,14,0"; $m.Child = Mark $kind
    [void]$d.Children.Add($m)
    if ($end) {
        $t = Text $end 15 $(if ($kind -eq "yes") { "#8FD8FF" } elseif ($kind -eq "no") { "#FFC24D" } else { "#B4C4D8" }) $true
        $t.VerticalAlignment = "Center"; $t.Margin = "14,0,0,0"; [Windows.Controls.DockPanel]::SetDock($t, "Right"); [void]$d.Children.Add($t)
    }
    $s = New-Object Windows.Controls.StackPanel; $s.VerticalAlignment = "Center"; $s.Margin = "0,7"
    [void]$s.Children.Add((Text $title 16 "#F1F6FC" $true)); [void]$s.Children.Add((Text $sub 14 "#B4C4D8"))
    [void]$d.Children.Add($s); $b.Child = $d
    $b
}

# ---- the wheel turns like a safe dial, the light behind it comes and goes ----
$motion = [Windows.SystemParameters]::ClientAreaAnimation
function Turn($dial) {
    if (-not $motion) { return }
    $a = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    $a.Duration = [Windows.Duration][TimeSpan]::FromSeconds(6); $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    foreach ($k in @((0, 0), (0.5, 0), (1.8, 240), (2.3, 240), (3.5, 120), (4, 120), (5.5, 360), (6, 360))) {
        $e = New-Object Windows.Media.Animation.SineEase; $e.EasingMode = "EaseInOut"
        $f = New-Object Windows.Media.Animation.EasingDoubleKeyFrame $k[1], ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromSeconds($k[0]))), $e
        [void]$a.KeyFrames.Add($f)
    }
    $dial.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $a)
}
function Still($dial) { $dial.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $null) }
Turn $ui.DialBig
if ($motion) {
    $g = New-Object Windows.Media.Animation.DoubleAnimation 0.45, 1, ([Windows.Duration][TimeSpan]::FromSeconds(1.5))
    $g.AutoReverse = $true; $g.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    $ui.Glow.BeginAnimation([Windows.UIElement]::OpacityProperty, $g)
}

# ---- what is known ----
$blue = "#2F56C8"; $green = "#2E8B3D"; $red = "#C8323C"; $orange = "#B3560A"; $purple = "#7445B8"
$apps = @(   # Key as in GameVault-Setup.ps1, big name, app, colour
    @("GameVault", "Vault", "Game Vault", "#1268C8"), @("xbased", "Xbox", "xbased", $green), @("xemu", "Xbox", "xemu Backup", $green), @("Xenia", "360", "Xenia", $green),
    @("PS1", "PS1", "DuckStation", $blue), @("XBSX2", "PS2", "XBSX2", $blue), @("RPCS3", "PS3", "RPCS3", $blue), @("PPSSPP", "PSP", "PPSSPP", $blue), @("Vita", "Vita", "Vita3K", $blue),
    @("Dolphin", "Wii", "Dolphin", $red), @("Cemu", "Wii U", "Cemu", $red), @("Azahar", "3DS", "Azahar", $red),
    @("Ymir", "Saturn", "Ymir", $orange), @("Flycast", "DC", "Flycast", $orange), @("FlycastGV", "Naomi", "Flycast GV", $orange), @("OpenBOR", "BOR", "OpenBOR", $orange), @("VPinball", "Pinball", "Visual Pinball", $orange),
    @("RetroArch", "Retro", "RetroArch", $purple), @("Flash", "Flash", "Ruffle", $purple), @("Web", "Web", "Web", $purple), @("Moonlight", "Stream", "Moonlight", $purple))
$S = @{ Page = ""; Plan = @{}; Tiles = @{}; Mode = "pick"; Address = ""; Platform = ""; Drives = @(); Bios = @{}; BiosFolder = "none"; BiosList = ""; Fail = @{}; Done = @{}; Now = ""; Part = 0.0; File = ""; Fin = @{}; Over = $false }
$jobs = New-Object Collections.ArrayList
$lastFile = Join-Path $work "window.json"   # the address and name of last time (never the password)

# ---- other processes ----
function Quote($s) { '"' + ("$s" -replace '"', '') + '"' }
function Launch($script, [string[]]$more, $onLine, $onEnd, [switch]$Signin) {
    $ev = Join-Path $work ("events-{0}.txt" -f [guid]::NewGuid().ToString("N").Substring(0, 8))
    [IO.File]::WriteAllText($ev, "")
    $i = New-Object Diagnostics.ProcessStartInfo (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe")
    $i.Arguments = "-NoProfile -ExecutionPolicy Bypass -File $(Quote (Join-Path $here $script)) $($more -join ' ') -Events $(Quote $ev)"
    $i.UseShellExecute = $false      # its text shows in the black window this setup was started from
    if ($Signin) { $i.EnvironmentVariables["GV_SETUP_USER"] = $ui.User.Text.Trim(); $i.EnvironmentVariables["GV_SETUP_PASSWORD"] = $ui.Pass.Password }
    $job = @{ P = [Diagnostics.Process]::Start($i); Ev = $ev; At = 0; Rest = ""; Line = $onLine; End = $onEnd; Stop = $false; Script = $script }
    [void]$jobs.Add($job)
    $job
}
function StopJob($job) {
    if (-not $job -or $job.Stop) { return }
    $job.Stop = $true
    if (-not $job.P.HasExited) { try { taskkill.exe /PID $job.P.Id /T /F 2>&1 | Out-Null } catch { } }
}
function ReadJob($job) {
    $f = New-Object IO.FileStream $job.Ev, "Open", "Read", "ReadWrite"
    try {
        if ($f.Length -le $job.At) { return @() }
        [void]$f.Seek($job.At, "Begin")
        $buf = New-Object byte[] ($f.Length - $job.At); $n = $f.Read($buf, 0, $buf.Length); $job.At += $n
        $parts = ($job.Rest + [Text.Encoding]::UTF8.GetString($buf, 0, $n)) -split "`n"
        $job.Rest = $parts[-1]
        return @($parts | Select-Object -SkipLast 1)
    } finally { $f.Close() }
}
function Pump {
    foreach ($job in @($jobs)) {
        $gone = $job.P.HasExited      # asked first: lines written just before the end are still read
        $lines = @(try { ReadJob $job } catch { })
        if (-not $job.Stop) { foreach ($l in $lines) { if ($l) { & $job.Line ($l -split '\|') } } }
        if ($gone) {
            $jobs.Remove($job); Remove-Item -LiteralPath $job.Ev -ErrorAction SilentlyContinue
            if (-not $job.Stop) { & $job.End $job.P.ExitCode }
        }
    }
    if ($S.Page -eq "Install") { Progress }
}

# ---- pages ----
$stepNames = @("Connect", "Choose", "BIOS Files", "Games Drive", "Install", "Finish")
function Show($page) {
    $S.Page = $page
    $panel = @{ Choose = "Tiles"; Install = "Tiles"; Failed = "Tiles" }[$page]; if (-not $panel) { $panel = $page }
    foreach ($n in "Find", "Connect", "Help", "Tiles", "Bios", "Drive", "Finish", "Ready") { $ui["P_$n"].Visibility = if ($n -eq $panel) { "Visible" } else { "Collapsed" } }
    $left = @("Find", "Connect", "Help", "Finish") -contains $page
    $ui.LeftPane.Visibility = if ($left) { "Visible" } else { "Collapsed" }
    $ui.TopPane.Visibility = if ($left) { "Collapsed" } else { "Visible" }
    $ui.ChooseBar.Visibility = if ($page -eq "Choose") { "Visible" } else { "Collapsed" }
    $ui.WorkBar.Visibility = if ($page -eq "Install") { "Visible" } else { "Collapsed" }
    $ui.FailBar.Visibility = if ($page -eq "Failed") { "Visible" } else { "Collapsed" }
    if ($page -eq "Install") { Turn $ui.DialSmall } else { Still $ui.DialSmall }
    $now = @{ Choose = 1; Bios = 2; Drive = 3; Install = 4; Failed = 4; Ready = 5 }[$page]
    $ui.Steps.Children.Clear()
    for ($k = 0; $k -lt 6; $k++) {
        if ($k -eq 3 -and -not (NeedDrives)) { continue }
        $b = New-Object Windows.Controls.Border; $b.CornerRadius = 18; $b.Padding = "14,6"; $b.Margin = "6,0,0,0"
        $b.Background = Brush $(if ($k -eq $now) { "#1F8FFF" } else { "#28FFFFFF" })
        $b.Child = Text $stepNames[$k] 14 $(if ($k -eq $now) { "#04101F" } else { "#DBE7F5" }) $true
        [void]$ui.Steps.Children.Add($b)
    }
}
$S.AskDo = $null; $S.AskNot = $null
function Ask($title, $text, $yes, $do, $no = "", $not = $null) {
    $ui.AskTitle.Text = $title; $ui.AskText.Text = $text; $ui.AskYes.Content = $yes; $ui.AskNo.Content = $no
    $ui.AskNo.Visibility = if ($no) { "Visible" } else { "Collapsed" }
    $S.AskDo = $do; $S.AskNot = $not; $ui.Ask.Visibility = "Visible"; [void]$ui.AskYes.Focus()
}
$ui.AskYes.Add_Click({ $ui.Ask.Visibility = "Collapsed"; if ($S.AskDo) { & $S.AskDo } })
$ui.AskNo.Add_Click({ $ui.Ask.Visibility = "Collapsed"; if ($S.AskNot) { & $S.AskNot } })

# ---- 1. find ----
function GoConnect($ips) {
    if ($ips.Count) { $ui.Address.Text = $ips[0] }
    $ui.FoundMark.Visibility = if ($ips.Count) { "Visible" } else { "Collapsed" }
    $ui.FoundText.Text = if ($ips.Count -gt 1) { "$($ips.Count) Xboxes Found. Pick One:" } else { "Found" }
    $ui.FoundMore.Children.Clear()
    if ($ips.Count -gt 1) {
        foreach ($ip in $ips) {
            $b = New-Object Windows.Controls.Button; $b.Style = $W.FindResource("LinkBtn"); $b.Content = $ip; $b.Margin = "0,0,16,0"
            $b.Add_Click({ param($who, $e) $ui.Address.Text = $who.Content })
            [void]$ui.FoundMore.Children.Add($b)
        }
    }
    Show "Connect"
    if (-not $ui.Address.Text) { [void]$ui.Address.Focus() } elseif (-not $ui.User.Text) { [void]$ui.User.Focus() } else { [void]$ui.Pass.Focus() }
}
function StartFind {
    Show "Find"
    $ui.FindTitle.Text = "Looking for Your Xbox"; $ui.FindText.Text = "This takes a few seconds."
    $ui.FindGo.IsEnabled = $false; $S.Found = @()
    $S.Finder = Launch "Setup-Tasks.ps1" @("-Task find") { param($l) if ($l[0] -eq "found") { $S.Found += $l[1] } } {
        $ui.FindGo.IsEnabled = $true; $ui.FindGo.Content = "Look Again"
        if ($S.Found.Count) { GoConnect $S.Found; return }
        $ui.FindTitle.Text = "No Xbox Found"; $ui.FindText.Text = "Check that Dev Home is showing on the TV and that Device Portal is on, then look again."
    }
}
$ui.FindGo.Add_Click({ StartFind })
$ui.FindType.Add_Click({ StopJob $S.Finder; $ui.FindGo.IsEnabled = $true; GoConnect @() })

# ---- 2. connect ----
function Help($title, $text) {
    $ui.HelpTitle.Text = $title; $ui.HelpText.Text = $text
    $ui.HelpList.Children.Clear()
    foreach ($r in @(("The Xbox Is On and in Dev Mode", "Dev Home should be showing on the TV."), ("Device Portal Is On", "In Dev Home, open Remote Access Settings and turn on Enable Xbox Device Portal."),
                     ("The Name and Password Match", "You set them on that same Remote Access Settings screen."), ("The Address Is Right", "Dev Home shows it at the top left, for example 192.168.0.25."))) {
        [void]$ui.HelpList.Children.Add((Row "no" $r[0] $r[1] "" 66))
    }
    Show "Help"
}
function Busy($on, $text = "") {
    foreach ($n in "ConGo", "Address", "User", "Pass") { $ui[$n].IsEnabled = -not $on }
    $ui.ConState.Text = $text
}
$ui.ConHelp.Add_Click({ Help "On Your Xbox" "The name, password and address are all in Dev Home." })
$ui.HelpGo.Add_Click({ Show "Connect"; [void]$ui.Pass.Focus() })
$ui.HelpFind.Add_Click({ StartFind })
$ui.Address.Add_TextChanged({ if ($S.Found -notcontains $ui.Address.Text) { $ui.FoundMark.Visibility = if ($S.Found.Count -gt 1) { "Visible" } else { "Collapsed" } } else { $ui.FoundMark.Visibility = "Visible" } })
function Connect {
    $a = ($ui.Address.Text.Trim() -replace '^https?://', '') -replace '[:/].*$', ''
    if ($a -notmatch '^[A-Za-z0-9.-]+$') { $ui.ConState.Text = "Type the Address"; [void]$ui.Address.Focus(); return }
    if (-not $ui.User.Text.Trim()) { $ui.ConState.Text = "Type the User Name"; [void]$ui.User.Focus(); return }
    if (-not $ui.Pass.Password) { $ui.ConState.Text = "Type the Password"; [void]$ui.Pass.Focus(); return }
    $S.Address = $a; $S.Plan = @{}; $S.NoCon = ""; $S.Checked = $false; $S.Platform = ""
    Busy $true "Connecting"
    $S.Checker = Launch "GameVault-Setup.ps1" @("-Only check", "-Console $(Quote $a)") -Signin {
        param($l)
        switch ($l[0]) {
            "noconnect" { $S.NoCon = $l[1] }
            "connected" { $S.Platform = $l[1]; $ui.ConState.Text = "Checking Versions" }
            "plan" { $S.Plan[$l[1]] = @{ State = $l[2]; Version = $l[3]; Size = [int]("0" + $l[4]); On = $true }; $ui.ConState.Text = "Checking Versions, $($S.Plan.Count) of $($apps.Count)" }
            "checked" { $S.Checked = $true }
        }
    } {
        Busy $false
        if ($S.Checked) {
            try { [IO.File]::WriteAllText($lastFile, (ConvertTo-Json @{ Address = $S.Address; User = $ui.User.Text.Trim() })) } catch { }
            BuildTiles; Show "Choose"; [void]$ui.ChooseGo.Focus()
        } elseif ($S.NoCon -match '401|403') { Help "Wrong Name or Password" "Your Xbox answered, but it did not accept the sign in." }
        elseif ($S.NoCon) { Help "Can't Reach Your Xbox" "Check these on the Xbox, then try again." }
        else { Ask "Something Went Wrong" "The text window behind this one says what happened. You can try again." "OK" $null }
    }
}
$ui.ConGo.Add_Click({ Connect })

# ---- 3. choose, 6. install: the same tiles ----
function BuildTiles {
    $ui.Tiles.Children.Clear(); $S.Tiles = @{}
    foreach ($a in $apps) {
        $p = $S.Plan[$a[0]]
        if (-not $p -or $p.State -eq "series") { continue }     # not for an Xbox One
        $t = New-Object Windows.Controls.Primitives.ToggleButton; $t.Style = $W.FindResource("Tile"); $t.Uid = $a[0]
        [Windows.Automation.AutomationProperties]::SetName($t, "$($a[1]), $($a[2])")
        $g = New-Object Windows.Controls.Grid
        $big = Text $a[1] 21 "#FFFFFF"; $big.FontFamily = $W.Resources["Logo"]; $big.FontWeight = "Bold"; $big.TextWrapping = "NoWrap"; $big.Margin = "0,20,0,0"
        $mark = Tick "#FFFFFF" 14; $mark.HorizontalAlignment = "Right"; $mark.VerticalAlignment = "Top"
        $low = New-Object Windows.Controls.StackPanel; $low.VerticalAlignment = "Bottom"
        $name = Text $a[2] 14 "#FFFFFF" $true; $name.TextWrapping = "NoWrap"; $state = Text "" 13 "#F2F6FB"; $state.TextWrapping = "NoWrap"
        [void]$low.Children.Add($name); [void]$low.Children.Add($state)
        foreach ($x in $big, $mark, $low) { [void]$g.Children.Add($x) }
        $t.Content = $g
        $t.Add_Click({ param($who, $e)
            $p = $S.Plan[$who.Uid]
            if ($S.Page -eq "Choose" -and $who.Uid -ne "GameVault" -and @("new", "update") -contains $p.State) { $p.On = -not $p.On }
            PaintTiles })
        $S.Tiles[$a[0]] = @{ T = $t; Mark = $mark; State = $state; Color = $a[3]; Name = $a[2] }
        [void]$ui.Tiles.Children.Add($t)
    }
    PaintTiles
}
function Chosen { @($S.Plan.Keys | Where-Object { @("new", "update") -contains $S.Plan[$_].State -and $S.Plan[$_].On }) }
function HalfFill($color, $part) {   # the tile fills from the bottom up
    $b = New-Object Windows.Media.LinearGradientBrush; $b.StartPoint = "0,1"; $b.EndPoint = "0,0"
    $c = [Windows.Media.ColorConverter]::ConvertFromString($color); $off = [Windows.Media.ColorConverter]::ConvertFromString("#22334B")
    foreach ($q in @(($c, 0), ($c, $part), ($off, $part), ($off, 1))) { [void]$b.GradientStops.Add((New-Object Windows.Media.GradientStop $q[0], $q[1])) }
    $b
}
function PaintTiles {
    foreach ($k in @($S.Tiles.Keys)) {
        $t = $S.Tiles[$k]; $p = $S.Plan[$k]; $tag = ""
        $want = @("new", "update") -contains $p.State -and $p.On
        if ($p.State -eq "same") { $color = $t.Color; $tick = $true; $say = "Installed" }
        elseif ($p.State -eq "error") { $color = "#22334B"; $tick = $false; $say = "Not Available" }
        elseif (-not $want) { $color = "#22334B"; $tick = $false; $say = if ($S.Page -eq "Choose" -or $S.Page -eq "Connect") { if ($p.State -eq "update") { "Keep Old Version" } else { "$($p.Size) MB" } } elseif ($p.State -eq "update") { "Not Updated" } else { "Left Out" } }
        elseif ($S.Mode -eq "pick") { $color = $t.Color; $tick = $true; $say = if ($p.State -eq "update") { "Update, $($p.Size) MB" } else { "$([math]::Max(1, $p.Size)) MB" } }
        elseif ($S.Done[$k]) { $color = $t.Color; $tick = $true; $say = "Installed" }
        elseif ($S.Fail[$k]) { $color = "#4A2A10"; $tick = $false; $say = "Not Installed"; $tag = "bad" }
        elseif ($S.Now -eq $k) { $color = ""; $tick = $false; $say = "Installing"; $tag = "now" }
        else { $color = "#22334B"; $tick = $false; $say = "Waiting" }
        $t.T.Background = if ($color) { Brush $color } else { HalfFill $t.Color ([math]::Max(0.04, $S.Part)) }
        $t.Mark.Visibility = if ($tick) { "Visible" } else { "Hidden" }
        $t.State.Text = $say; $t.T.Tag = $tag; $t.T.IsChecked = $tick; $t.T.IsHitTestVisible = $S.Page -ne "Install"
    }
    $on = @(Chosen); $mb = ($on | ForEach-Object { $S.Plan[$_].Size } | Measure-Object -Sum).Sum
    $ui.Total.Text = if ($on.Count) { "$($on.Count) $(if ($on.Count -eq 1) { 'app' } else { 'apps' }), $([math]::Max(1, $mb)) MB" } else { "Nothing new to install" }
}
function SetAll($on) { foreach ($k in $S.Plan.Keys) { $S.Plan[$k].On = $on -or $k -eq "GameVault" }; PaintTiles }
$ui.All.Add_Click({ SetAll $true }); $ui.None.Add_Click({ SetAll $false })
$ui.ChooseGo.Add_Click({ Show "Bios"; PaintBios; LoadDrives })

# ---- 4. BIOS files ----
$biosNames = [ordered]@{ ps1 = "PlayStation"; xbox = "Original Xbox"; ps2 = "PlayStation 2"; saturn = "Saturn"; segacd = "Sega CD"; naomi = "NAOMI Arcade" }
$biosMore = @{ atomiswave = "Atomiswave"; dreamcast = "Dreamcast"; "32x" = "32X"; gba = "Game Boy Advance"; gbc = "Game Boy Color"; gb = "Game Boy"; gamegear = "Game Gear"; ds = "Nintendo DS"
               atari5200 = "Atari 5200"; atari7800 = "Atari 7800"; lynx = "Lynx"; pcenginecd = "PC Engine CD" }
function PaintBios {
    $ui.BiosRows.Children.Clear()
    $looked = $S.BiosFolder -ne "none" -and -not $S.Searching
    foreach ($k in $biosNames.Keys) {
        if ($S.Bios[$k]) { $r = Row "yes" $biosNames[$k] "Your own file" "Found" }
        elseif ($k -eq "ps1") { $r = Row "yes" $biosNames[$k] "Free one included" "Ready" }
        elseif ($k -eq "xbox") { $r = Row "yes" $biosNames[$k] "Free one included, for offline play" "Ready" }
        elseif ($looked) { $r = Row "no" $biosNames[$k] "You can add it later" "Not Found" }
        else { $r = Row "wait" $biosNames[$k] "Needs a file from your own console" "" }
        [void]$ui.BiosRows.Children.Add($r)
    }
    $more = @($biosMore.Keys | Where-Object { $S.Bios[$_] } | ForEach-Object { $biosMore[$_] } | Sort-Object)
    if ($more.Count) { $t = Text "Also found: $($more -join ', ')" 14 "#8FD8FF"; $t.Margin = "0,10,0,8"; [void]$ui.BiosRows.Children.Add($t) }
}
function SearchBios($folder) {
    StopJob $S.BiosJob
    $S.Bios = @{}; $S.BiosFolder = $folder.TrimEnd("\"); $S.Searching = $true; $S.BiosList = Join-Path $work "bios-found.txt"
    Remove-Item -LiteralPath $S.BiosList -ErrorAction SilentlyContinue
    $ui.BiosState.Text = "Searching $($S.BiosFolder)"; PaintBios
    $S.BiosJob = Launch "Setup-Tasks.ps1" @("-Task bios", "-Path $(Quote $S.BiosFolder)", "-Out $(Quote $S.BiosList)") {
        param($l) if ($l[0] -eq "bios") { $S.Bios[$l[1]] = $true; PaintBios } } {
        $S.Searching = $false; $ui.BiosState.Text = if ($S.Bios.Count) { "" } else { "No BIOS files found there" }; PaintBios }
}
function LoadDrives {
    StopJob $S.DriveJob; $S.Reading = @()
    $S.DriveJob = Launch "Setup-Tasks.ps1" @("-Task drives") {
        param($l) if ($l[0] -eq "drive") { $S.Reading += @{ L = $l[1]; Name = $l[2]; Fs = $l[3]; Gb = $l[4]; Usb = $l[5] -eq "usb"; Ready = $l[6] -eq "ready"; On = $true } } } {
        $S.Drives = @($S.Reading | Sort-Object { -not $_.Usb }, { $_.L }); 
        # one USB drive: surely the games; with more of them the player says which (another may be a backup)
        if (@($S.Drives | Where-Object { $_.Usb }).Count -gt 1) { foreach ($d in $S.Drives) { $d.On = $false } }
        PaintBiosDrives; PaintDrives }
}
function DriveLabel($d) { if ($d.Name) { $d.Name } elseif ($d.Usb) { "USB Drive" } else { "This PC" } }
function PaintBiosDrives {
    $ui.BiosDrives.Children.Clear()
    foreach ($d in $S.Drives) {
        $r = New-Object Windows.Controls.RadioButton; $r.Style = $W.FindResource("DriveBtn"); $r.GroupName = "bios"; $r.Uid = $d.L
        [Windows.Automation.AutomationProperties]::SetName($r, "$($d.L) $(DriveLabel $d)")
        $p = New-Object Windows.Controls.DockPanel
        $l = Text $d.L 22 "#FFFFFF"; $l.FontFamily = $W.Resources["Logo"]; $l.FontWeight = "Bold"; $l.Width = 48; $l.VerticalAlignment = "Center"
        $s2 = New-Object Windows.Controls.StackPanel
        [void]$s2.Children.Add((Text (DriveLabel $d) 16 "#F1F6FC" $true)); [void]$s2.Children.Add((Text "$(if ($d.Usb) { 'USB drive' } else { 'Drive in this PC' }), $($d.Gb) GB" 14 "#B4C4D8"))
        [void]$p.Children.Add($l); [void]$p.Children.Add($s2); $r.Content = $p
        $r.IsChecked = $S.BiosFolder -eq $d.L
        $r.Add_Click({ param($who, $e) SearchBios $who.Uid })
        [void]$ui.BiosDrives.Children.Add($r)
    }
}
$ui.BiosFolder.Add_Click({
    $f = New-Object Windows.Forms.FolderBrowserDialog; $f.Description = "Choose the folder with your BIOS files"
    if ($f.ShowDialog() -eq "OK") { foreach ($r in $ui.BiosDrives.Children) { $r.IsChecked = $false }; SearchBios $f.SelectedPath }
})
$ui.BiosGo.Add_Click({
    if ($S.Searching) {
        Ask "Still Searching" "If you go on now, no BIOS files are added. You can add them later by running this setup again." "Keep Searching" $null "Go On Without" {
            StopJob $S.BiosJob; $S.Searching = $false; $S.Bios = @{}; $S.BiosFolder = "none"; $ui.BiosState.Text = ""; AfterBios }
        return
    }
    AfterBios
})
function AfterBios { if (NeedDrives) { PaintDrives; Show "Drive" } else { StartInstall } }

# ---- 5. games drives ----
function NeedDrives {   # our own apps read every drive by themselves; Wii U games and the Xbox One's apps need the permission
    if ($S.Platform -and $S.Platform -notmatch "Series") { return $true }
    $c = $S.Plan["Cemu"]
    return [bool]($c -and ($c.State -eq "same" -or (@("new", "update") -contains $c.State -and $c.On)))
}
function PaintDrives {
    $ui.DriveRows.Children.Clear()
    $usb = @($S.Drives | Where-Object { $_.Usb })
    if (-not $usb.Count) { [void]$ui.DriveRows.Children.Add((Row "wait" "No USB Drive in This PC" "Plug your games drive in here and click Check Again, or go on and do it another day.")) }
    foreach ($d in $usb) {
        $b = New-Object Windows.Controls.Border; $b.CornerRadius = 12; $b.BorderThickness = 1; $b.BorderBrush = Brush "#3A5679"; $b.Background = Brush "#B80B1628"; $b.Padding = "26,18"; $b.Margin = "0,0,0,14"
        $p = New-Object Windows.Controls.DockPanel
        $l = Text $d.L 26 "#FFFFFF"; $l.FontFamily = $W.Resources["Logo"]; $l.FontWeight = "Bold"; $l.Width = 66; $l.VerticalAlignment = "Center"; [void]$p.Children.Add($l)
        if ($d.Fs -eq "NTFS" -and -not $d.Ready) {
            $t = New-Object Windows.Controls.Primitives.ToggleButton; $t.Style = $W.FindResource("Switch"); $t.IsChecked = $d.On; $t.Uid = $d.L; $t.VerticalAlignment = "Center"
            [Windows.Automation.AutomationProperties]::SetName($t, "Let the Xbox read $($d.L)")
            $t.Add_Click({ param($who, $e) foreach ($x in $S.Drives) { if ($x.L -eq $who.Uid) { $x.On = [bool]$who.IsChecked } } })
            [Windows.Controls.DockPanel]::SetDock($t, "Right"); [void]$p.Children.Add($t); $note = "Let the Xbox read games on this drive"
        } else {
            $t = Text "Ready" 16 "#8FD8FF" $true; $t.VerticalAlignment = "Center"; [Windows.Controls.DockPanel]::SetDock($t, "Right"); [void]$p.Children.Add($t)
            $note = if ($d.Fs -eq "NTFS") { "The Xbox can read this drive" } else { "Works for everything except Wii U games, which need an NTFS drive" }
        }
        $s2 = New-Object Windows.Controls.StackPanel
        [void]$s2.Children.Add((Text (DriveLabel $d) 20 "#F1F6FC" $true)); [void]$s2.Children.Add((Text "$($d.Fs), $($d.Gb) GB" 15 "#B4C4D8")); [void]$s2.Children.Add((Text $note 15))
        [void]$p.Children.Add($s2); $b.Child = $p; [void]$ui.DriveRows.Children.Add($b)
    }
}
$ui.DriveAgain.Add_Click({ LoadDrives })
$ui.DriveGo.Add_Click({
    $l = @($S.Drives | Where-Object { $_.Usb -and $_.Fs -eq "NTFS" -and -not $_.Ready -and $_.On } | ForEach-Object { $_.L })
    if ($l.Count) { $S.Granter = (Launch "Setup-Tasks.ps1" @("-Task grant", "-Path $($l -join ',')") { param($x) if ($x[0] -eq "granted" -and $x[2] -ne "ok") { $S.NoGrant += @($x[1]) } } { }) }
    StartInstall
})

# ---- 6. and 7. install and finishing touches ----
$finNames = [ordered]@{ ready = @("Emulators Made Ready", "Each new one is opened once on the Xbox"); button = @("Install Button in Game Vault", "Add emulators from the couch with RT"); saves = @("Old Saves Moved Over", "From older RetroArch, XBSX2 and Dolphin apps")
                        bios = @("BIOS Files", "The free ones and your own"); pads = @("Controller Buttons", "PlayStation 2 and arcade") }
function Fin($k, $state) { $S.Fin[$k] = $state; PaintFin }
function PaintFin {
    $ui.FinRows.Children.Clear()
    foreach ($k in $finNames.Keys) {
        $sub = $finNames[$k][1]; if ($S.FinText[$k]) { $sub = $S.FinText[$k] }
        [void]$ui.FinRows.Children.Add((Row $(if ($S.Fin[$k]) { $S.Fin[$k] } else { "wait" }) $finNames[$k][0] $sub "" 64))
    }
}
function StartInstall {
    $S.Mode = "run"; $S.Done = @{}; $S.Fail = @{}; $S.Now = ""; $S.Part = 0; $S.File = ""; $S.Fin = @{}; $S.FinText = @{}; $S.Moved = 0; $S.Over = $false; $S.Want = @(Chosen); $S.Seen = $false
    $ui.WorkText.Text = "Getting Ready"
    $skip = @($S.Plan.Keys | Where-Object { $S.Want -notcontains $_ })
    $more = @("-Yes", "-Console $(Quote $S.Address)", "-BiosFolder $(Quote $S.BiosFolder)")
    if ($S.BiosFolder -ne "none") { $more += "-BiosList $(Quote $S.BiosList)" }
    if ($skip.Count) { $more += "-Skip $($skip -join ',')" }
    Show "Install"; PaintTiles; Progress
    $S.Installer = Launch "GameVault-Setup.ps1" $more -Signin { param($l) InstallLine $l } { param($code) InstallEnd $code }
}
function AppName($k) { if ($S.Tiles[$k]) { $S.Tiles[$k].Name } else { $k } }
function InstallLine($l) {
    switch ($l[0]) {
        "noconnect" { $S.NoCon = "x" }
        "download" { $S.Now = $l[1]; $S.File = $l[2]; $S.Part = 0; $S.Seen = $true; $ui.WorkText.Text = "Downloading $(AppName $l[1])"; PaintTiles }
        "send" { $S.File = ""; $S.Part = 0.6; $S.SendAt = Get-Date; $ui.WorkText.Text = "Installing $(AppName $l[1])"; PaintTiles }
        "ok" { $S.Done[$l[1]] = $true; $S.Now = ""; $S.Part = 0; PaintTiles }
        "fail" { $S.Fail[$l[1]] = $l[2]; $S.Now = ""; $S.Part = 0; PaintTiles }
        "starting" { Fin "ready" "now"; Show "Finish" }
        "button" { Fin "ready" "yes"; Fin "button" $(if ($l[1] -eq "ok") { "yes" } else { "no" }); if ($l[1] -ne "ok") { $S.FinText["button"] = "Not on this time. Your phone and this setup still work." }; Fin "saves" "now" }
        "moved" { $S.Moved += [int]$l[2] }
        "bios" { if ($l[2] -eq "ok") { $S.FinText["bios"] = "$($l[1]) added"; PaintFin } }
        "head" {
            if ($l[1] -match '^3b') { Fin "ready" "yes"; Fin "saves" "now"; Show "Finish" }
            elseif ($l[1] -match '^4') { Fin "ready" "yes"; $S.FinText["saves"] = if ($S.Moved) { "$($S.Moved) files copied, nothing was deleted" } else { "Nothing to move" }; Fin "saves" "yes"; Fin "bios" "now"; Show "Finish" }
            elseif ($l[1] -match '^5') { $S.FinText["bios"] = ""; Fin "bios" "yes"; Fin "pads" "now" }
            elseif ($l[1] -match '^6') { Fin "pads" "yes" }
        }
        "done" { $S.Over = $true }
    }
}
function InstallEnd($code) {
    $S.Now = ""
    if (-not $S.Over) {
        $why = if ($S.NoCon -eq "x") { "The Xbox stopped answering. Check that it is on, then try again." } else { "The text window behind this one says what happened. What is already installed stays." }
        $S.NoCon = ""
        Ask "The Setup Stopped" $why "Try Again" { StartInstall } "Close" { $S.Leave = $true; $W.Close() }
        return
    }
    $bad = @($S.Fail.Keys)
    if ($bad.Count) {
        Show "Failed"; PaintTiles
        $ui.FailTitle.Text = if ($bad.Count -eq 1) { "$(if ($bad[0] -eq 'Flash') { 'Flash' } else { AppName $bad[0] }) Did Not Install" } else { "$($bad.Count) Apps Did Not Install" }
        $full = @($S.Fail.Values | Where-Object { $_ -match '0x80070070|0x80073CF4|not enough space' }).Count
        $ui.FailText.Text = if ($full) { "Your Xbox is out of space. Uninstall an app you don't use in Dev Home, then try again." } else { "Everything else is fine. You can try again now or later." }
        return
    }
    Ready
}
function Progress {
    if ($S.Now -and $S.File) {
        $f = Join-Path $work "downloads\$($S.File)"; $mb = $S.Plan[$S.Now].Size
        if ($mb -and (Test-Path -LiteralPath $f)) { $S.Part = 0.6 * [math]::Min(1, (Get-Item -LiteralPath $f).Length / 1MB / $mb) }
    } elseif ($S.Now -and $S.SendAt) { $S.Part = 0.6 + 0.35 * (1 - [math]::Exp(-((Get-Date) - $S.SendAt).TotalSeconds / 40)) }   # the console says nothing until it is done
    if ($S.Now -and $S.Tiles[$S.Now]) { $S.Tiles[$S.Now].T.Background = HalfFill $S.Tiles[$S.Now].Color ([math]::Max(0.04, $S.Part)) }
    $all = 0.0; $have = 0.0
    foreach ($k in $S.Want) { $m = 5 + $S.Plan[$k].Size; $all += $m; if ($S.Done[$k] -or $S.Fail[$k]) { $have += $m } elseif ($S.Now -eq $k) { $have += $m * $S.Part } }
    $room = $ui.Fill.Parent.ActualWidth
    $ui.Fill.Width = if ($all) { $room * $have / $all } else { 0 }
    $ui.WorkCount.Text = "$($S.Done.Count) of $($S.Want.Count) Installed"
}
$ui.FailGo.Add_Click({ foreach ($k in @($S.Done.Keys)) { $S.Plan[$k].State = "same" }; StartInstall })
$ui.FailSkip.Add_Click({ Ready })

# ---- 8. ready ----
function Ready {
    $n = @($S.Plan.Keys | Where-Object { @("same", "update") -contains $S.Plan[$_].State -or $S.Done[$_] }).Count
    $ui.ReadyText.Text = "$n $(if ($n -eq 1) { 'app is' } else { 'apps are' }) on your Xbox."
    $ui.ReadyRows.Children.Clear(); $i = 0
    $list = @(("Check the App Type", "In Dev Home, open View Details on each app and set App Type to Game."), ("Plug In Your Games", "Move your games drive to the Xbox."), ("Play", "Open Game Vault and pick a game."))
    if ($S.NoGrant) { $list[1] = @("Plug In Your Games", "Windows did not allow the change on $($S.NoGrant -join ', '), so Wii U games on it may not start.") }
    foreach ($r in $list) {
        $i++
        $p = New-Object Windows.Controls.DockPanel; $p.Margin = "0,0,0,18"
        $c = New-Object Windows.Controls.Border; $c.Width = 32; $c.Height = 32; $c.CornerRadius = 16; $c.Background = Brush "#1F6FD0"; $c.Margin = "0,0,14,0"; $c.VerticalAlignment = "Top"
        $t = Text "$i" 16 "#FFFFFF" $true; $t.HorizontalAlignment = "Center"; $t.VerticalAlignment = "Center"; $c.Child = $t
        $s2 = New-Object Windows.Controls.StackPanel; [void]$s2.Children.Add((Text $r[0] 17 "#F1F6FC" $true)); [void]$s2.Children.Add((Text $r[1] 15 "#B4C4D8"))
        [void]$p.Children.Add($c); [void]$p.Children.Add($s2); [void]$ui.ReadyRows.Children.Add($p)
    }
    Show "Ready"
}
$ui.ReadyClose.Add_Click({ $W.Close() })
$ui.ReadyGo.Add_Click({
    $ui.ReadyGo.IsEnabled = $false; $ui.ReadyState.Text = "Opening"; $S.Opened = $false
    [void](Launch "GameVault-Setup.ps1" @("-Only open", "-Console $(Quote $S.Address)") -Signin { param($l) if ($l[0] -eq "open") { $S.Opened = $l[1] -eq "ok" } } {
        $ui.ReadyGo.IsEnabled = $true; $ui.ReadyState.Text = if ($S.Opened) { "Look at Your TV" } else { "Open it from Dev Home" } })
})

# ---- the window itself ----
$ui.DragBar.Add_MouseLeftButtonDown({ try { $W.DragMove() } catch { } })
$ui.Min.Add_Click({ $W.WindowState = "Minimized" })
$ui.Close.Add_Click({ $W.Close() })
$W.Add_Closing({ param($who, $e)
    $busy = $S.Installer -and -not $S.Installer.P.HasExited -and -not $S.Leave
    if ($busy) {
        $e.Cancel = $true
        Ask "Stop Installing?" "What is already installed stays. You can run this setup again to finish." "Keep Going" $null "Stop" { $S.Leave = $true; $W.Close() }
        return
    }
    if ($S.Granter -and -not $S.Granter.P.HasExited -and -not $S.Leave) {
        $e.Cancel = $true
        Ask "Still Preparing Your Drive" "The Xbox is getting permission to read your games drive. A big drive takes a few minutes." "Wait" $null "Stop" { $S.Leave = $true; $W.Close() }
        return
    }
    foreach ($j in @($jobs)) { StopJob $j }
})
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(200)
$timer.Add_Tick({ try { Pump } catch { Write-Host "window: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" -ForegroundColor Yellow } })
$S.Found = @()
if (Test-Path -LiteralPath $lastFile) { try { $o = Get-Content -LiteralPath $lastFile -Raw | ConvertFrom-Json; $ui.Address.Text = $o.Address; $ui.User.Text = $o.User } catch { } }
Show "Find"
if ($NoShow) { return }
Get-ChildItem -LiteralPath $work -Filter "events-*.txt" -ErrorAction SilentlyContinue | Remove-Item -ErrorAction SilentlyContinue
$timer.Start()
[void]$W.ShowDialog()
$timer.Stop()
exit 0
