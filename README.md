# Mac32 Game Launcher

A native Apple silicon launcher for selected Intel Mac games. It runs original installations through mac32 for i386, Rosetta for x86-64, or a native engine where one is supported. Steam editions use the installed Steam client where required.

## Play

1. Install the original Mac game. For a Steam edition, keep Steam open and signed in.
2. Open **Mac32 Game Launcher**. Click **Choose Game…**, drop the game's `.app` from Finder, or select a Mac bundle in **Installed Steam Games…**. The Steam picker reads the default library and additional libraries Steam lists in `libraryfolders.vdf`.
3. The launcher identifies the Mac edition and loads its launch profile. Review any optional settings and click **Play**. Keep the original installation layout, including adjacent game data.

**Supported Games…** lists the Mac editions available in your build. Use **Request Another Game…** from that list for a missing title. An unsupported build is shown in red, with **Create GitHub Issue…** to start a draft with the detected bundle ID, version, architecture and executable hash when available. The launcher doesn’t include your local path or send the report for you.

## Supported Games

These 36 Mac editions are listed in the launcher catalog through [Preview 23](https://github.com/PipeKnight/mac32-game-launcher/tree/c7b99b7ccba36e469e45d2ed7f8a2e49d491d930). They were tested on Apple M4 with macOS 15.7.7. Steam numbers are **App ID / build ID**. Each status describes the checkpoints and any known limits of the tested route.

| Game | Status |
| --- | --- |
| A Story About My Uncle<br>Steam `278360` / `1822049` · Mac `1.1` | Rosetta. **Continue** restored the opening checkpoint in a fresh process. Launcher **Play** and normal exit verified. |
| Amnesia: A Machine for Pigs<br>Steam `239200` / `1648011` · Mac `1.0.3` | **Play** opened the profile selector. Played **Waking the Doll’s House**, reloaded its autosave and quit normally. |
| Amnesia: The Dark Descent<br>Steam `57300` / `12590639` · Mac `1.3.1` | Played the Rainy Hall in a window, reloaded its autosave and quit normally. Launcher **Play** verified. |
| Assassin’s Creed II<br>Steam `33230` / `1843459` · Mac `1.0.0 (25)` | **Play** uses the original Steam ownership check. Story Mode created and reloaded the **Desmond · Abstergo** save. Normal exit verified. |
| Baba Is You<br>Steam `736260` / `24529734` · Mac `1.0.0.0`, in-game `483` | Rosetta. **Continue Playing** restored Slot 1 after level `00`, including the reward and the path to `01`. Saves are local; Steam Cloud and achievements are unavailable. |
| Besiege<br>Steam `346010` / `25434581` · game `v1.91-25490` | Rosetta with Steam. Saved a machine in Ancient Grounds and loaded it in a fresh process. Launcher **Play** and normal exit verified. |
| Black Book<br>Steam `1138660` / `19471056` · Mac `1.0.212 (0)` | Rosetta with Steam. **Load Game** restored the **Road to the Crossroads** manual save. Both window modes and normal exit verified. |
| Blasphemous<br>Steam `774361` / `20206233` · Mac `4.0.67 - DLC3 (0)` | Rosetta with Steam. **Continue** restored Brotherhood of the Silent Sorrow from a `0.1%` slot. Both window modes and normal exit verified. |
| Borderlands: The Pre-Sequel<br>Steam `261640` / `9212029` · Mac `1.0.7 (133511)` | The signed launcher reached the title screen. A separate playtest used **Save and Quit** and restored Athena at the **Welcome to Helios** checkpoint. |
| Botanicula<br>Steam `207690` / `3893650` · Mac `1.2.0`, game data `1.2.1` | Rosetta. **Load** restored the opening branch from a manual slot. Both window modes verified. Saves are local; Steam achievements are unavailable. |
| Caster<br>Steam `29800` / `52238` · Mac `1.3.2` | Created and reloaded a local pilot and quit through the game menu. Launcher **Play** reached the title menu. |
| Chair Simulator<br>Steam `1610870` / `6683289` · Mac `1.0.2 (0)` | Rosetta. **Continue** restored Bingo Bob and his first chair after saving on quit. Both window modes and normal exit verified. |
| Colin McRae Rally<br>Steam `287340` / `294142` · Unity `4.3.4f1` | Finished **Australia Stage 1** and restored the standings and `07:06.79` time in a fresh process. A repeat **Play** test with the original Mac installation is pending. |
| Counter-Strike 1.6<br>Steam `10` / `12934623` | Played an offline `de_dust2` round and restored player settings. Requires the separately installed arm64 engine. Steam matchmaking is unverified. |
| Counter-Strike: Condition Zero<br>Steam `80` / `12934630` | Original Mac engine. **Easy Missions (Continue)** restored the campaign profile and Dust. Launcher **Play** and normal exit verified. |
| DiRT 3 Complete Edition<br>Steam `321040` / `3617310` · Mac `1.0.3 (92701.18470.3)` | **Play** with Steam reached Aspen — Lakeside. Created and reloaded a separate in-game profile and quit normally. The Low preset with **Distant Vehicles = Medium** was checked in-game. |
| DiRT Showdown<br>Steam `201700` / `766171` · Mac `1.1.1` | Finished the Nevada prologue and restored **SPY+ Pro** from an isolated profile. Normal exit verified. **Audio is muted in the launcher profile.** |
| Finding Paradise<br>Steam `337340` / `5744676` · Mac `1.0` | Rosetta. Reloaded Watts’s parking-lot save. Launcher **Play** and normal exit verified; the legacy `GameOver.mid` effect is unavailable. |
| GRID (boxed DVD edition)<br>Mac `1.0 (32756)` · Feral version type `0` | Tested offline in a window with the original data image. Drove Okutama, restored **Player One** on restart and quit normally. |
| GRID (standalone, extracted data)<br>Mac `1.0 (32756)` | Finished **Okutama Sprint Circuit** and restored a `01:38.13` personal best. **Play** opens Feral’s original options window. |
| GRID 2<br>Steam `44350` / `386216` · Mac `1.0 (60249.16319)` | Finished an offline event. In Preview 15, fullscreen **Play** created and reloaded the isolated **PLAYER ONE** profile and quit normally. |
| Half-Life<br>Steam `70` / `15961492` | **Play** uses a separately installed arm64 engine with original Steam data. Started a new game and reloaded the **Anomalous Materials** quicksave. |
| Kingdom: Classic<br>Steam `368230` / `1062187` · Unity `5.3.4f1` | **Save + Quit** returned normally; a fresh process restored the queen and crest. Activate the game window if startup pauses. |
| LEGO Batman 3: Beyond Gotham<br>Steam `313690` / `18924960` · Mac `1.0.3 (86106.17767.3)` | Reloaded Slot 1 (`0.0%`) and moved in **Pursuers in the Sewers**. Windowed **Play** and **Quit to Finder** verified. |
| LEGO Marvel Super Heroes<br>Steam `249130` / `329428` · Mac `1.0.1` | Used the 32-bit Ports loader with the original Steam installation. Created and reloaded Slot 1 (`0.0%`); launcher **Play** and normal exit verified. |
| LEGO Star Wars: The Complete Saga<br>Steam `32440` / `1017673` · Mac `1.2.1 (124676.25672)` | The mac32 playtest completed **Negotiations** and restored **Game 1 (0.9%)**. Windowed **Play** verified in Preview 4. |
| LEGO The Hobbit<br>Steam `285160` / `475949` · Mac `1.0 (84019.17378)` | Played **Erebor!** and reloaded the initial Slot 1 (`0.0%`) with **Load Successful**. Windowed **Play** verified; in-chapter checkpoints were not tested. |
| Pikuniku<br>Steam `572890` / `3541072` · Mac `1.0.5` | Rosetta. **Continue** restored the opening cave and the **Wake up** prompt. Fullscreen **Play** and normal exit verified. |
| Pixel Heroes: Byte & Magic<br>Steam `338320` / `25388759` · Mac `2.015` | Rosetta with Steam. Created and restored the Pixton campaign save. Launcher **Play** and normal exit verified. |
| Sid Meier’s Civilization IV<br>Steam `34440` / `494450` · Mac `1.74` | Reopened the `4000 BC` autosave in a fresh process. Both window modes, digital menu audio and normal exit verified. |
| The Great Perhaps<br>Steam `1016930` / `4085964` · game `1.32.14` | Rosetta with OpenGL. **Continue** restored the Buzludzha checkpoint. The in-game **Exit** works in the tested profile. |
| The Mooseman<br>Steam `574310` / `7101059` · Mac `1.0` | **Continue** restored the opening checkpoint from the local save. Fullscreen **Play** and normal exit verified. |
| Thomas Was Alone<br>Steam `220780` / `309510` · Unity `4.3.1f1` | Finished the first portal, then **Resume** reopened level `0.2`. Fullscreen **Play** and normal exit verified in Preview 17. |
| Titan Souls<br>Steam `297130` / `587886` · Mac `1.0` | Rosetta. Created and reloaded Slot 1 in the opening area. Both window modes and normal exit verified. |
| To the Moon<br>Steam `206440` / `18106243` · Mac `1.0` | Rosetta. **File 1** restored Eva at the foot of the forest stairs. Launcher **Play** and normal exit verified for the main game. |
| Windward<br>Steam `326410` / `1897873` · Unity `4.7.0f1` | Tested single-player in the starting port. **Continue** restored the campaign; launcher **Play** and normal exit verified. |

### Recommended settings and logs

The mac32 profiles query the current display modes, including HiDPI modes.
DiRT 3 also offers widescreen render sizes that fit the desktop. On startup,
DiRT 3, GRID, GRID 2, Colin McRae Rally and Thomas Was Alone use the logical
desktop size for a fresh profile or a nearby available size if the saved
resolution is unavailable. Use the original graphics controls to change
resolution and aspect ratio. Borderlands keeps its original startup settings.


- **DiRT 3 Complete Edition:** **Skip startup videos** starts checked. The game defaults to fullscreen; **Run in a window** and **Enable Adaptive Triggers** are optional. **Apply recommended settings** uses a `1512 × 982` window, mostly Low detail, **Distant Vehicles = Medium** for cockpit steering-wheel animation, and MSAA off. It requires the tested desktop size and existing Feral preferences. The backup `dirt3-preferences.before.xml` is beside the session log; close the game before restoring it to `~/Library/Application Support/Feral Interactive/DiRT 3 Complete Edition/Preferences Data`.
- **GRID (extracted data):** the launcher turns off GRID’s legacy startup update check. If it changes an existing file, the original is backed up as `grid-preferences.before.xml` beside the session log. Use the original Feral options window for graphics settings. If the game window stays behind the launcher, activate GRID from the Dock.
- **GRID 2:** **Apply recommended settings** sets fullscreen `1512 × 982`, Low quality and 2× MSAA on the tested Retina desktop. It requires GRID 2 to have created its preferences. The launcher backs up `Preferences Data` as `grid2-preferences.before.xml` beside the session log. To undo the preset, close the game and restore that backup to `~/Library/Application Support/Feral Interactive/Grid 2/Preferences Data`.
- GRID 2’s separate Cloth and Water switch disables tessellation in an existing graphics XML without changing its resolution or AA. It backs up the XML as `hardware_settings_config.before.xml`; restore it to `HardwareSettings/hardware_settings_config.xml` inside the GRID 2 settings directory. Both switches start off. You can also set Cloth and Water to **Low** in-game.
- **Borderlands and the Unity games:** use the original graphics controls. The game card lists tested settings for each edition.

Use **Show Logs** in the launcher. Each session is under `~/Library/Logs/Mac32 Game Launcher/`, with a game-specific helper identity and a `session.log`.

**Check for Updates** uses your existing GitHub CLI sign-in to check the private repository for published stable versions. It can open the release page for a newer version.

## Build from source

Use Apple silicon, macOS 15 or newer, Rosetta and Xcode with the macOS 26.2 SDK. This repository contains the SwiftUI app, Steam library discovery, launch and save isolation code, logging and update checks. The private [mac-game-compatibility](https://github.com/PipeKnight/mac-game-compatibility) repository contains the game profiles, edition detection, per-game settings and runtime fixes, plus the test findings. The build requires a sibling checkout containing the commit in [`profiles-revision`](profiles-revision), or its path in `MAC32_COMPATIBILITY_SOURCE`. It compiles those profiles into the app. A built launcher uses them without the checkout or GitHub access.

From this repository:

```sh
bash build.sh
```

The script pins mac32, LLVM and the shared patches from DiRT 3 v0.5.2, then applies the compatibility runtime patches in `patches/series` and `RuntimePatches` from the pinned profiles. It builds the 32-bit Ports loader at the profile catalog's `Legosaga/loader-revision`, runs mac32's self-test, and verifies the signed local `.app` under `build/`. Set `MAC32_LLVM_SOURCE` to reuse a clean LLVM 17.0.6 checkout, or `MAC32_LEGO_SOURCE` to reuse a 32-bit Ports Git checkout that contains the pinned commit.

The full build also needs `MAC32_CIV4_RUNTIME` (the `Mac32.app` produced by [the compatibility runtime build](https://github.com/PipeKnight/mac-game-compatibility#build-the-runtime)) and `MAC32_CIV4_PYTHON_IMAGE` (the [Python.org 2.6.6 i386/PPC installer image](https://www.python.org/downloads/release/python-266/)). It checks the image digest and extracts the guest framework files without running the installer.

The mac32 runtime retains its upstream GPL-3.0-or-later license; its source, patch references and third-party notices are available from the pinned build inputs. No game or Steam binaries are bundled. Follow the [porting guide](https://github.com/PipeKnight/dirt3-apple-silicon-launcher/blob/main/PORTING-GUIDE.md) when validating another build.

The Intel helper allows dynamic loading of Valve's signed Steam client library from the user's installation. mac32 checks its Valve code-signing requirement before loading it. The native launcher keeps standard library validation.

### Smoke checks

After building, compile the smoke runner and pass any installed supported bundles to check the actual build fingerprints:

```sh
bash build.sh --smoke
build/smoke --steam-library
build/smoke "/absolute/path/to/Grid 2.app"
build/smoke --grid-editions "/Applications/GRID.app" "/Applications/GRID™ 2.app"
build/smoke --dirt3-settings "/absolute/path/to/DiRT 3 Complete Edition.app" "/absolute/path/to/Preferences Data"
```

The settings regression uses a temporary copy. With Steam running, `build/smoke --launch <game.app> <launcher.app> <logs-directory>` exercises the same signed helper and launch arguments as the GUI, with a fresh macOS helper identity; quit the game normally within two minutes.

`build/smoke --saga-startup <game.app> <launcher.app> <logs-directory> <new-profiles-directory>` checks the signed Saga launch and Steam startup with a disposable profile. It stops automatically after 20 seconds if the game is still running.
