# Vendored: Nakama Godot client

* Source: https://github.com/heroiclabs/nakama-godot, commit `6dc7b3951d98cc3807cafb3f1dbc9b44d9b98d21` (master after release 3.4.0).
* License: Apache-2.0 (`LICENSE`, unchanged).
* Copied: `addons/com.heroiclabs.nakama/` without `Satori/`, `Satori.gd` (separate liveops SDK, not used) and `dotnet-utils/` (C#, not used). No file was modified.
* Checked on Godot 4.7.2 (Phase 5.6): all scripts load with no errors or warnings; device sign-in, RPC, session refresh and the server's version refusal work against the local stack.
* Used only through `src/online/` (`NakamaBackend`). Excluded from the dedicated-server export with the rest of `addons/**`.
* To update: replace the folder from a newer commit, repeat the check, update this file.
