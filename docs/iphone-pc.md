# Liberty PC on iPhone

Requires iOS or iPadOS 17 or later. Open `LibertyPC.xcodeproj` in the prepared checkout. Select the **LibertyPC** scheme and your iPhone, then press **⌘R**. If you still see the old Mac build schemes, close and reopen the project.

Xcode handles compilation, automatic signing, installation and launch. Use an unlocked device with Developer Mode and allow about 18 GB free. The app contains a read-only copy of the local PC game data, so the first install transfers about 16 GB. Keep the USB cable connected until Xcode finishes. Game settings, logs and saves stay in Documents across app updates.

The project uses the same team-based bundle identifier as the command-line installer. Set LPM_BUNDLE_ID in tools/local.env before generating the project if you already use a custom identifier. Keep the identifier and signing team unchanged to retain the sandbox and iCloud container.

## First performance comparison

1. Start without mirroring. Select the largest resolution, Bicubic, 58% scene scale and a 60 FPS limit. Turn on the performance overlay if desired. The resolution menu follows the phone's native aspect, rounded down to even pixels.
2. Compare MetalFX Spatial and Temporal at the same scale in the same street. Check the radar, location text, distant fences and motion. The renderer can fall back to a simpler filter when MetalFX inputs are unavailable. For experimental frame generation, choose **Bicubic + 2× Frames** on a device that supports MetalFX frame interpolation. Start with the game limit at 30 and compare against plain Bicubic at the same scale and limit. MetalFX creates an intermediate scene from depth and camera motion. The presenter preserves changed HUD pixels. Moving objects and translucent edges can show artifacts. Camera cuts, missing depth or camera data, and long pauses restart interpolation. The game rate measures simulation frames. The `frames:` lines in the log count actual display callbacks, including intermediate frames.
3. Connect with Control Center → Screen Mirroring before pressing Play. Under Graphics → Display, **Auto** selects the TV resolution when it detects a receiver. **TV** forces the separate 16:9 settings and shorter queue. **Device** keeps rendering locally. The TV setting defaults to 1920×1080 and has its own saved resolution.
   When iOS supplies an external scene, the TV receives the Metal picture and the device keeps the controls. Look for “Playing on external display” on the device and “external Metal output” in log.txt. A receiver that only mirrors continues to show the device screen. Connecting or disconnecting during gameplay moves the picture, preserving its aspect until the next launch. AirPlay and the receiver can still add latency.
4. For diagnosis, choose Detailed in Performance log. The app writes two-second frame timing, render thread and GPU reports to `log.txt` under its Files folder, with available memory and presentation statistics. Copy the log before relaunching. Basic has less overhead.

## PC saves

The port's existing iCloud sync compares save files at launch and uploads during play when the container is available. Its conflict history is independent of Files backups.

**PC save backups** adds one optional Files folder. Select a folder on a NAS, Nextcloud or iCloud Drive. The app checks for changes every 20 seconds during gameplay and requests another check on backgrounding. Use **Back up now** to verify a copy before quitting. Each ZIP contains the active PC profile's save slots and control map when present. The app verifies the provider's local copy. Remote upload completion depends on the provider.

The rotation keeps the latest 20 verified snapshots per folder recorded by this install. It leaves earlier untracked archives, manually changed archives and unrelated files alone. If bookmark creation fails, the selected folder remains available for this session. Reconnect it after restarting. Disconnecting keeps the archives.

To recover a slot, close the game, keep a separate copy of the current saves and unzip a snapshot in Files. Restore only the desired SGTA4 files to the PC profile under the app's Files folder at `gtaiv/drive_c/Documents and Settings/Player/Local Settings/Application Data/Rockstar Games/GTA IV/savegames/user_ee000000deadc0de`. Keep iCloud sync off during recovery until you confirm the local copy loads and save it again in-game.

## Source checkout

The prepared project needs no Terminal commands for Build or Run. The native target compiles the game sources and embeds the runtime libraries from `out/apple` plus local resources from `out/iphone`. Keep those folders and `generated` when cleaning the build. Use Xcode’s Clean Build Folder for normal rebuilds.

After preparing the local PC installation, or after changing x86recomp, run `tools/iphone-build.sh` once to refresh the dependencies and regenerate the project. It requires the pinned runtime, local PC translation from `tools/lift.sh`, XcodeGen, an `out/venv` with Pillow, and `GTAIV_GAME_DIR` and `LPM_TEAM` in `tools/local.env`. The generated project, Steam data, translated code and signing settings stay outside version control.
