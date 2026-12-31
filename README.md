# Mac32 Game Launcher

A native Apple silicon launcher for legacy Mac games. It runs original 32-bit game code, supports selected replacement engines and offers display and save fixes for games that already run under Rosetta.

**[Download Preview 48 for Apple silicon](https://github.com/PipeKnight/mac32-game-launcher/releases/tag/v0.2.17)** · [DMG](https://github.com/PipeKnight/mac32-game-launcher/releases/download/v0.2.17/Mac32-Game-Launcher-Preview-48.dmg) · [ZIP](https://github.com/PipeKnight/mac32-game-launcher/releases/download/v0.2.17/Mac32-Game-Launcher-Preview-48.zip) · [SHA-256](https://github.com/PipeKnight/mac32-game-launcher/releases/download/v0.2.17/SHA256SUMS)

Requires macOS 15 or later and Rosetta. Open the DMG and drag the app to Applications, or extract the ZIP. Both contain the same ad-hoc signed, unnotarized app. Games are not included.

## Play

1. Install the original Mac game. For a Steam edition, keep Steam open and signed in.
2. Open **Mac32 Game Launcher**. Click **Choose Game…**, drop the game's `.app` from Finder, or select a Mac bundle in **Installed Steam Games…**. The Steam picker reads the default library and additional libraries Steam lists in `libraryfolders.vdf`.
3. The launcher identifies the Mac edition and loads its launch profile. Review any optional settings and click **Play**. Keep the original installation layout, including adjacent game data.

**Supported Games…** lists editions with a verified compatibility fix or a specific improvement over direct play. **Installed Steam Games…** is a separate inventory of local installations. Use **Request Another Game…** for a missing title. An unsupported build is shown in red, with **Create GitHub Issue…** to start a draft with the detected bundle ID, version, architecture and executable hash when available. The launcher doesn’t include your local path or send the report for you.

## Supported Games

Preview 48 (v0.2.17) lists **36 Mac editions** tested on Apple M4, macOS 15.7.7. Of these, 30 need compatibility fixes. The six marked **Optional** are listed for specific display or storage improvements even when the game runs directly. Steam numbers are **App ID / build ID**.

| Game | Status |
| --- | --- |
| A Story About My Uncle<br>Steam `278360` / `1822049` · Mac `1.1` | Fixes a startup crash and black screen. Checkpoints work. |
| Amnesia: A Machine for Pigs<br>Steam `239200` / `1648011` · Mac `1.0.3` | Autosave and resume work. Optional intro skip. |
| Amnesia: The Dark Descent<br>Steam `57300` / `12590639` · Mac `1.3.1` | Autosave and resume work. Optional intro skip. |
| Assassin’s Creed II<br>Steam `33230` / `1843459` · Mac `1.0.0 (25)` | Launches with Steam; Story Mode saves and loads. |
| Besiege<br>Steam `346010` / `25434581` · `v1.91-25490` | Optional · Keeps machines and settings outside the game app. |
| Blasphemous<br>Steam `774361` / `20206233` · Mac `4.0.67 - DLC3 (0)` | Optional · Loads DLC without creating a folder inside the game app. |
| Borderlands: The Pre-Sequel<br>Steam `261640` / `9212029` · Mac `1.0.7 (133511)` | Launches; Save and Quit and Continue work. |
| Caster<br>Steam `29800` / `52238` · Mac `1.3.2` | Opens fullscreen or in a window. Restores the menu after interrupted startup. Pilot profiles save and load. |
| Children of Morta<br>Steam `330020` / `8334433` · Mac `1.0 (0)` | Optional · Applies the selected display mode without changing saved settings. |
| Colin McRae Rally<br>Steam `287340` / `294142` · Unity `4.3.4f1` | Saving and loading work; Play retest pending. |
| Counter-Strike 1.6<br>Steam `10` / `12934623` | Offline play with a separate native engine. |
| Counter-Strike: Condition Zero<br>Steam `80` / `12934630` | Launches; campaign progress saves and loads. |
| Counter-Strike: Source<br>Steam `240` / `27426680` | Offline only. Dust II restores map changes and saved controls. Joining a team resets position and ammunition. |
| Deus Ex: Human Revolution – Director’s Cut<br>Steam `238010` / `235963` · Mac `1.0 (1.0)` | Local saves and loading work. Colour restored after the intro on M4. |
| DiRT 3 Complete Edition<br>Steam `321040` / `3617310` · Mac `1.0.3 (92701.18470.3)` | Launches with Steam; supports a separate local profile. |
| DiRT Showdown<br>Steam `201700` / `766171` · Mac `1.1.1` | Faster rendering and an optional M4 Retina preset. Local profiles save and load. Audio is muted. |
| Fran Bow (Game Maker Legacy)<br>Steam `362680` / `11189293` · Mac `3.0.1` | The 32-bit version launches fullscreen or in a window. Continue restores local autosaves. |
| Genital Jousting<br>Steam `469820` / `4058690` · Unity `5.5.1f1` | Story Mode saves locally and Continue restores the scene. |
| GRID (boxed DVD edition)<br>Mac `1.0 (32756)` · Feral type `0` | Launches offline; profiles save and load. |
| GRID (standalone, extracted data)<br>Mac `1.0 (32756)` | Launches; race records save and load. |
| GRID 2<br>Steam `44350` / `386216` · Mac `1.0 (60249.16319)` | Opens fullscreen or in a window. Profiles save and load. |
| Half-Life<br>Steam `70` / `15961492` | Offline play and quicksaves with a separate native engine. |
| Kingdom: Classic<br>Steam `368230` / `1062187` · Unity `5.3.4f1` | Launches; saves on quit and resumes. |
| LEGO Batman 3: Beyond Gotham<br>Steam `313690` / `18924960` · Mac `1.0.3 (86106.17767.3)` | Windowed launch; saving and loading work. |
| LEGO Marvel Super Heroes<br>Steam `249130` / `329428` · Mac `1.0.1` | Launches; saving and loading work. |
| LEGO Star Wars: The Complete Saga<br>Steam `32440` / `1017673` · Mac `1.2.1 (124676.25672)` | Windowed launch; saving and loading work. |
| LEGO The Hobbit<br>Steam `285160` / `475949` · Mac `1.0 (84019.17378)` | Windowed launch; campaign slots save and load. |
| Pikuniku<br>Steam `572890` / `3541072` · Mac `1.0.5` | Optional · Keeps local checkpoints separate from Steam Cloud. |
| Pixel Heroes: Byte & Magic<br>Steam `338320` / `25388759` · Mac `2.015` | Optional · Reads game data without write access and saves campaigns separately. |
| Sid Meier’s Civilization IV<br>Steam `34440` / `494450` · Mac `1.74` | Launches; autosaves can be loaded. |
| The Binding of Isaac<br>Steam `113200` / `624794` · Mac `1.0.0.0` | Eternal Edition v1.666 launches fullscreen or in a window. Stats persist between launches. |
| The Great Perhaps<br>Steam `1016930` / `4085964` · `1.32.14` | Restores missing menu controls and fixes quitting. |
| The Mooseman<br>Steam `574310` / `7101059` · Mac `1.0` | The graphics dialog follows **Run in a window**. Saves and loads progress locally. |
| Thomas Was Alone<br>Steam `220780` / `309510` · Unity `4.3.1f1` | Opens fullscreen or in an 800 × 400 window. Saves and resumes level progress. |
| Titan Souls<br>Steam `297130` / `587886` · Mac `1.0` | Optional · Fixes the fullscreen offset without changing desktop resolution. |
| Windward<br>Steam `326410` / `1897873` · Unity `4.7.0f1` | Opens in the selected display mode. Solo campaigns save and load. |

**Counter-Strike: Source:** Start Steam and select the game under **Installed Steam Games…** or choose `cstrike/gameinfo.txt`. Use **Create Server** for a local game. Online servers are disabled. The launcher includes a small replacement entry point that loads the installed Mac libraries and shaders. No separate Half-Life 2 installation is needed.

**Fran Bow:** In **Installed Steam Games…**, choose `Fran Bow GameMaker/FranBow.app` for **Game Maker Legacy**. The other `FranBow.app` is the default Unity version and runs natively on Apple silicon. Legacy progress and preferences share a local `savedata.ini` under the launcher’s `Profiles/362680/Home`. When **Run in a window** changes an existing file, the launcher backs it up as `savedata.original.ini` beside the session log. Restoring that file also restores the older progress. Steam achievements are unverified.

**Half-Life and Counter-Strike 1.6:** Steam supplies the same 32-bit `hl_osx` for both. Use **Installed Steam Games…** to select the game. These offline profiles require a separate arm64 Xash3D engine and matching game libraries under `~/Library/Application Support/Mac32 Game Launcher/Compatibility/GoldSrc/70/` or `10/`, respectively. Those components are not included in the DMG or ZIP.

**The Binding of Isaac:** Choose `Steam 113200 · Isaac.app` under **Installed Steam Games…**. The launcher runs the bundled Flash player offline and keeps progress in `Profiles/113200/Home` under its Application Support folder. Fullscreen scales the 800 × 592 picture with black bars as needed. Check **Run in a window** to keep the original size. The launcher stops if the player’s settings path exceeds 255 bytes to avoid a possible crash.

**Thomas Was Alone:** If the game opens behind the launcher with a black window, click the game window to continue. Use the arrow keys to highlight **Exit**, then press Space.

### Recommended settings and logs

The mac32 profiles query the current display modes, including HiDPI modes.
DiRT 3 also offers widescreen render sizes that fit the desktop. On startup,
DiRT 3, GRID, GRID 2, Colin McRae Rally and Thomas Was Alone use the logical
desktop size for a fresh profile or a nearby available size if the saved
resolution is unavailable. Use the original graphics controls to change
resolution and aspect ratio. Borderlands keeps its original startup settings.

- **Both Amnesia games:** **Skip startup videos** goes straight to Profiles, bypassing the welcome and brightness screens. Adjust gamma in Options. With the box unchecked in **A Machine for Pigs**, wait for the brightness screen before pressing Return on first launch. Rapid presses during the intro caused a crash in one test.
- **Counter-Strike: Condition Zero:** Preview 47 fixes a startup error on the second **Play**. Keep your existing launcher profile. It contains your local campaign and settings.
- **Deus Ex: Human Revolution – Director’s Cut:** **Show frame rate** displays FPS and frame time in a small panel at the top left. It averages the last second of OpenGL presents. The launcher disables Feral’s built-in counter in the isolated profile, including when you upgrade. **Optimize nested OpenGL locks (experimental)** and **Cache shared fragment shader constants (experimental)** can improve frame rates in the opening office on M4. The second option lets the game skip repeated shader updates. You can try either option or both. Both start unchecked. If you see rendering issues or freezes, clear the options and launch the game again. Do this before reverting to an older launcher, too: the cache setting stays in the local profile until the next launch. Saves are local to the launcher profile. The launcher disables postprocessing and antialiasing and restores colour after the opening movie on M4.
- **DiRT 3 Complete Edition:** **Skip startup videos** starts checked. The game defaults to fullscreen; **Run in a window** and **Enable Adaptive Triggers** are optional. The bottom of the fullscreen window stays visible on Mac displays with a camera notch.
  - Leave **Use separate local saves (no Steam Cloud)** unchecked to keep using your existing Steam profile. Check it to start a separate profile with its own progress and settings. Steam must still be running. The launcher keeps these saves in `~/Library/Application Support/Mac32 Game Launcher/Profiles/321040/Saves`. Clear the checkbox to switch back. Progress stays in each profile.
  - On a `1512 × 982` desktop, **Apply recommended settings** requests that resolution with mostly Low detail, **Distant Vehicles = Medium** for cockpit steering-wheel animation, and MSAA off. It applies to the selected profile. If preferences already exist and change, the launcher saves `dirt3-preferences.before.xml` beside the session log. Quit the game before restoring that file as `Library/Application Support/Feral Interactive/DiRT 3 Complete Edition/Preferences Data` under your home folder or, for separate saves, under `~/Library/Application Support/Mac32 Game Launcher/Profiles/321040/Home`.
- **DiRT Showdown:** **Apply recommended settings** starts unchecked. It is available on Apple M4 with a `1512 × 982` desktop at 120 Hz. Check it for `3024 × 1964` fullscreen with Ultra Low detail. This turns off shadows, particles, spectators and ground cover, and reduces detail on trees and objects. Windowed mode uses `1024 × 768` and keeps those effects. Both modes turn off MSAA. If startup stalls on a black screen, quit and relaunch. Three of 55 fullscreen tests stalled; each reached the race on retry.
  - Preview 42 fixes a problem where the game offered to create a new profile even though a local save existed. On the title screen press Return and select your existing profile under **Load Profile**. The launcher leaves Steam Cloud saves untouched.
  - Clearing the checkbox stops applying the preset. The game retains its last settings. To restore earlier settings, quit the game, choose **Show Logs** and find `showdown-display.before.xml` in the session that changed them. Copy that backup to `~/Library/Application Support/Mac32 Game Launcher/Profiles/201700/Home/Library/Application Support/com.vpltd.Dirt/GameDocuments/My Games/DiRT Showdown/hardwaresettings/` as `hardware_settings_config.xml`. A fresh profile has no previous file to back up. Saves stay in the local launcher profile, separate from Steam Cloud.
- **GRID (extracted data):** the launcher turns off GRID’s legacy startup update check. If it changes an existing file, the original is backed up as `grid-preferences.before.xml` beside the session log. Use the original Feral options window for graphics settings. If the game window stays behind the launcher, activate GRID from the Dock.
- **GRID 1.0 Xbox input (development build only):** connect one Xbox controller in macOS, bring GRID to the front and press A. The game uses its Xbox 360 layout. If input is missing, check **Show Logs** for the two lines starting with `GRID gamepad:` and share just those lines with your controller model, connection type and macOS version. Menu input was tested with a software controller. Physical Xbox One S and Series controllers still need verification.
- **GRID 2:** **Apply recommended settings** sets fullscreen `1512 × 982`, Low quality and 2× MSAA on the tested Retina desktop. It requires GRID 2 to have created its preferences. The launcher backs up `Preferences Data` as `grid2-preferences.before.xml` beside the session log. To undo the preset, close the game and restore that backup to `~/Library/Application Support/Feral Interactive/Grid 2/Preferences Data`.
- GRID 2’s separate Cloth and Water switch disables tessellation in an existing graphics XML without changing its resolution or AA. It backs up the XML as `hardware_settings_config.before.xml`; restore it to `HardwareSettings/hardware_settings_config.xml` inside the GRID 2 settings directory. Both switches start off. You can also set Cloth and Water to **Low** in-game.
- **Genital Jousting:** use Left and Right to navigate, then hold Down to select. **Run in a window** applies to the isolated local options. Story Mode was tested with the keyboard. Online multiplayer and controllers remain unverified.
- **Pikuniku:** starting with Preview 48, **Run in a window** requests 1280 × 720 to leave room for the title bar on a 1512 × 982 desktop. Clear the checkbox to return to fullscreen. Both modes use the same local checkpoints.
- **Pixel Heroes: Byte & Magic (Preview 49 development build only):** check **Run in a window** to keep the title screen windowed after the splash screen. A new local profile starts at 980 × 740 in windowed mode. Existing profiles keep their saved window size. Clear the checkbox to play fullscreen. Both modes use the same local campaigns. In-game Exit still needs verification in both modes.
- **Borderlands and the other Unity games:** use the original graphics controls. The game card lists tested settings for each edition.

After Play, **Session Report…** shows the edition, launcher and OS versions, runtime, selected options and exit result. Copy these details into a bug report. **Show Logs** opens the local logs under `~/Library/Logs/Mac32 Game Launcher/`. The raw `session.log` can include personal information and is excluded from the report.

**Check for Updates** uses your existing GitHub CLI sign-in to check for published stable versions. It can open the release page for a newer version.

## Build from source

Use Apple silicon, macOS 15 or newer, Rosetta and Xcode with the macOS 26.2 SDK. This repository contains the SwiftUI app, Steam library discovery, launch and save isolation code, logging and update checks. The private [mac-game-compatibility](https://github.com/PipeKnight/mac-game-compatibility) repository contains the game profiles, edition detection, per-game settings and runtime fixes, plus the test findings. The build requires a sibling checkout containing the commit in [`profiles-revision`](profiles-revision), or its path in `MAC32_COMPATIBILITY_SOURCE`. It compiles those profiles into the app. A built launcher uses them without the checkout or GitHub access.

From this repository:

```sh
bash build.sh
```

The script pins mac32, LLVM and the shared patches from DiRT 3 v0.5.2, then applies the compatibility runtime patches in `patches/series` and `RuntimePatches` from the pinned profiles. It builds the 32-bit Ports loader at the profile catalog's `Legosaga/loader-revision`, runs mac32's self-test, and verifies the signed local `.app` under `build/`. Set `MAC32_LLVM_SOURCE` to reuse a clean LLVM 17.0.6 checkout, or `MAC32_LEGO_SOURCE` to reuse a 32-bit Ports Git checkout that contains the pinned commit.

The full build also needs `MAC32_CIV4_RUNTIME` (the `Mac32.app` produced by [the compatibility runtime build](https://github.com/PipeKnight/mac-game-compatibility#build-the-runtime)) and `MAC32_CIV4_PYTHON_IMAGE` (the [Python.org 2.6.6 i386/PPC installer image](https://www.python.org/downloads/release/python-266/)). It checks the image digest and extracts the guest framework files without running the installer.

Rebuild the Civilization IV helper from the revision in `profiles-revision`. Leave `MAC32_PREVIEW35_APP` and `MAC32_PREVIEW34_APP` unset. Older helpers can run out of thread slots in games that track guest threads. The build starts and joins 512 workers with tracking off and on in each staged helper. It also checks that Civilization IV can reuse a caller-owned stack after the worker exits.

The build incorporates selected changes from [Jayson Virissimo’s mac32 fork](https://github.com/jaysonvirissimo/mac32/tree/391c7038eb7cbcbd244e085b9bc85d38065f2ac0) for Carbon windows and input, Objective-C, C++, CoreFoundation, OpenGL, audio, video, formatting, compression and semaphores. All three runtimes call simple host functions through a shorter dispatcher and handle common memory and pthread operations in 32-bit code. DXHR uses the separate `NestedCGL` helper when **Show frame rate** or **Optimize nested OpenGL locks** is checked. Only the latter enables the lock optimization. It adapts his nested OpenGL locking work to handle mixed CGL and AppKit calls. His [DXHR Mac Launcher](https://github.com/jaysonvirissimo/dxhr-mac-launcher) informed edition detection, the original Feral frame counter option, session reports and archive checks.

The signed helper runs 40 i386 tests during a normal build. They include direct calls, memory operations, thread identity, inline thread storage, key reuse, OpenGL colour masks, mixed OpenGL locks, OpenCL, local Apple Events, Carbon file operations, extended-precision numbers, locale data, font metrics and HID bindings. Set `MAC32_TEST_CARBON_UI=1` when building in a dedicated desktop session to run 24 more checks, including keyboard and mouse delivery, alert windows, cursor handoff and borderless fullscreen. These tests briefly bring their own windows to the foreground.

Run `bash tests/check-archive.sh "/path/to/Mac32 Game Launcher.app"` to check a local ZIP round trip, including the extracted app’s signature, runtime digests, notices and build paths.

The [Preview 48 runtime source archive](https://github.com/PipeKnight/mac32-game-launcher/releases/download/v0.2.17/Mac32-Preview-48-Runtime-Source.tar.gz) contains all three modified mac32 programs under GPL-3.0-or-later, with the patches already applied, the Source entry point, LLVM library sources, third-party notices and a standalone build script. Extract to a path without spaces and run `bash build.sh` in the extracted directory. Building these components does not require the private game profiles. No game or Steam binaries are bundled. Follow the [porting guide](https://github.com/PipeKnight/dirt3-apple-silicon-launcher/blob/main/PORTING-GUIDE.md) when validating another build.

The Intel helper allows dynamic loading of Valve's signed Steam client library from the user's installation. mac32 checks its Valve code-signing requirement before loading it. The native launcher keeps standard library validation.

### Smoke checks

After building, compile the smoke runner and pass any installed supported bundles to check the actual build fingerprints:

```sh
bash build.sh --smoke
build/smoke --supported-games README.md
build/smoke --steam-library
build/smoke "/absolute/path/to/Grid 2.app"
build/smoke --grid-editions "/Applications/GRID.app" "/Applications/GRID™ 2.app"
build/smoke --dirt3-settings "/absolute/path/to/DiRT 3 Complete Edition.app" "/absolute/path/to/Preferences Data"
```

The settings regression uses a temporary copy. With Steam running, `build/smoke --launch <game.app> <launcher.app> <logs-directory>` exercises the same signed helper and launch arguments as the GUI, with a fresh macOS helper identity; quit the game normally within two minutes.

`build/smoke --saga-startup <game.app> <launcher.app> <logs-directory> <new-profiles-directory>` checks the signed Saga launch and Steam startup with a disposable profile. It stops automatically after 20 seconds if the game is still running.
