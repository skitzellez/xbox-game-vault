#!/bin/bash
# Copyright (c) 2026 Skitzelles - part of Game Vault, https://github.com/skitzellez/xbox-game-vault
# PolyForm Noncommercial License 1.0.0: not for sale, and this notice stays in every copy.
# Game Vault all-in-one setup for an Xbox Series X|S or Xbox One in Dev Mode, for a Mac or Linux PC that is on the
# same network as the console (double-click "Install Game Vault (Mac).command" or "Install Game Vault (Linux).sh").
# Does the same as the Windows setup (GameVault-Setup.ps1); written for bash 3.2+ with only built-in system tools.
#
# What it does, through the console's Device Portal:
#   1. installs or updates Game Vault and xemu (from their GitHub releases) and the emulators Game Vault starts:
#      RetroArch, Dolphin, XBSX2, PPSSPP (ours), Flycast, Web, Moonlight and (Series X|S) Xenia, Cemu, Flash, OpenBOR, Flycast
#      for Game Vault (NAOMI) and RPCS3 (PS3). On a Series X|S, RetroArch
#      and XBSX2 are our own builds, and what the original RetroArch / XBSX2 apps held is copied over;
#   2. puts the free PlayStation BIOS (OpenBIOS) in place, and any BIOS files of your own that it finds in a
#      folder or drive you point it at;
#   3. tells Game Vault which BIOS files are there, so it can pick the right emulator for each system.
# Nothing copyrighted is downloaded or included: no games and no console BIOS files.
#
# Options (all optional; without them the script asks):
#   --console <address>   --user <name>   --password <password>
#   --bios-folder <path>  a folder or drive to search for your own BIOS files ("none" to skip)
#   --skip <names>        components to leave out, e.g. --skip RetroArch,Dolphin
#   --force <names>       install these again even when the console already has that version
#   --yes                 do not ask for confirmation

Console=""; User=""; Password=""; BiosFolder=""; Skip=""; Force=""; Yes=""
if [ -z "${GV_SETUP_LIB_ONLY:-}" ]; then
    while [ $# -gt 0 ]; do
        case "$1" in
            --console|-Console) Console="$2"; shift ;;
            --user|-User) User="$2"; shift ;;
            --password|-Password) Password="$2"; shift ;;
            --bios-folder|-BiosFolder) BiosFolder="$2"; shift ;;
            --skip|-Skip) Skip="$2"; shift ;;
            --force|-Force) Force="$2"; shift ;;
            --yes|-Yes|-y) Yes=1 ;;
            *) echo "unknown option: $1"; exit 1 ;;
        esac
        shift
    done
fi

here="$(cd "$(dirname "$0")" && pwd)"
if [ "$(uname)" = "Darwin" ]; then work="$HOME/Library/Caches/GameVaultSetup"; else work="${XDG_CACHE_HOME:-$HOME/.cache}/GameVaultSetup"; fi
cache="$work/downloads"
mkdir -p "$cache"
jar="$work/portal_cookies.txt"
rm -f "$jar"                         # a stale cookie file makes the console answer 403
login="$work/portal_login.txt"       # the user name and password for curl: in a file only this user can read,
trap 'rm -f "$login"' EXIT           # so they never show in the list of running programs

# colours as in the Windows setup
say()  { local c="0"; case "${2:-}" in Red) c="31";; Green) c="32";; Yellow) c="33";; White) c="1";; DarkGray) c="90";; Cyan) c="36";; esac
         printf '\033[%sm%s\033[0m\n' "$c" "$1"; }
head_() { echo ""; say "== $1" Cyan; }
ask()  { local a; read -r -p "$1" a; printf '%s' "$a"; }

# JSON and text helper (setup-helper.js): the Mac's own JavaScript, else Node.js, else Python 3 (Linux / macOS)
helper="$here/setup-helper.js"
py_bin=""
if command -v python3 >/dev/null 2>&1; then py_bin="python3"
elif command -v python >/dev/null 2>&1; then py_bin="python"; fi

py_js() {
    "${py_bin:-python3}" - "$@" 2>/dev/null <<'PYEOF'
import json, math, re, sys

NAMES = [
    "Up=DPadUp", "Right=DPadRight", "Down=DPadDown", "Left=DPadLeft", "Triangle=FaceNorth", "Circle=FaceEast",
    "Cross=FaceSouth", "Square=FaceWest", "Select=Back", "Start=Start", "L1=LeftShoulder", "L2=+LeftTrigger",
    "R1=RightShoulder", "R2=+RightTrigger", "L3=LeftStick", "R3=RightStick", "LUp=-LeftY", "LRight=+LeftX",
    "LDown=+LeftY", "LLeft=-LeftX", "RUp=-RightY", "RRight=+RightX", "RDown=+RightY", "RLeft=-RightX",
    "LargeMotor=LargeMotor", "SmallMotor=SmallMotor"
]

def pad_buttons(n):
    return [f"{k} = SDL-{n}/{v}" for k, v in (x.split("=", 1) for x in NAMES)]

def pad_section(text, port):
    m = re.search(rf"^\[Pad{port}\]\r?\n", text, re.M)
    if not m:
        return None
    start = m.start()
    body_start = m.end()
    m_next = re.search(r"^\[", text[body_start:], re.M)
    end = len(text) if not m_next else body_start + m_next.start()
    return {"start": start, "length": end - start, "body": text[body_start:end]}

def add_pad_buttons(text):
    nl = "\r\n" if "\r\n" in text else "\n"
    changed = False
    for n in range(2):
        sec = pad_section(text, n + 1)
        if not sec:
            continue
        lines = [l for l in re.split(r"\r?\n", sec["body"]) if l.strip()]
        if any(re.match(r"^Cross\s*=", l) for l in lines):
            continue
        type_line = next((l for l in lines if re.match(r"^Type\s*=", l)), "")
        ptype = re.sub(r"^Type\s*=\s*", "", type_line)
        if n == 1 and ptype == "None":
            first = pad_section(text, 1)
            first_body = first["body"] if first else ""
            lines = [l for l in re.split(r"\r?\n", first_body) if l.strip() and "SDL-" not in l]
            ptype = "DualShock2"
        if ptype != "DualShock2":
            continue
        section = nl.join([f"[Pad{n + 1}]"] + lines + pad_buttons(n) + ["", "", ""])
        text = text[:sec["start"]] + section + text[sec["start"] + sec["length"]:]
        changed = True
    return text if changed else None

def main():
    args = sys.argv[1:]
    if len(args) < 2:
        print("")
        return
    path, cmd, a = args[0], args[1], args[2:]
    try:
        with open(path, "rb") as f:
            text = f.read().decode("utf-8", errors="replace")
    except Exception:
        text = ""
    if cmd == "padfix":
        t = add_pad_buttons(text)
        if t is None:
            print("")
            return
        with open(a[0], "wb") as f:
            f.write(t.encode("utf-8"))
        print("changed")
        return
    if cmd == "hasPad1":
        print("yes" if re.search(r"^\[Pad1\]", text, re.M) else "")
        return
    try:
        d = json.loads(text)
    except Exception:
        print("")
        return
    if d is None:
        print("")
        return
    if cmd == "get" and isinstance(d, dict):
        v = d.get(a[0]) if a else None
        print("" if v is None else str(v))
    elif cmd == "setting" and isinstance(d, dict):
        s = next((x for x in (d.get("Settings") or []) if x.get("Name") == (a[0] if a else "")), None)
        print(str(s.get("Value")) if s and s.get("Value") is not None else "")
    elif cmd == "package" and isinstance(d, dict):
        pref = (a[0] if a else "").lower()
        def vkey(x):
            v = x.get("Version") or {}
            return tuple(int(v.get(k) or 0) for k in ("Major", "Minor", "Build", "Revision"))
        # the newest copy: after an update the console lists the old version next to the new one
        ps = [x for x in (d.get("InstalledPackages") or []) if str(x.get("PackageFullName", "")).lower().startswith(pref)]
        p = max(ps, key=vkey) if ps else None
        if not p:
            print("")
        else:
            v = p.get("Version") or {}
            ver = ".".join(str(v.get(k, "")) for k in ("Major", "Minor", "Build", "Revision"))
            # ready: 1 when a player account (not only the console's own DefaultAccount) has it, "" when not listed
            users = p.get("RegisteredUsers")
            ready = ""
            if users:
                ready = "1" if any(not re.search(r"DefaultAccount$", str(u.get("UserDisplayName") or ""), re.I) for u in users) else "0"
            print("	".join([str(p.get("PackageFullName", "")), str(p.get("PackageFamilyName") or ""), str(p.get("PackageRelativeId") or ""), ver, ready]))
    elif cmd == "busy" and isinstance(d, dict):
        print("1" if any(re.match(r"GamerDad\.", str(x.get("PackageFullName") or ""), re.I) for x in (d.get("Processes") or [])) else "")
    elif cmd == "state" and isinstance(d, dict):
        if d.get("Success"):
            print("ok")
        else:
            msg = f"{d.get('Reason') or ''} {d.get('CodeText') or ''}".strip()
            print(msg or "failed")
    elif cmd == "items" and isinstance(d, dict):
        out = [f"{'dir' if (int(i.get('Type', 0)) & 16) else 'file'}\t{i.get('Name', '')}" for i in (d.get("Items") or [])]
        print("\n".join(out))
    elif cmd == "release":
        if not isinstance(d, list):
            print("ERROR")
            return
        rx = re.compile(a[0] if a else "", re.I)
        # test releases (pre-releases) are skipped, as in setup-helper.js
        rels = sorted([x for x in d if not x.get("prerelease")], key=lambda x: str(x.get("published_at") or ""), reverse=True)
        for rel in rels:
            assets = [x for x in (rel.get("assets") or []) if rx.search(str(x.get("name", "")))]
            if not assets:
                continue
            as0 = assets[0]
            m = re.search(r"(\d+(\.\d+)+)", str(as0.get("name", "")))
            ver = m.group(1) if m else re.sub(r"^[^\d]*", "", str(rel.get("tag_name") or ""))
            size_mb = int(math.floor(float(as0.get("size", 0)) / 1048576.0 + 0.5))
            print("\t".join([str(as0.get("browser_download_url", "")), str(as0.get("name", "")), ver, str(size_mb)]))
            return
        print("")
    elif cmd == "stabletag":
        if not isinstance(d, list):
            print("ERROR")
            return
        st = sorted([x for x in d if not x.get("prerelease")], key=lambda x: str(x.get("published_at") or ""), reverse=True)
        print(re.sub(r"^v", "", str(st[0].get("tag_name", ""))) if st else "")
    else:
        print("")

main()
PYEOF
}

if command -v osascript >/dev/null 2>&1; then
    [ ! -f "$helper" ] && { say "setup-helper.js is missing: unzip the whole GameVault-Setup.zip and run this again." Red; exit 1; }
    js() { osascript -l JavaScript "$helper" "$@" 2>/dev/null; }
elif command -v node >/dev/null 2>&1 && [ -f "$helper" ]; then
    js() { node "$helper" "$@" 2>/dev/null; }
elif [ -n "$py_bin" ]; then
    js() { py_js "$@"; }
else
    say "This setup needs Python 3 or Node.js (or macOS)." Red
    exit 1
fi

# a file for curl -F, quoted: a comma or semicolon in its name would otherwise cut it up
form_file() { printf '%s=@"%s"' "$1" "$(printf '%s' "$2" | sed 's/[\\"]/\\&/g')"; }
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
in_list() { case ",$(lower "$2")," in *",$(lower "$1"),"*) return 0;; esac; return 1; }   # in_list item "a,b,c"
urlenc() {
    local LC_ALL=C s="$1" o="" c i
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        case "$c" in [a-zA-Z0-9.~_-]) o="$o$c" ;; *) o="$o$(printf '%%%02X' "'$c")" ;; esac
    done
    printf '%s' "$o"
}
b64() { urlenc "$(printf '%s' "$1" | base64 | tr -d '\n')"; }
# a console path like \LocalState\a b -> %5CLocalState%5Ca%20b
enc() {
    local out="" part first=1 parts
    IFS='\' read -r -a parts <<< "$1"
    for part in "${parts[@]}"; do
        if [ $first = 1 ]; then out="$(urlenc "$part")"; first=0; else out="$out%5C$(urlenc "$part")"; fi
    done
    printf '%s' "$out"
}
md5of() { if command -v md5 >/dev/null 2>&1; then md5 -q "$1"; else md5sum "$1" | cut -d' ' -f1; fi; }
sizeof() { wc -c < "$1" | tr -d ' '; }
unpack() {                           # a zip -> the folder it was unpacked into
    local dir="$1.files"
    if [ ! -d "$dir" ]; then
        mkdir -p "$dir"
        if command -v ditto >/dev/null 2>&1; then ditto -x -k "$1" "$dir"
        elif command -v unzip >/dev/null 2>&1; then unzip -q -o "$1" -d "$dir"
        elif [ -n "$py_bin" ]; then "$py_bin" -m zipfile -e "$1" "$dir"
        else say "Cannot unpack $1: install unzip or python3." Red >&2; return 1; fi
    fi
    printf '%s' "$dir"
}
# cleans a folder dragged into a Mac or Linux terminal (quotes, file:// URI with %20 escapes, or \ before spaces)
clean_path() {
    local p="$1"
    p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
    case "$p" in
        \'*\'|\"*\") p="${p:1:${#p}-2}" ;;
        *) p="$(printf '%s' "$p" | sed 's/\\\(.\)/\1/g')" ;;
    esac
    case "$p" in
        file://localhost/*) p="/${p#file://localhost/}"; p="${p//\\/\\\\}"; p="$(printf '%b' "${p//%/\\x}")" ;;
        file:///*) p="/${p#file:///}"; p="${p//\\/\\\\}"; p="$(printf '%b' "${p//%/\\x}")" ;;
    esac
    printf '%s' "$p"
}
# resolves a drive name alone (e.g. MYUSB) to /Volumes/MYUSB on Mac or /run/media/$USER/MYUSB, /media/..., /mnt/... on Linux
resolve_bios_folder() {
    local p; p="$(clean_path "$1")"
    if [ -n "$p" ] && [ "$p" != "none" ] && [ ! -e "$p" ]; then
        local u="${USER:-$(id -un 2>/dev/null)}" cand
        for cand in "/Volumes/$p" "/run/media/$u/$p" "/media/$u/$p" "/media/$p" "/mnt/$p"; do
            if [ -d "$cand" ]; then p="$cand"; break; fi
        done
    fi
    printf '%s' "$p"
}
if [ -n "${GV_SETUP_LIB_ONLY:-}" ]; then return 0 2>/dev/null || exit 0; fi
if ! command -v curl >/dev/null 2>&1; then
    say "curl is not installed. Install curl with your package manager (for example: sudo apt install curl) and run this again." Red
    exit 1
fi

say ""
say "Game Vault setup, by Skitzelles" White
say "Installs Game Vault, xemu and the emulators it uses on an Xbox in Dev Mode."
say "No games and no console BIOS files are downloaded or included."

# ---------------------------------------------------------------------------------------------------
head_ "1. The console"
if [ -z "$Console" ]; then
    say "On the Xbox: Dev Home > Remote Access Settings > enable Xbox Device Portal, and set a user name and"
    say "password there. Dev Home shows the console's address at the top left (for example 192.168.0.25)."
    Console="$(ask "Console address: ")"
fi
Console="$(printf '%s' "$Console" | sed -E 's#^https?://##; s#[:/].*$##' | tr -d ' ')"
[ -z "$User" ] && User="$(ask "Device Portal user name: ")"
if [ -z "$Password" ]; then read -r -s -p "Device Portal password: " Password; echo; fi
B="https://$Console:11443"
( umask 077; esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
  printf 'user = "%s:%s"\n' "$(esc "$User")" "$(esc "$Password")" > "$login" )

portal() { curl -sk -K "$login" -b "$jar" -c "$jar" "$@"; }
token() {
    portal "$B/api/os/info" -o /dev/null
    [ -f "$jar" ] && awk -F'\t' 'NF >= 7 && $6 == "CSRF-Token" { t = $7 } END { printf "%s", t }' "$jar"
}

rm -f "$work/info.json"; portal -m 15 "$B/api/os/info" -o "$work/info.json"
platform="$(js "$work/info.json" get Platform)"
if [ -z "$platform" ]; then
    say "Could not reach the console's Device Portal at $B." Red
    say "Check: the console is on and in Dev Mode, the address is right, Device Portal is enabled in Dev Home,"
    say "and the user name and password are the ones set there. Then run this again."
    exit 1
fi
say "Connected: $platform \"$(js "$work/info.json" get ComputerName)\"" Green
series=""; case "$platform" in *Series*) series=1 ;; esac

# Dev Home's "treat UWP apps as games by default" (Device Portal setting DefaultUWPContentTypeToGame): apps
# installed after it is on (and the console restarted) start as type Game with full memory.
rm -f "$work/settings.json"; portal -m 15 "$B/ext/settings" -o "$work/settings.json"
gt="$(js "$work/settings.json" setting DefaultUWPContentTypeToGame)"
if [ -n "$gt" ] && [ "$gt" != "true" ]; then
    tok="$(token)"
    portal -m 15 -X PUT -H "X-CSRF-Token: $tok" -H "Content-Type: application/json" --data-binary '{"Value":"true"}' \
        "$B/ext/settings/DefaultUWPContentTypeToGame" -o /dev/null
    say "   new apps will start as type Game (takes effect after the console restarts)" DarkGray
fi

# installed <prefix>: sets P_FULL, P_FAMILY, P_RELID, P_VER of the first package whose name starts with it
installed() {
    P_FULL=""; P_FAMILY=""; P_RELID=""; P_VER=""; P_READY=""
    rm -f "$work/packages.json"; portal "$B/api/app/packagemanager/packages" -o "$work/packages.json"
    local line; line="$(js "$work/packages.json" package "$1")"
    [ -z "$line" ] && return 1
    IFS=$'\t' read -r P_FULL P_FAMILY P_RELID P_VER P_READY <<EOF
$line
EOF
    return 0
}

# ---------------------------------------------------------------------------------------------------
# Downloads. A finished download leaves a ".ok" file next to it, so an interrupted one is fetched again.
fetch() {                            # fetch <url> <name> -> the file
    local file="$cache/$2"
    if [ -f "$file.ok" ] && [ -f "$file" ]; then printf '%s' "$file"; return 0; fi
    rm -f "$file" "$file.ok"
    say "   downloading $2" >&2
    if ! curl -L --fail --retry 3 -# -o "$file" "$1" || [ ! -f "$file" ]; then return 1; fi
    printf '%s' "$1" > "$file.ok"
    printf '%s' "$file"
}
# Newest release of a GitHub project that has a file matching a pattern: sets S_URL, S_NAME, S_VER, S_SIZE.
releases() { rm -f "$work/releases.json"; curl -sL -m 30 -H "User-Agent: GameVaultSetup" "https://api.github.com/repos/$1/releases?per_page=${2:-30}" -o "$work/releases.json"; }
# The same from GitHub's ordinary web pages, when its list service refuses (60 questions an hour for a whole internet
# connection, and one run asks about 20). The release marked "Latest" first, never a test release; then the releases
# page, where test releases say "Pre-release".
no_api=""
from_pages() {                       # from_pages <repo> <pattern>
    local tag tags f page tried=" "
    for page in 0 1 2 3; do
        # (RetroArch: "Latest" stays on the big package with every core in it, the newer one is small)
        if [ "$page" = 0 ] && [ "$1" = "skitzellez/RetroArch-GameVault" ]; then continue; fi
        if [ "$page" = 0 ]; then
            tags="$(curl -sIL -m 30 -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest" | sed -n 's#.*/releases/tag/\([^/?#]*\)$#\1#p')"
        else
            tags="$(curl -sL -m 30 "https://github.com/$1/releases?page=$page" | tr '\n' ' ' | awk '{ n = split($0, a, "<section"); for (i = 2; i <= n; i++) if (a[i] !~ />[ \t]*Pre-release[ \t]*</ && match(a[i], /\/releases\/tag\/[^"\/?#]+"/)) print substr(a[i], RSTART + 14, RLENGTH - 15) }')"
        fi
        for tag in $tags; do
            case "$tried" in *" $tag "*) continue ;; esac
            tried="$tried$tag "
            f="$(curl -sL -m 30 "https://github.com/$1/releases/expanded_assets/$tag" | grep -oE 'href="/[^"]+/releases/download/[^"]+"' | sed 's/^href="//; s/"$//' |
                while IFS= read -r f; do if printf '%s' "${f##*/}" | grep -qE "$(printf '%s' "$2" | sed 's/\\d/[0-9]/g')"; then printf '%s' "$f"; break; fi; done)"
            [ -n "$f" ] || continue
            S_URL="https://github.com$f"; S_NAME="${f##*/}"
            S_VER="$(printf '%s' "$S_NAME" | grep -oE '[0-9]+(\.[0-9]+)+' | head -1)"; [ -n "$S_VER" ] || S_VER="$(printf '%s' "$tag" | sed 's/^[^0-9]*//')"
            S_SIZE="$(curl -sIL -m 30 "$S_URL" | tr -d '\r' | awk 'tolower($1) == "content-length:" { n = $2 } END { printf "%d", n / 1048576 + 0.5 }')"
            return 0
        done
    done
    return 1
}
from_github() {                      # from_github <repo> <pattern> [count]
    local line=ERROR
    if [ -z "$no_api" ]; then
        releases "$1" "${3:-30}"
        line="$(js "$work/releases.json" release "$2")"
        if [ "$line" = "ERROR" ] || [ ! -s "$work/releases.json" ]; then no_api=1; fi
    fi
    if [ -n "$no_api" ]; then
        from_pages "$1" "$2" && return 0
        S_ERR="could not read the releases of $1. Check this computer's internet connection, or try again in an hour"; return 1
    fi
    if [ -z "$line" ]; then S_ERR="no file matching $2 in the releases of $1"; return 1; fi
    IFS=$'\t' read -r S_URL S_NAME S_VER S_SIZE <<EOF
$line
EOF
    return 0
}

KEYS="GameVault xbased xemu Xenia RetroArch Dolphin Cemu Flash OpenBOR Web FlycastGV RPCS3 Vita VPinball Ymir Azahar PS1 XBSX2 PPSSPP Flycast Moonlight"
# comp <key>: sets C_TITLE, C_PREFIX, C_SERIESONLY
comp() {
    C_SERIESONLY=""
    case "$1" in
        GameVault) C_TITLE="Game Vault (the launcher)"; C_PREFIX="GamerDad.GameVault_" ;;
        # Original Xbox: xbased for Game Vault (Series X|S only), the main one since 0.16.1.3203; xemu the backup.
        xbased) C_TITLE="xbased for Game Vault (original Xbox)"; C_PREFIX="GamerDad.xbased"; C_SERIESONLY=1 ;;
        xemu) C_TITLE="xemu (original Xbox, backup)"; C_PREFIX="GamerDad.Xemu" ;;
        # Xbox 360: Xenia for Game Vault (Series X|S only).
        Xenia) C_TITLE="Xenia for Game Vault (Xbox 360)"; C_PREFIX="GamerDad.XeniaForGameVault"; C_SERIESONLY=1 ;;
        # Series X|S: our builds (any USB drive, saves on it). Xbox One: the original ones, built for its older CPU.
        RetroArch) C_TITLE="RetroArch (PlayStation, cartridge and CD systems)"
                   if [ -n "$series" ]; then C_PREFIX="GamerDad.RetroArchForGameVault"; else C_PREFIX="1e4cf179-f3c2-404f-b9f3-cb2070a5aad8"; fi ;;
        Dolphin) C_TITLE="Dolphin for Game Vault (GameCube, Wii)"; C_PREFIX="GamerDad.DolphinForGameVault" ;;
        # Wii U: Cemu for Game Vault (Series X|S only), built on PrismFox67's Xbox port of Cemu.
        Cemu) C_TITLE="Cemu for Game Vault (Wii U)"; C_PREFIX="GamerDad.CemuForGameVault"; C_SERIESONLY=1 ;;
        # Flash games: Flash for Game Vault (Ruffle in the console's web engine), tested on Series X|S only.
        Flash) C_TITLE="Flash for Game Vault (Flash games)"; C_PREFIX="GamerDad.FlashForGameVault"; C_SERIESONLY=1 ;;
        # (OpenBOR, Web, Flycast for Game Vault and RPCS3 were only in the Windows setup or on the phone update page;
        # owner 2026-11-13: "add everything to the setup")
        OpenBOR) C_TITLE="OpenBOR for Game Vault (beat 'em up games)"; C_PREFIX="GamerDad.OpenBORForGameVault"; C_SERIESONLY=1 ;;
        Web) C_TITLE="Web for Game Vault (websites in the WEB menu)"; C_PREFIX="GamerDad.WebForGameVault" ;;
        FlycastGV) C_TITLE="Flycast for Game Vault (NAOMI and Atomiswave arcade games)"; C_PREFIX="GamerDad.FlycastForGameVault"; C_SERIESONLY=1 ;;
        RPCS3) C_TITLE="RPCS3 for Game Vault (PlayStation 3)"; C_PREFIX="GamerDad.RPCS3ForGameVault"; C_SERIESONLY=1 ;;
        Vita) C_TITLE="Game Vault · PS Vita (PlayStation Vita)"; C_PREFIX="GamerDad.VitaForGameVault"; C_SERIESONLY=1 ;;
        VPinball) C_TITLE="Game Vault · Visual Pinball (pinball tables)"; C_PREFIX="GamerDad.VPinballForGameVault"; C_SERIESONLY=1 ;;
        Ymir) C_TITLE="Game Vault · Ymir (Sega Saturn)"; C_PREFIX="GamerDad.YmirForGameVault"; C_SERIESONLY=1 ;;
        Azahar) C_TITLE="Game Vault · Azahar (Nintendo 3DS)"; C_PREFIX="GamerDad.AzaharForGameVault"; C_SERIESONLY=1 ;;
        PS1) C_TITLE="DuckStation for Game Vault (PlayStation)"; C_PREFIX="GamerDad.GameVaultPS1"; C_SERIESONLY=1 ;;
        XBSX2) C_TITLE="XBSX2 (PlayStation 2)"
               if [ -n "$series" ]; then C_PREFIX="GamerDad.XBSX2ForGameVault"; else C_PREFIX="595c25f0-b370-4d7a-9b14-3027fbd69ecf"; fi ;;
        PPSSPP) C_TITLE="PPSSPP for Game Vault (PSP)"; C_PREFIX="GamerDad.PPSSPPForGameVault" ;;
        Flycast) C_TITLE="Flycast (Dreamcast)"; C_PREFIX="AF75D068-D5AC-3D3C-B52A-2791C2F3491A" ;;
        # Moonlight (TheElixZammuto/moonlight-xbox, GPL-3.0, not ours): streams games from a PC running Sunshine or
        # GeForce Experience. Its Dev Mode build also needs Microsoft's XAML runtime (S_EXTRA_*, same release).
        Moonlight) C_TITLE="Moonlight (stream games from your PC)"; C_PREFIX="50497EliaZammuto.MoonlightUWP" ;;
    esac
}
# comp_get <key>: where to download it; sets S_URL, S_NAME, S_VER, S_SIZE, S_ZIP, S_EXTRA_URL, S_EXTRA_NAME
# (a second runtime package it needs; S_ERR on failure)
comp_get() {
    S_ZIP=""; S_ERR=""; S_EXTRA_URL=""; S_EXTRA_NAME=""
    case "$1" in
        GameVault) from_github "skitzellez/xbox-game-vault" '^GameVault_.*x64\.appx$' ;;
        xbased) from_github "skitzellez/xbased-GameVault" '^xbasedForGameVault_.*_x64\.appx$' ;;
        xemu) from_github "skitzellez/xemu-uwp" '^Xemu_.*x64\.appx$' ;;
        Xenia) from_github "skitzellez/Xenia-GameVault" '^XeniaForGameVault_.*_x64\.appx$' ;;
        RetroArch) if [ -n "$series" ]; then from_github "skitzellez/RetroArch-GameVault" '^RetroArch-for-GameVault_.*x64\.appx$'
                   else from_github "XboxEmulationHub/RetroArch" '^RetroArch-XboxOne-AllCores\.appx$' && S_VER=""; fi ;;
        Dolphin) from_github "skitzellez/Dolphin-GameVault" '^DolphinForGameVault_.*_x64\.appx$' ;;
        Cemu) from_github "skitzellez/Cemu-GameVault" '^CemuForGameVault_.*_x64\.appx$' ;;
        Flash) from_github "skitzellez/Flash-GameVault" '^FlashForGameVault_.*_x64\.appx$' ;;
        OpenBOR) from_github "skitzellez/OpenBOR-GameVault" '^OpenBORForGameVault_.*_x64\.appx$' ;;
        Web) from_github "skitzellez/Web-GameVault" '^WebForGameVault_.*_x64\.appx$' ;;
        FlycastGV) from_github "skitzellez/Flycast-GameVault" '^FlycastForGameVault_.*_x64\.appx$' ;;
        RPCS3) from_github "skitzellez/RPCS3-GameVault" '^RPCS3ForGameVault_.*_x64\.appx$' ;;
        Vita) from_github "skitzellez/Vita-GameVault" '^VitaForGameVault_.*_x64.appx$' ;;
        VPinball) from_github "skitzellez/VPinball-GameVault" '^VPinballForGameVault_.*_x64\.appx$' ;;
        Ymir) from_github "skitzellez/Ymir-GameVault" '^YmirForGameVault_.*_x64\.appx$' ;;
        Azahar) from_github "skitzellez/Azahar-GameVault" '^AzaharForGameVault_.*_x64\.appx$' ;;
        PS1) from_github "skitzellez/PS1-GameVault" '^GameVaultPS1_.*_x64\.appx$' ;;
        XBSX2) if [ -n "$series" ]; then from_github "skitzellez/XBSX2-GameVault" '^XBSX2-for-GameVault_.*\.msixbundle$'
               else from_github "XboxEmulationHub/XBSX2" 'SSE4\.msixbundle$'; fi ;;
        PPSSPP) from_github "skitzellez/PPSSPP-GameVault" '^PPSSPPForGameVault_.*_x64\.appx$' ;;
        # the original PPSSPP's download: only its runtime copy is used now (see vclibs)
        PPSSPPOrig) releases "hrydgard/ppsspp"
                local tag; tag="$(js "$work/releases.json" stabletag)"
                if [ -z "$tag" ] || [ "$tag" = "ERROR" ]; then S_ERR="could not read the release list of hrydgard/ppsspp"; return 1; fi
                S_URL="https://www.ppsspp.org/files/$(printf '%s' "$tag" | tr . _)/ppsspp_uwp.zip"; S_NAME="ppsspp_uwp_$tag.zip"
                S_VER="$tag"; S_SIZE=28; S_ZIP=1 ;;
        Flycast) from_github "flyinghead/flycast" '^flycast-.*\.appx$' ;;
        Moonlight) from_github "TheElixZammuto/moonlight-xbox" '^Microsoft\.UI\.Xaml\..*\.appx$' || return 1
                   S_EXTRA_URL="$S_URL"; S_EXTRA_NAME="$S_NAME"
                   from_github "TheElixZammuto/moonlight-xbox" '^moonlight-xbox-dx_.*_x64\.msixbundle$' ;;
    esac
}

# ---------------------------------------------------------------------------------------------------
head_ "2. What will be installed"
PKEY=(); PNEW=(); PSIZE=(); PURL=(); PNAME=(); PZIP=(); PXURL=(); PXNAME=(); n=0
for k in $KEYS; do
    comp "$k"
    if in_list "$k" "$Skip"; then say "$(printf '   %-52s left out (--skip)' "$C_TITLE")"; continue; fi
    if [ -n "$C_SERIESONLY" ] && [ -z "$series" ]; then say "$(printf '   %-52s needs an Xbox Series X|S' "$C_TITLE")" DarkGray; continue; fi
    if ! comp_get "$k"; then say "$(printf '   %-52s cannot be checked: %s' "$C_TITLE" "$S_ERR")" Yellow; continue; fi
    have=""; installed "$C_PREFIX" && have=1
    # "2.7" on the download page and "2.7.1.0" on the console are the same release
    same=""
    if [ -n "$have" ]; then case "$P_VER" in "$S_VER"*) same=1 ;; esac; fi
    if [ -n "$same" ] && ! in_list "$k" "$Force"; then
        say "$(printf '   %-52s already installed (%s)' "$C_TITLE" "$P_VER")" DarkGray
    else
        if [ -n "$have" ]; then what="update $P_VER -> $S_VER"; else what="install $S_VER"; fi
        say "$(printf '   %-52s %s, %s MB' "$C_TITLE" "$what" "$S_SIZE")" White
        PKEY[$n]="$k"; PNEW[$n]="$([ -z "$have" ] && echo 1)"; PURL[$n]="$S_URL"; PNAME[$n]="$S_NAME"; PZIP[$n]="$S_ZIP"
        PXURL[$n]="$S_EXTRA_URL"; PXNAME[$n]="$S_EXTRA_NAME"; PSIZE[$n]="$S_SIZE"; n=$((n + 1))
    fi
done
# Choose what to install: a tick list in the terminal (arrow keys move, Space ticks or unticks, A = all or none,
# Enter installs, Q installs nothing). All are ticked to start. Without a real terminal (input piped in): type
# numbers instead. Game Vault itself is always installed when it is in the list: nothing else starts without it.
# KEEP[i] = 1 for every plan row that stays.
pick_boxes() {
    local cur=0 i k k2 rows=$n first=1 cnt mb mark arrow line
    local B=$'\033[1m' D=$'\033[90m' G=$'\033[32m' C=$'\033[36m' R=$'\033[0m'
    printf '\033[?25l'                                             # hide the cursor while the list is up
    trap 'printf "\033[?25h\n"; exit 130' INT
    while :; do
        [ -z "$first" ] && printf '\033[%dA' $((rows + 4))         # back to the top of the list to draw it again
        first=""
        printf '\r\033[K%s   Choose What to Install%s\n' "$B" "$R"
        printf '\r\033[K%s   Arrows move, Space ticks, A = all or none, Enter installs, Q quits%s\n' "$D" "$R"
        cnt=0; mb=0
        for ((i = 0; i < n; i++)); do
            comp "${PKEY[$i]}"
            if [ "${KEEP[$i]}" = 1 ]; then mark="${G}[x]${R}"; cnt=$((cnt + 1)); mb=$((mb + ${PSIZE[$i]:-0})); else mark="[ ]"; fi
            if [ "$i" = "$cur" ]; then arrow="${C}>${R}"; else arrow=" "; fi
            if [ "${PKEY[$i]}" = "GameVault" ]; then line="${D}Always Installed${R}"
            elif [ -n "${PNEW[$i]}" ]; then line="${D}New, ${PSIZE[$i]} MB${R}"
            else line="${D}Update, ${PSIZE[$i]} MB${R}"; fi
            printf '\r\033[K %s %s %-52s %s\n' "$arrow" "$mark" "$C_TITLE" "$line"
        done
        printf '\r\033[K\n'
        printf '\r\033[K   %s of %s selected, about %s MB\n' "$cnt" "$n" "$mb"
        IFS= read -rsn1 k
        case "$k" in
            $'\033') IFS= read -rsn2 -t 1 k2
                     case "$k2" in '[A') [ "$cur" -gt 0 ] && cur=$((cur - 1)) ;; '[B') [ "$cur" -lt $((n - 1)) ] && cur=$((cur + 1)) ;; esac ;;
            k|K) [ "$cur" -gt 0 ] && cur=$((cur - 1)) ;;
            j|J) [ "$cur" -lt $((n - 1)) ] && cur=$((cur + 1)) ;;
            ' ') [ "${PKEY[$cur]}" != "GameVault" ] && { if [ "${KEEP[$cur]}" = 1 ]; then KEEP[$cur]=0; else KEEP[$cur]=1; fi; } ;;
            a|A) mark=0; for ((i = 0; i < n; i++)); do [ "${PKEY[$i]}" != "GameVault" ] && [ "${KEEP[$i]}" != 1 ] && mark=1; done
                 for ((i = 0; i < n; i++)); do [ "${PKEY[$i]}" != "GameVault" ] && KEEP[$i]=$mark; done ;;
            q|Q) for ((i = 0; i < n; i++)); do KEEP[$i]=0; done; break ;;
            '') [ "$cnt" -gt 0 ] && break ;;
        esac
    done
    printf '\033[?25h'; trap - INT
}

pick_typed() {
    local PICK=() i j s part bad want a1 a2
    echo
    for ((i = 0; i < n; i++)); do
        [ "${PKEY[$i]}" = "GameVault" ] && continue
        PICK+=("$i"); comp "${PKEY[$i]}"
        say "$(printf '   %2d. %s' "${#PICK[@]}" "$C_TITLE")" White
    done
    s="$(IFS=,; echo "${PKEY[*]:0:n}")"; in_list GameVault "$s" && say "   Game Vault (the launcher) is always installed." DarkGray
    while :; do
        s="$(ask "Type the numbers you want, like 1,3,5 or 2-6 (Enter = all, N = none): ")"
        [ -z "${s// /}" ] && return
        case "$s" in [nN]*) for ((i = 0; i < n; i++)); do KEEP[$i]=0; done; return ;; esac
        want=(); bad=""
        for part in $(printf '%s' "$s" | tr ',;' '  '); do
            if [[ "$part" =~ ^([0-9]+)-([0-9]+)$ ]]; then
                a1=$((10#${BASH_REMATCH[1]})); a2=$((10#${BASH_REMATCH[2]})); [ "$a1" -gt "$a2" ] && { j=$a1; a1=$a2; a2=$j; }
                for ((j = a1; j <= a2; j++)); do want+=("$j"); done
            elif [[ "$part" =~ ^[0-9]+$ ]]; then want+=("$((10#$part))")
            else bad=1; fi
        done
        for j in "${want[@]}"; do { [ "$j" -lt 1 ] || [ "$j" -gt "${#PICK[@]}" ]; } && bad=1; done
        if [ -n "$bad" ] || [ "${#want[@]}" -eq 0 ]; then say "   Please use numbers from 1 to ${#PICK[@]}." Yellow; continue; fi
        for ((i = 0; i < n; i++)); do [ "${PKEY[$i]}" != "GameVault" ] && KEEP[$i]=0; done
        for j in "${want[@]}"; do KEEP[${PICK[$((j - 1))]}]=1; done
        return
    done
}

if [ "$n" -gt 0 ] && [ -z "$Yes" ]; then
    KEEP=(); for ((i = 0; i < n; i++)); do KEEP[$i]=1; done
    echo
    if [ -t 0 ] && [ -t 1 ]; then pick_boxes; else pick_typed; fi
    # Q or N installs nothing at all, Game Vault included
    m=0
    for ((i = 0; i < n; i++)); do
        if [ "${KEEP[$i]}" = 1 ]; then
            PKEY[$m]="${PKEY[$i]}"; PNEW[$m]="${PNEW[$i]}"; PURL[$m]="${PURL[$i]}"; PNAME[$m]="${PNAME[$i]}"
            PZIP[$m]="${PZIP[$i]}"; PXURL[$m]="${PXURL[$i]}"; PXNAME[$m]="${PXNAME[$i]}"; PSIZE[$m]="${PSIZE[$i]}"; m=$((m + 1))
        fi
    done
    n=$m
    if [ "$n" -gt 0 ]; then
        say "   Installing:" White
        for ((i = 0; i < n; i++)); do comp "${PKEY[$i]}"; say "      $C_TITLE" White; done
        say "   Anything left out can be added later: run this setup again." DarkGray
    else
        say "   Nothing chosen, so nothing is installed." Yellow
    fi
fi

# The Visual C++ runtime package every one of these apps depends on. It comes inside PPSSPP's official
# download (signed by Microsoft); the console keeps one copy for all apps.
VCLIBS=""
vclibs() {
    # the newer runtime first (14.0.33519, kept on its own release): XBSX2 2.0.9.14+ needs it; PPSSPP's copy is older
    if [ -z "$VCLIBS" ]; then
        VCLIBS="$(fetch "https://github.com/skitzellez/xbox-game-vault/releases/download/runtime-vclibs/Microsoft.VCLibs.x64.14.00.appx" \
                         "Microsoft.VCLibs.x64.14.00-33519.appx")" || VCLIBS=""
    fi
    if [ -z "$VCLIBS" ]; then
        comp_get PPSSPPOrig || return 1
        local zip; zip="$(fetch "$S_URL" "$S_NAME")" || return 1
        VCLIBS="$(find "$(unpack "$zip")" -type f -path '*/x64/*' -name 'Microsoft.VCLibs.x64*.appx' | head -n 1)"
    fi
    printf '%s' "$VCLIBS"
}

# install_package <file> [dependency] [second dependency]: prints "ok" or why it failed
install_package() {
    local tok name s i
    local form=(-F "$(form_file f "$1")")
    [ -n "$2" ] && form+=(-F "$(form_file dep "$2")")
    [ -n "$3" ] && form+=(-F "$(form_file dep1 "$3")")
    tok="$(token)"
    name="$(urlenc "$(basename "$1")")"
    portal -m 1800 -H "X-CSRF-Token: $tok" -H "Expect:" "${form[@]}" "$B/api/app/packagemanager/package?package=$name" -o /dev/null
    for ((i = 0; i < 300; i++)); do
        sleep 2
        rm -f "$work/state.json"; portal "$B/api/app/packagemanager/state" -o "$work/state.json"
        s="$(cat "$work/state.json" 2>/dev/null)"
        case "$s" in ""|*"in progress"*) continue ;; esac
        js "$work/state.json" state
        return 0
    done
    printf '%s' "the console did not finish within ten minutes"
}

head_ "3. Installing"
FAILED=""; FIRSTSTART=""; FRESH=""  # FRESH: apps this run installed for the first time
[ "$n" = 0 ] && say "   nothing to install" DarkGray
for ((i = 0; i < n; i++)); do
    k="${PKEY[$i]}"; comp_name="${PNAME[$i]}"; url="${PURL[$i]}"; zip="${PZIP[$i]}"
    comp "$k"
    say " - $C_TITLE" White
    if ! file="$(fetch "$url" "$comp_name")"; then say "   FAILED: download failed: $url" Red; FAILED="$FAILED, $C_TITLE"; continue; fi
    if [ -n "$zip" ]; then
        # the package inside the download, not the runtime packages in its Dependencies folder
        file="$(find "$(unpack "$file")" -type f \( -iname '*.msix' -o -iname '*.msixbundle' -o -iname '*.appx' \) ! -path '*Dependencies*' | head -n 1)"
        if [ -z "$file" ]; then say "   FAILED: no package found inside the download" Red; FAILED="$FAILED, $C_TITLE"; continue; fi
    fi
    say "   sending to the console and installing (large ones take a few minutes)"
    extra=""
    if [ -n "${PXURL[$i]}" ] && ! extra="$(fetch "${PXURL[$i]}" "${PXNAME[$i]}")"; then   # Moonlight: the XAML runtime
        say "   FAILED: download failed: ${PXURL[$i]}" Red; FAILED="$FAILED, $C_TITLE"; continue
    fi
    r="$(install_package "$file" "$(vclibs)" "$extra")"
    # believe the console's package list, not only its answer
    if [ "$r" = "ok" ] && installed "$C_PREFIX"; then
        say "   done" Green
        # every emulator Game Vault starts (Game Vault itself is started at the end; Moonlight is not one)
        [ "$k" != GameVault ] && [ "$k" != Moonlight ] && FIRSTSTART="$FIRSTSTART $k"
        [ -n "${PNEW[$i]}" ] && FRESH="$FRESH $k"
    else
        say "   FAILED: $r" Red; FAILED="$FAILED, $C_TITLE"
    fi
done

# Game Vault's Install Emulators button (press RT in Game Vault): the console lets an app install others only after
# this one setting, made from a computer. Game Vault alone gets it. Without it everything else works as before.
install_button() {
    installed "GamerDad.GameVault_" || return 0
    local user pass alone="" ok=""
    rm -f "$work/dev.json"; ( umask 077; portal -m 15 "$B/ext/smb/developerfolder" -o "$work/dev.json" )
    user="$(js "$work/dev.json" get Username)"; pass="$(js "$work/dev.json" get Password)"; rm -f "$work/dev.json"
    if [ -n "$user" ] && [ -n "$pass" ] && command -v ssh >/dev/null 2>&1; then
        # the console's own password goes over in the environment, never on a command line
        printf '#!/bin/sh\nprintf "%%s\\n" "$GV_ASK"\n' > "$work/ask.sh"; chmod 700 "$work/ask.sh"
        command -v setsid >/dev/null 2>&1 && alone="setsid -w"
        GV_ASK="$pass" SSH_ASKPASS="$work/ask.sh" SSH_ASKPASS_REQUIRE=force DISPLAY="${DISPLAY:-gamevault:0}" \
            $alone ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=10 \
            -o ServerAliveInterval=10 -o ServerAliveCountMax=3 -o PubkeyAuthentication=no -o NumberOfPasswordPrompts=1 \
            "$user@$Console" "CheckNetIsolation LoopbackExempt -a -n=${P_FULL%%_*}_${P_FULL##*_}" </dev/null >/dev/null 2>&1 && ok=1
        rm -f "$work/ask.sh"
    fi
    if [ -n "$ok" ]; then say "   Game Vault's Install Emulators button is on: press RT in Game Vault to install or update emulators" Green
    else say "   Game Vault's Install Emulators button could not be turned on; your phone and this setup still work" Yellow; fi
}
install_button

# ---------------------------------------------------------------------------------------------------
# Files into an app's own folder on the console.
MADE=" "
make_dir() {                         # make_dir <package> <\LocalState\a\b>, one level at a time
    local pfn="$1" parent="" part key tok parts
    IFS='\' read -r -a parts <<< "$2"
    for part in "${parts[@]}"; do
        [ -z "$part" ] && continue
        if [ -z "$parent" ]; then parent="\\$part"; continue; fi
        key="$pfn|$parent\\$part"
        case "$MADE" in *" $key "*) parent="$parent\\$part"; continue ;; esac
        tok="$(token)"
        portal -X POST -H "X-CSRF-Token: $tok" -H "Content-Length: 0" \
            "$B/api/filesystem/apps/folder?knownfolderid=LocalAppData&packagefullname=$pfn&path=$(enc "$parent")&newfoldername=$(urlenc "$part")" -o /dev/null
        MADE="$MADE$key "
        parent="$parent\\$part"
    done
}
put_file() {                         # put_file <package> <dir> <local file> <name on the console>
    make_dir "$1" "$2"
    local tmp="$work/upload" tok code
    mkdir -p "$tmp"; cp -f "$3" "$tmp/$4"
    tok="$(token)"
    code="$(portal -m 600 -H "X-CSRF-Token: $tok" -H "Expect:" -F "$(form_file f "$tmp/$4")" \
        "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$1&path=$(enc "$2")" -o /dev/null -w "%{http_code}")"
    rm -f "$tmp/$4"
    [ "$code" = "200" ]
}
get_file() {                         # get_file <package> <dir> <name> <local file>: true when it was there
    rm -f "$4"
    local code; code="$(portal -m 1800 "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$1&filename=$(urlenc "$3")&path=$(enc "$2")" -o "$4" -w "%{http_code}")"
    [ "$code" = "200" ] && [ -f "$4" ]
}
start_app() {                        # uses P_FULL and P_RELID from installed
    local tok; tok="$(token)"
    portal -X POST -H "X-CSRF-Token: $tok" -H "Content-Length: 0" "$B/api/taskmanager/app?appid=$(b64 "$P_RELID")&package=$(b64 "$P_FULL")" -o /dev/null
}
stop_app() {
    local tok; tok="$(token)"
    portal -X DELETE -H "X-CSRF-Token: $tok" "$B/api/taskmanager/app?package=$(b64 "$P_FULL")" -o /dev/null
}

# A Device Portal install is ready only for the console's own account until the app is started once; until then
# Game Vault cannot start it for the player (the console says 0x80070002). One start through the portal does it.
# Also every emulator that was ALREADY on the console but is still only the console's own (an install by an older
# setup or a phone update; 11-25 the owner's Flash, OpenBOR and Visual Pinball showed as "not installed").
for k in $KEYS; do
    [ "$k" = GameVault ] || [ "$k" = Moonlight ] && continue
    case " $FIRSTSTART " in *" $k "*) continue ;; esac
    comp "$k"
    installed "$C_PREFIX" || continue
    [ "$P_READY" = 0 ] && FIRSTSTART="$FIRSTSTART $k"
done
for k in $FIRSTSTART; do
    comp "$k"
    installed "$C_PREFIX" || continue
    say "   starting $C_TITLE once so the console makes it ready for you" DarkGray
    start_app; sleep 10; stop_app
done

items() {                            # items <package> <dir>: "dir|file<TAB>name" lines
    rm -f "$work/items.json"; portal -m 60 "$B/api/filesystem/apps/files?knownfolderid=LocalAppData&packagefullname=$1&path=$(enc "$2")" -o "$work/items.json"
    js "$work/items.json" items
}
# Copies folders and files of an app's LocalState into another app's, leaving alone what the new one has.
# Settings files get the old package's folder names replaced by the new one's.
copy_app_data() {                    # copy_app_data <from pkg> <from family> <to pkg> <to family> <names...>
    local from="$1" oldfam="$2" to="$3" newfam="$4"; shift 4
    local tmp="$work/move" count=0 qd=() qn=() qt=() h=0 t=0 type name dir path have_dir="" have="" f code tok
    mkdir -p "$tmp"
    while IFS=$'\t' read -r type name; do
        [ -z "$name" ] && continue
        for want in "$@"; do if [ "$want" = "$name" ]; then qd[$t]='\LocalState'; qn[$t]="$name"; qt[$t]="$type"; t=$((t + 1)); fi; done
    done <<EOF
$(items "$from" '\LocalState')
EOF
    while [ "$h" -lt "$t" ]; do
        dir="${qd[$h]}"; name="${qn[$h]}"; type="${qt[$h]}"; h=$((h + 1))
        path="$dir\\$name"
        if [ "$type" = "dir" ]; then
            make_dir "$to" "$path"
            while IFS=$'\t' read -r type name; do
                [ -z "$name" ] && continue
                qd[$t]="$path"; qn[$t]="$name"; qt[$t]="$type"; t=$((t + 1))
            done <<EOF
$(items "$from" "$path")
EOF
            continue
        fi
        if [ "$have_dir" != "$dir" ]; then have_dir="$dir"; have="$(items "$to" "$dir" | cut -f2 | tr '[:upper:]' '[:lower:]')"; fi
        if printf '%s\n' "$have" | grep -qxF "$(lower "$name")"; then continue; fi
        f="$tmp/$name"
        get_file "$from" "$dir" "$name" "$f"
        case "$(lower "$name")" in *.cfg|*.ini|*.opt|*.lpl|*.rmp)
            if [ -n "$oldfam" ] && [ -n "$newfam" ]; then
                sed "s/$(printf '%s' "$oldfam" | sed 's/[.[\*^$/]/\\&/g')/$newfam/g" "$f" > "$f.new" && mv -f "$f.new" "$f"
            fi ;;
        esac
        tok="$(token)"
        code="$(portal -m 1800 -H "X-CSRF-Token: $tok" -H "Expect:" -F "$(form_file f "$f")" \
            "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$to&path=$(enc "$dir")" -o /dev/null -w "%{http_code}")"
        rm -f "$f"
        if [ "$code" = "200" ]; then count=$((count + 1)); else say "   could not copy $path" Yellow >&2; fi
    done
    printf '%s' "$count"
}
# Every app gets a line saying what happened (the step printed only its heading when there was nothing to move,
# and a player thought he had deleted his RetroArch files: YouTube 11-24). An app installed by an earlier run (or
# updated by Game Vault itself) still gets the old app's files once, but only the ones it does not have.
move_over() {                        # move_over <key> <old prefix> <new prefix> <title> <settings dir> <settings file> <names...>
    local key="$1" oldp="$2" newp="$3" title="$4" sdir="$5" sfile="$6"; shift 6
    installed "$newp" || return 0    # not chosen in this setup
    if ! installed "$oldp"; then say " - $title: the original app is not on this console, nothing to move" DarkGray; return 0; fi
    local ofull="$P_FULL" ofam="$P_FAMILY"
    installed "$newp"   # (P_FULL, P_FAMILY and P_RELID back to the new app: start_app needs them)
    local tok c fresh=""
    if get_file "$P_FULL" '\LocalState' "gamevault-moved.txt" "$work/moved.tmp"; then
        # moved over before: only files the new app does not have yet are added (memory cards, states and cheats
        # made in the old app since then); nothing of the new app's is replaced (Discord 11-24)
        say " - $title: moved over before; adding anything new from the original app"
        c="$(copy_app_data "$ofull" "$ofam" "$P_FULL" "$P_FAMILY" "$@")"
        if [ "${c:-0}" != "0" ]; then say "   $c new files copied from the original app (your files in the new app were kept)" Green
        else say "   nothing new in the original app" DarkGray; fi
        return 0
    fi
    say " - $title"
    case " $FRESH " in *" $key "*) fresh=1 ;; esac
    if [ -z "$(items "$P_FULL" '\LocalState')" ]; then start_app; sleep 12; stop_app; sleep 2; fresh=1; fi
    if [ -n "$fresh" ]; then
        tok="$(token)"
        portal -X DELETE -H "X-CSRF-Token: $tok" "$B/api/filesystem/apps/file?knownfolderid=LocalAppData&packagefullname=$P_FULL&filename=$sfile&path=$(enc "$sdir")" -o /dev/null
    fi
    c="$(copy_app_data "$ofull" "$ofam" "$P_FULL" "$P_FAMILY" "$@")"
    if [ "${c:-0}" != "0" ]; then
        say "   $c files copied from the original app (it stays installed; you can remove it in Dev Home)" Green
        [ -z "$fresh" ] && say "   (your settings in the new app were kept; only files it did not have were added)" DarkGray
    else
        say "   the original app had nothing to copy (no saves, states, settings or BIOS files)" DarkGray
    fi
    date > "$work/gamevault-moved.txt"
    put_file "$P_FULL" '\LocalState' "$work/gamevault-moved.txt" "gamevault-moved.txt"
}
if [ -n "$series" ]; then
    head_ "3b. Moving over what the original apps had"
    move_over RetroArch "1e4cf179-f3c2-404f-b9f3-cb2070a5aad8" "GamerDad.RetroArchForGameVault" "RetroArch: settings, saves, states, BIOS files" '\LocalState' "retroarch.cfg" retroarch.cfg config saves states system playlists
    move_over XBSX2 "595c25f0-b370-4d7a-9b14-3027fbd69ecf" "GamerDad.XBSX2ForGameVault" "XBSX2: settings, BIOS files, memory cards, states, cheats" '\LocalState\inis' "PCSX2.ini" inis bios memcards sstates gamesettings inputprofiles cheats cheats_ws patches
fi
# every console: Dolphin for Game Vault takes the place of the original Dolphin (memory cards, Wii saves, states)
move_over Dolphin "3143e227-cbe5-41c4-aaa9-cf40132a1b22" "GamerDad.DolphinForGameVault" "Dolphin: settings, memory cards, Wii saves, states" '\LocalState\Config' "Dolphin.ini" Config GC Wii StateSaves GameSettings

head_ "4. BIOS files"
comp RetroArch; ra="";      installed "$C_PREFIX" && ra="$P_FULL"
comp XBSX2;     xbsx2="";   installed "$C_PREFIX" && xbsx2="$P_FULL"
flycast=""; installed "AF75D068-D5AC-3D3C-B52A-2791C2F3491A" && flycast="$P_FULL"
xemu="";    installed "GamerDad.Xemu" && xemu="$P_FULL"
vault="";   installed "GamerDad.GameVault_" && vault="$P_FULL"
sys='\LocalState\system'
STATUS=""                            # what Game Vault is told: "system=value" lines
set_status() { STATUS="$STATUS$1=$2
"; }
has_status() { printf '%s' "$STATUS" | grep -q "^$1="; }

if [ -z "$BiosFolder" ]; then
    say "Some systems need BIOS files that are copyrighted and must come from consoles you own: PlayStation 2,"
    say "Saturn and Sega CD. PlayStation and the original Xbox get free replacements (Xbox: offline play only;"
    say "your own Xbox boot ROM and BIOS add online play)."
    say "If you have such files, drag their folder or USB drive into this window (or type its name)."
    BiosFolder="$(ask "Folder or drive to search, or just Enter to skip: ")"
fi
# a folder dragged into Terminal arrives quoted, as file://..., or with \ before spaces; a drive's name alone
# (e.g. MYUSB) is looked up in /Volumes (Mac) or /run/media, /media, /mnt (Linux)
BiosFolder="$(resolve_bios_folder "$BiosFolder")"

# name on your drive (lower case) -> the system. Names are the ones the emulators look for.
bios_system() {
    case "$1" in
        scph1001.bin|scph5500.bin|scph5501.bin|scph5502.bin|scph7001.bin) echo ps1 ;;
        sega_101.bin|mpr-17933.bin|saturn_bios.bin) echo saturn ;;
        bios_cd_u.bin|bios_cd_e.bin|bios_cd_j.bin) echo segacd ;;
        32x_g_bios.bin|32x_m_bios.bin|32x_s_bios.bin) echo 32x ;;
        gba_bios.bin) echo gba ;; gbc_bios.bin) echo gbc ;; gb_bios.bin) echo gb ;; bios.gg) echo gamegear ;;
        bios7.bin|bios9.bin|firmware.bin) echo ds ;;
        5200.rom) echo atari5200 ;; "7800 bios (u).rom") echo atari7800 ;; lynxboot.img) echo lynx ;; syscard3.pce) echo pcenginecd ;;
        dc_boot.bin|dc_flash.bin) echo dreamcast ;;
    esac
}
found=0
if [ -n "$BiosFolder" ] && [ "$BiosFolder" != "none" ] && [ -d "$BiosFolder" ]; then
    say "   searching $BiosFolder"
    while IFS= read -r -d '' f; do
        base="$(basename "$f")"; low="$(lower "$base")"; size="$(sizeof "$f")"; ok=""; what=""
        system="$(bios_system "$low")"
        if [ -n "$system" ] && [ -n "$ra" ]; then
            what="$base  ->  RetroArch ($system)"
            dir="$sys"; [ "$system" = "dreamcast" ] && dir="$sys\\dc"
            put_file "$ra" "$dir" "$f" "$base" && ok=1
            if [ "$system" = "dreamcast" ] && [ -n "$flycast" ]; then put_file "$flycast" '\LocalState\data' "$f" "$base"; fi
            [ -n "$ok" ] && set_status "$system" yes
        elif [ "$size" = "4194304" ] && [ -n "$xbsx2" ] && printf '%s' "$low" | grep -qE 'scph|ps2' && printf '%s' "$low" | grep -qE '\.bin$'; then
            what="$base  ->  XBSX2 (PlayStation 2)"
            put_file "$xbsx2" '\LocalState\bios' "$f" "$base" && { ok=1; set_status ps2 yes; }
        elif [ "$size" = "512" ] && [ -n "$xemu" ] && [ "$(md5of "$f")" = "d49c52a4102f6df7bcf8d0617ac475ed" ]; then
            what="$base  ->  xemu (Xbox boot ROM)"
            put_file "$xemu" '\LocalState\xemu\xemu' "$f" "mcpx_1.0.bin" && { ok=1; set_status xboxmcpx yes; }
        elif { [ "$size" = "262144" ] || [ "$size" = "524288" ] || [ "$size" = "1048576" ]; } && [ -n "$xemu" ] &&
             printf '%s' "$low" | grep -qE '\.(bin|rom)$' &&
             { printf '%s' "$low" | grep -qE 'complex|cromwell|evox|xbox|4627|4034|4817|5101|5530|5713|5838|xecuter' ||
               lower "$(dirname "$f")" | grep -qE 'xbox|xemu'; } &&
             ! printf '%s' "$low" | grep -qE '^(scph|sega|mpr-|saturn|bios_cd|dc_)|spiritboot|oxos|bios_v0.|bios_1.6_v0.' && ! has_status xboxbios; then
            what="$base  ->  xemu (Xbox BIOS)"
            put_file "$xemu" '\LocalState\xemu\xemu' "$f" "bios.bin" && { ok=1; set_status xboxbios yes; }
        fi
        if [ -n "$what" ]; then found=$((found + 1)); if [ -n "$ok" ]; then say "   $what" Green; else say "   $what  FAILED" Red; fi; fi
    done < <(find "$BiosFolder" -type f -size -16777217c ! -name '._*' -print0 2>/dev/null)
    [ "$found" = 0 ] && say "   no BIOS files recognised there (they are found by the names the emulators expect)" Yellow
elif [ -n "$BiosFolder" ] && [ "$BiosFolder" != "none" ]; then
    say "   $BiosFolder does not exist; skipped" Yellow
fi

# PlayStation: the free OpenBIOS (PCSX-Redux project, MIT licence) unless a real BIOS was just installed.
if [ -n "$ra" ] && ! has_status ps1; then
    ob="$here/files/openbios.bin"; opt="$here/files/SwanStation.opt"
    if [ -f "$ob" ] && put_file "$ra" "$sys" "$ob" "openbios.bin" && put_file "$ra" '\LocalState\config\SwanStation' "$opt" "SwanStation.opt"; then
        say "   PlayStation: free OpenBIOS installed (no file of yours needed)" Green
        set_status ps1 openbios
    else say "   PlayStation: the free OpenBIOS could not be installed" Yellow; fi
fi
# ScummVM: the engine data files and themes the libretro ScummVM core needs (free, from libretro's own server).
# The marker file says which pack is installed, so it is uploaded once.
scumm_url="https://buildbot.libretro.com/assets/system/ScummVM.zip"
if [ -n "$ra" ] && ! get_file "$ra" "$sys\\scummvm" "gamevault-scummvm.txt" "$work/scummvm-mark.tmp"; then
    if zip="$(fetch "$scumm_url" "ScummVM.zip")"; then
        root="$(unpack "$zip")/scummvm"; ok=0; total=0
        while IFS= read -r -d '' f; do
            total=$((total + 1))
            rel="$(dirname "${f#"$root"}")"; [ "$rel" = "/" ] || [ "$rel" = "." ] && rel=""
            put_file "$ra" "$sys\\scummvm$(printf '%s' "$rel" | tr / '\\')" "$f" "$(basename "$f")" && ok=$((ok + 1))
        done < <(find "$root" -type f -print0)
        printf '%s' "$scumm_url" > "$work/gamevault-scummvm.txt"
        if [ "$ok" = "$total" ] && put_file "$ra" "$sys\\scummvm" "$work/gamevault-scummvm.txt" "gamevault-scummvm.txt"; then
            say "   ScummVM: engine data installed ($ok files)" Green
        else say "   ScummVM: only $ok of $total engine data files could be installed" Yellow; fi
    else say "   ScummVM: engine data could not be downloaded" Yellow; fi
fi
if [ -n "$xemu" ] && ! has_status xboxmcpx; then
    say "   Original Xbox: games play with the free BIOS that comes with xemu (offline only). For online play,"
    say "   put your own boot ROM and BIOS on the games USB drive; Game Vault picks them up by itself."
fi

# Tell Game Vault. Lines of system=value; a system that is not listed keeps what an earlier run said.
if [ -n "$vault" ]; then
    get_file "$vault" '\LocalState' "bios.txt" "$work/bios_old.txt" || : > "$work/bios_old.txt"
    { tr -d '\r' < "$work/bios_old.txt" | grep -E '^[a-z0-9]+=[a-z]+$'; printf '%s' "$STATUS"; } |
        awk -F= 'NF == 2 { v[$1] = $2 } END { for (k in v) print k "=" v[k] }' | sort > "$work/bios.txt"
    put_file "$vault" '\LocalState' "$work/bios.txt" "bios.txt" && say "   Game Vault told what is installed" DarkGray
fi

# ---------------------------------------------------------------------------------------------------
head_ "5. Controllers"
# XBSX2 (PlayStation 2) writes its first settings file with no buttons assigned: nothing on the controller does
# anything in a game. Its settings file gets the usual layout for two controllers here.
comp XBSX2
if ! installed "$C_PREFIX"; then say "   XBSX2 is not installed: nothing to do" DarkGray
else
    inis='\LocalState\inis'; ini="$work/PCSX2.ini"
    has_pad() { get_file "$P_FULL" "$inis" "PCSX2.ini" "$ini" && [ "$(js "$ini" hasPad1)" = "yes" ]; }
    if ! has_pad; then
        # XBSX2 writes its settings the first time it runs
        say "   starting XBSX2 for a moment so that it writes its settings"
        start_app
        for ((i = 0; i < 10; i++)); do
            sleep 3
            if has_pad; then sleep 2; has_pad; break; fi
        done
        stop_app; sleep 2
    fi
    if [ "$(js "$ini" hasPad1)" != "yes" ]; then
        say "   XBSX2's settings could not be read. Start XBSX2 once on the console, close it, and run this again." Yellow
    elif [ "$(js "$ini" padfix "$work/PCSX2.new.ini")" != "changed" ]; then
        say "   XBSX2 (PlayStation 2): buttons are set up already" DarkGray
    else
        stop_app; sleep 2              # a running XBSX2 would write its old settings back
        if put_file "$P_FULL" "$inis" "$work/PCSX2.new.ini" "PCSX2.ini"; then say "   XBSX2 (PlayStation 2): buttons set up for two controllers" Green
        else say "   XBSX2 (PlayStation 2): the settings could not be written" Yellow; fi
    fi
fi

# ---------------------------------------------------------------------------------------------------
# On a Series X|S, Game Vault and our builds read games from any USB drive as it is. Only an Xbox One (the
# original emulators) or the original Xenia Canary app need an NTFS drive with read access for apps, and a Mac
# cannot set that.
head_ "6. Games drives"
need_drives=""
if [ -z "$series" ]; then need_drives=1
elif ! installed "GamerDad.XeniaForGameVault" && installed "27d6ba69-e4f1-4b69-b391-8238bab5a431"; then need_drives=1; fi
if [ -z "$need_drives" ]; then
    say "   not needed: Game Vault and its emulators read games from any USB drive" DarkGray
else
    if [ "$(uname)" = "Darwin" ]; then host_os="A Mac"; else host_os="Linux"; fi
    say "   This console's emulators need an NTFS drive with read access for apps. $host_os cannot set that up:" Yellow
    say "   prepare the drive once on a Windows PC (see step 7)." Yellow
fi

# ---------------------------------------------------------------------------------------------------
head_ "7. What to do on the console"
say "a) Give the apps full memory. In Dev Home > Games and apps, for each of these: select it, View details,"
say "   and change App type from App to Game:"
for k in $KEYS; do comp "$k"; installed "$C_PREFIX" && say "      $C_TITLE" White; done
say "   (A new install starts as type App, which is too little memory for most of them. If it already says Game,"
say "   there is nothing to do: this setup turns on Dev Home's 'treat apps as games' setting for new installs.)"
if [ -n "$series" ]; then
    say "b) Put your games on any USB drive (FAT32, exFAT or NTFS) and plug it in. Game Vault makes a Game Vault"
    say "   folder on it for your saves and BIOS files; new BIOS files go in Game Vault/bios."
    if ! installed "GamerDad.XeniaForGameVault" && installed "27d6ba69-e4f1-4b69-b391-8238bab5a431"; then
        say "   With the original Xenia Canary app, Xbox 360 games need an NTFS drive prepared on a Windows PC; open"
        say "   it once from Dev Home and choose Create Profile. Xenia for Game Vault (this setup) needs neither."
    fi
else
    say "b) Games go on a USB drive formatted NTFS, with access for apps. On a Windows PC, with the drive as X: (the"
    say "   first command erases the drive):"
    say "      format X: /FS:NTFS /Q" White
    say "      icacls X:\\ /grant \"*S-1-15-2-1:(OI)(CI)F\"" White
fi
say ""
if [ -n "$FAILED" ]; then say "Finished, but these did not install: ${FAILED#, }. Run the setup again to retry." Yellow; exit 2; fi
say "Finished. Start Game Vault on the console and plug in your games." Green
