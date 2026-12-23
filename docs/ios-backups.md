# PC save backups on iOS

The port's existing iCloud sync compares save files at launch and uploads during play when the container is available. Its conflict history is independent of Files backups.

**PC save backups** adds one optional Files folder. Select a folder on a NAS, Nextcloud or iCloud Drive. The app checks for changes every 20 seconds during gameplay and requests another check on backgrounding. Use **Back up now** to verify a copy before quitting. Each ZIP contains the active PC profile's save slots and control map when present. The app verifies the provider's local copy. Remote upload completion depends on the provider.

The rotation keeps the latest 20 verified snapshots per folder recorded by this install. It leaves earlier untracked archives, manually changed archives and unrelated files alone. If bookmark creation fails, the selected folder remains available for this session. Reconnect it after restarting. Disconnecting keeps the archives.

To recover a slot, close the game, keep a separate copy of the current saves and unzip a snapshot in Files. Restore only the desired SGTA4 files to the PC profile under the app's Files folder at `gtaiv/drive_c/Documents and Settings/Player/Local Settings/Application Data/Rockstar Games/GTA IV/savegames/user_ee000000deadc0de`. Keep iCloud sync off during recovery until you confirm the local copy loads and save it again in-game.
