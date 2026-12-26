# Installing by Hand and Building the Emulators

Most people never need this page: the [install guide](https://gamevault.fyi/guide/) and the setup do everything for you.
This page is for installing without the setup, and for building our versions of the emulators.

## Install by Hand

You need the Xbox in **Developer Mode** with the **Device Portal** turned on. The [install guide](https://gamevault.fyi/guide/) shows both.

1. Download the Game Vault package (`GameVault_..._x64.appx`) from the
   [latest release](https://github.com/skitzellez/xbox-game-vault/releases/latest), and the
   [Microsoft Visual C++ runtime](https://github.com/skitzellez/xbox-game-vault/releases/download/runtime-vclibs/Microsoft.VCLibs.x64.14.00.appx).
2. Open the Device Portal in a browser: `https://<the console's address>:11443`. Your browser warns that the connection is not private.
   It is your own Xbox, so choose **Advanced** and continue.
3. Under **My games & apps**, press **Add**, choose the Game Vault package, then **Next**. Add the runtime as its dependency and press **Start**.
4. Install each emulator you want the same way. Every system's page on [gamevault.fyi](https://gamevault.fyi/#systems) has a **Downloads**
   box with the right file.
5. In Dev Home, highlight each app and press **Menu > View details**. **App type** should say **Game**. As an App it gets too little memory.
6. Make sure a profile is signed in on the console. Without one, apps refuse to start.
7. Open each emulator once from Dev Home, so Game Vault can see it. Then start Game Vault and plug in your USB drive.

## The USB Drive

FAT32, exFAT and NTFS all work as they are. Wii U games are the exception: they need an **NTFS** drive that apps may read. With the drive in
a Windows PC, the setup does this for you without erasing anything.

## Things we learned about UWP on the Xbox that may save you time

- `VirtualAlloc` will not give executable memory; `VirtualAllocFromApp` + `VirtualProtectFromApp` will (with
  the `codeGeneration` capability). A JIT can run.
- No Win32 windows (`RegisterClassExW` / `CreateWindowExW` fail). Everything goes through a CoreWindow.
- A MinGW-built exe runs in the AppContainer after `editbin /APPCONTAINER`.
- Plain `fopen` cannot read a FAT32 USB stick; the `*FromApp` file functions can. Emulator cores that use
  `fopen` need the stick to be NTFS with full control granted to ALL APPLICATION PACKAGES.
- `GetLogicalDrives` is safe on the UI thread; probing drive roots there can hang for good.
- App type "App" gets very little memory (about 145 MB for xemu, 1 GB for the launcher); "Game" gets several GB.
- OpenGL works through Mesa on D3D12 (use the 26.2.2 UWP build; `dxil.dll` must be in the package).
- SDL: set `SDL_HINT_JOYSTICK_WGI=1` or no controller appears. `patches/sdl3-uwp.patch` holds our fixes on
  top of XboxEmulationHub/SDL3-uwp `uwp-3.4.16` (OpenGL and library loading for Windows Store builds, launch
  links, 4K detection on Series X: an HRESULT was tested as a BOOL). SDL does not accept AI-written
  contributions, so the patch stays here and is not offered upstream.
- The Device Portal REST API can install, start, stop, screenshot and fetch files and crash dumps.

## Building the Emulators

Game Vault itself is closed source, so its code is not here. The emulators are open source, and each one's complete source is in its own
repository. The [Game Vault family](../README.md#-the-game-vault-family) lists them all.

- **xemu:** build the `uwp` branch of [xemu-uwp](https://github.com/skitzellez/xemu-uwp) as its
  [README-UWP.md](https://github.com/skitzellez/xemu-uwp/blob/uwp/README-UWP.md) describes, then run `XemuUWP/package.sh <version>` from here. The
  scripts expect MSYS2 in `C:\msys64` and the folder holding `XemuUWP` and `xemu-src` in `GAMEVAULT_ROOT`.
- **RetroArch and XBSX2:** the `gamevault` branch of [RetroArch-GameVault](https://github.com/skitzellez/RetroArch-GameVault) and
  [XBSX2-GameVault](https://github.com/skitzellez/XBSX2-GameVault), with `build_gv.bat`.
- **Everything else:** see the README in each repository.

You need Windows 11, Visual Studio 2022 Build Tools with the UWP workload, and Windows SDK 10.0.26100.

## Licence

**Game Vault: Copyright (c) 2026 Skitzelles. All rights reserved.** It is free to use and closed source. [LICENSE](../LICENSE) has the terms and
lists the parts of this repository that keep another licence. Each emulator keeps its own licence.
