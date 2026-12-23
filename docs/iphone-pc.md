# Liberty PC on iPhone

Requires iOS or iPadOS 17 or later. Open `LibertyPC.xcodeproj` in the prepared checkout. Select the **LibertyPC** scheme and your iPhone, then press **⌘R**. If you still see the old Mac build schemes, close and reopen the project.

Xcode handles compilation, automatic signing, installation and launch. Use an unlocked device with Developer Mode and allow about 18 GB free. The app contains a read-only copy of the local PC game data, so the first install transfers about 16 GB. Keep the USB cable connected until Xcode finishes. Game settings, logs and saves stay in Documents across app updates.

The project uses the same team-based bundle identifier as the command-line installer. Set LPM_BUNDLE_ID in tools/local.env before generating the project if you already use a custom identifier. Keep the identifier and signing team unchanged to retain the sandbox and iCloud container.

## Source checkout

The prepared project needs no Terminal commands for Build or Run. The native target compiles the game sources and embeds the runtime libraries from `out/apple` plus local resources from `out/iphone`. Keep those folders and `generated` when cleaning the build. Use Xcode’s Clean Build Folder for normal rebuilds.

After preparing the local PC installation, or after changing x86recomp, run `tools/iphone-build.sh` once to refresh the dependencies and regenerate the project. It requires the pinned runtime, local PC translation from `tools/lift.sh`, XcodeGen, an `out/venv` with Pillow, and `GTAIV_GAME_DIR` and `LPM_TEAM` in `tools/local.env`. The generated project, Steam data, translated code and signing settings stay outside version control.
