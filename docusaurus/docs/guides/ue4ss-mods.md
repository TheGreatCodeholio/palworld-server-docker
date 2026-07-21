---
sidebar_position: 9
---

# UE4SS Mods (RUN_MODE=windows)

:::warning
UE4SS (Lua/DLL mod loading) only works on the **Windows** server binary — it
has no native Linux support. Setting `RUN_MODE=windows` switches the
container to download the Windows dedicated server via SteamCMD and run it
under [GE-Proton](https://github.com/GloriousEggroll/proton-ge-custom)
instead of the native `PalServer-Linux-Shipping` binary.

This is a heavier, less battle-tested path than the default native-Linux
server. Take a backup before switching an existing world over, and expect a
few minutes of extra startup time on first boot while Proton and UE4SS are
downloaded.
:::

## Requirements

- amd64 host. arm64 is not supported for `RUN_MODE=windows` — it would
  require an additional box64 emulation layer underneath Proton itself,
  which is not implemented here.

## Enabling it

```yaml
environment:
  RUN_MODE: windows
  ENABLE_UE4SS: true # default
```

On first boot the container will:

1. Download the Windows server build via SteamCMD (`+@sSteamCmdForcePlatformType windows`)
2. Download and configure UE4SS into `Pal/Binaries/Win64`
3. Launch `PalServer-Win64-Shipping-Cmd.exe` (or `PalServer-Win64-Test.exe` on
   pre-1.0 builds) via `proton run`

## Installing mods

Drop Lua/DLL mods into:

```text
./palworld/Pal/Binaries/Win64/ue4ss/Mods/
```

This is inside the same volume you already mount at `/palworld`, so no extra
volume mount is required. After adding a mod's folder there, enable it by
adding a line to `ue4ss/Mods/mods.txt` (which also lists UE4SS's own
built-in mods):

```text
YourModFolderName : 1
```

`.pak`-only mods go in `Pal/Content/Paks` as usual.

## Switching an existing world from native Linux to windows mode

Your world save (`Pal/Saved/SaveGames/...`) is compatible between the Linux
and Windows builds — only the server *binary* differs, not the save format.
To switch:

1. **Back up first.** Run `docker exec <container> backup` or copy your
   volume directory somewhere safe.
2. Set `RUN_MODE=windows` and recreate the container. It will download the
   Windows binary alongside your existing `Pal/` directory — your
   `Pal/Saved` data is untouched.
3. Your server settings live in a separate ini per platform
   (`Pal/Saved/Config/LinuxServer/PalWorldSettings.ini` vs
   `.../WindowsServer/PalWorldSettings.ini`). The container regenerates the
   Windows one from your environment variables on boot, same as it always
   has for Linux.
4. Palworld matches an existing world by `DedicatedServerName` in
   `GameUserSettings.ini` pointing at your save's folder name under
   `Pal/Saved/SaveGames/0/` — without it, it silently creates a new empty
   world instead of resuming yours. On first `RUN_MODE=windows` boot the
   container seeds `Config/WindowsServer/GameUserSettings.ini` from your
   existing `Config/LinuxServer` one so this keeps pointing at the right
   world automatically.

## Known limitations

- `TARGET_MANIFEST_ID` (pinning a specific game version) is not supported in
  windows mode — only the latest version can be installed.
- `USE_DEPOT_DOWNLOADER` is ignored in windows mode; SteamCMD is always used.
- `AUTO_UPDATE_ENABLED` (the scheduled update-with-warning cronjob) is not
  supported in windows mode, since its version-tracking is tied to the Linux
  depot ID. `UPDATE_ON_BOOT` (the default update-on-container-restart
  behavior) still works normally.
