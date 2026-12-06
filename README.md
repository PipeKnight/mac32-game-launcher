# Mac32 Game Launcher

A native Apple silicon launcher for selected 32-bit Intel Mac games. It starts the original Mac installation in mac32 under Rosetta and uses the game's original Steam integration where applicable.

### Experimental Rosetta preparation: Shadowrun Returns

Select or drop an original i386 **Shadowrun Returns** app with Unity `4.2.2f1 (54f0fc09defb)`. Choose **Prepare Rosetta Copy…**, select the official Unity 4.2.2 disk image or its extracted `Unity.app` or `UnityPlayer.app`, and choose a destination folder. The launcher creates `Shadowrun-AppleSilicon.app` alongside your chosen files and can open it in Rosetta. It leaves the original game in place and refuses to replace an existing prepared copy. The community project reports local save/load; Steam Cloud and achievements are unavailable. This route remains experimental in our launcher.

The bundled preparation script adapts [Jakub Rolka’s MIT-licensed patch](https://github.com/Kub0wy/shadowrun-returns-apple-silicon/tree/2e99f2c483cef541dda9358b0421a99fa14a5a76); its license is shipped alongside the script. Supply the game and Unity files separately.

### Experimental Steam Saga launch

Select **LEGO Star Wars: The Complete Saga** Steam `1.2.1` (`124676.25672`) and click **Play**. Keep the original `LEGOStarWarsSagaData` beside the Steam app and Steam open for the publisher’s ownership check. The game reads the original installation in place. Its preferences and progress stay under `~/Library/Application Support/Mac32 Game Launcher/Profiles/32440`; saves do not sync through Steam Cloud. A fresh chapter completion and reload through this launcher are pending.

The **32-bit Ports compatibility copy** disclosure preserves the separate [bundled loader and packaging recipe](https://github.com/Yash-Singh1/32-bit-ports/tree/4c3a47defacdc466aa7128ba701f7ee2fbeff26e/native). **Prepare Copy…** in that section creates a signed copy and separate data in the chosen destination.

### Half-Life native staging

The bundled `Contents/Resources/HalfLife/prepare.py` adapts HLPatcher’s staging recipe. Supply the original Steam game folder, an unpacked arm64 Xash3D FWGS release, the installed output of HLPatcher’s `hlsdk-portable` Half-Life arm64 recipe, and an existing destination directory:

```sh
/usr/bin/python3 "/path/to/Mac32 Game Launcher.app/Contents/Resources/HalfLife/prepare.py" \
    "/path/to/Steam/steamapps/common/Half-Life" "/path/to/xash-release" \
    "/path/to/hlsdk-output" "/path/to/destination"
```

Run `./xash3d -game valve` from the generated `Half-Life Native` directory. The engine and Valve data come from the supplied inputs. The dedicated startup check passed; the client playtest remains open.

## Play

1. Install the original Mac game. For a Steam edition, keep Steam open and signed in.
2. Open **Mac32 Game Launcher**. Click **Choose Game…**, drop the game's `.app` from Finder, or select a Mac bundle in **Installed Steam Games…**. The Steam picker reads the default library and additional libraries Steam lists in `libraryfolders.vdf`.
3. The launcher identifies the Mac edition and loads its profile when available. Experimental profiles are marked on the game card. Review any optional settings and click **Play**. Keep the original installation layout, including adjacent game data.

**Supported Games…** lists the exact Mac editions and their playtest status. Use **Request Another Game…** from that list for a missing title. An unsupported build is shown in red, with **Create GitHub Issue…** to start a draft with the detected bundle ID, version, architecture and executable hash when available. The launcher doesn’t include your local path or send the report for you.

| Mac edition | Mac build | Playtest on Apple M4, macOS 15.7.7 |
| --- | --- | --- |
| DiRT 3 Complete Edition (Steam `321040`) | `1.0.3 (92701.18470.3)` | The original DiRT 3 launcher drove a Finland Time Trial and reloaded a Steam profile. This launcher has verified matching, runtime patch selection and settings on a copy. |
| DiRT Showdown (Steam `201700`) | `1.1.1`, Steam build `766171` | **Play** starts the installed game, loads an isolated profile, and supports normal quit. Audio playback is muted on this route. |
| GRID (extracted data, standalone) | `1.0 (32756)` | Finished **Okutama Sprint Circuit**, reloaded a `01:38.13` personal best and verified digital game audio. |
| GRID 2 (`44350`) | `1.0 (60249.16319)` | Finished an offline event, quit from the menu and reloaded the Steam profile. |
| Borderlands: The Pre-Sequel (`261640`) | `1.0.7 (133511)` | Played **Welcome to Helios**, used **Save and Quit**, and reloaded the mission checkpoint. |
| Colin McRae Rally (`287340`) | Unity `4.3.4f1` | Finished **Australia Stage 1** offline in a Ford Focus, 16th at `07:06.79`. After a normal quit, **Championship → Resume** restored the standings and time in a fresh process. |
| Sid Meier’s Civilization IV (Steam `34440`) | Mac `1.74`, Steam build `494450` | **Play** starts fullscreen at the current desktop resolution. The `4000 BC` save was restored in a fresh process; menu exit, digital audio and windowed mode were also verified. |

The launcher identifies the original GRID’s retail disk-image and extracted-data editions separately from Steam GRID 2, even when the `.app` has been renamed. The extracted-data build opens Feral’s original options window. The retail edition still needs a verified DVD or online activation path. GRID, GRID 2 and Colin currently retain executable fingerprint checks for their compatibility patches. Borderlands uses verified release metadata and checks that the original companion executable and Steam library both have i386 slices.

Offline smoke tests of the signed launch path reached GRID 2’s original intro and Borderlands’ title screen after the original **PLAY** button; their save results are from earlier compatibility playtests. Colin’s championship test used the launcher runtime and a disposable copy of the installation because the game saves inside its `.app`.

### Recommended settings and logs

The mac32 profiles query the current display modes, including HiDPI modes.
DiRT 3 also offers widescreen render sizes that fit the desktop. On startup,
DiRT 3, GRID, GRID 2, Colin McRae Rally and Thomas Was Alone use the logical
desktop size for a fresh profile or a nearby available size if the saved
resolution is unavailable. Use the original graphics controls to change
resolution and aspect ratio. Borderlands keeps its original startup settings.


- **DiRT 3 Complete Edition:** **Skip startup videos** starts checked. The game defaults to fullscreen; **Run in a window** and **Enable Adaptive Triggers** are optional. **Apply recommended settings** uses a `1512 × 982` window, mostly Low detail, **Distant Vehicles = Medium** for cockpit steering-wheel animation, and MSAA off. It requires the tested desktop size and existing Feral preferences. The backup `dirt3-preferences.before.xml` is beside the session log; close the game before restoring it to `~/Library/Application Support/Feral Interactive/DiRT 3 Complete Edition/Preferences Data`.
- **DiRT Showdown:** Select the original `.app` in its Steam installation and leave Steam running. The launcher uses a separate local save store at `~/Library/Application Support/Mac32 Game Launcher/Profiles/201700/Saves`. The game does not sync these saves to Steam Cloud. A `1024 × 768` window was used in the diagnostic Nevada race.
- **GRID (extracted data):** the launcher turns off GRID’s legacy startup update check. If it changes an existing file, the original is backed up as `grid-preferences.before.xml` beside the session log. Use the original Feral options window for graphics settings. If the game window stays behind the launcher, activate GRID from the Dock.
- **GRID 2:** **Apply recommended settings** sets fullscreen `1512 × 982`, Low quality and 2× MSAA on the tested Retina desktop. It requires GRID 2 to have created its preferences. The launcher backs up `Preferences Data` as `grid2-preferences.before.xml` beside the session log. To undo the preset, close the game and restore that backup to `~/Library/Application Support/Feral Interactive/Grid 2/Preferences Data`.
- GRID 2’s separate Cloth and Water switch disables tessellation in an existing graphics XML without changing its resolution or AA. It backs up the XML as `hardware_settings_config.before.xml`; restore it to `HardwareSettings/hardware_settings_config.xml` inside the GRID 2 settings directory. Both switches start off. You can also set Cloth and Water to **Low** in-game.
- **Borderlands and the Unity games:** use the original graphics controls. The game card lists tested settings for each edition.

Use **Show Logs** in the launcher. Each session is under `~/Library/Logs/Mac32 Game Launcher/`, with a game-specific helper identity and a `session.log`.

**Check for Updates** uses your existing GitHub CLI sign-in to check the private repository for published stable versions. The launcher can open a newer release’s page; it does not install updates automatically.

## Build from source

Use Apple silicon, macOS 15 or newer, Rosetta and Xcode with the macOS 26.2 SDK. The verified profile catalog is in the private [mac-game-compatibility](https://github.com/PipeKnight/mac-game-compatibility) repository. Keep a sibling checkout containing the commit in `profiles-revision`, or set `MAC32_COMPATIBILITY_SOURCE` to its path. The build reads only that commit’s `profiles/` sources; the installed app does not need the checkout or GitHub access.

From this repository:

```sh
bash build.sh
```

The script pins mac32, LLVM and the shared patches from DiRT 3 v0.5.2, then applies the compatibility runtime patches in `patches/series` and `RuntimePatches` from the pinned profiles. It builds the 32-bit Ports loader at the profile catalog's `Legosaga/loader-revision`, runs mac32's self-test, and verifies the signed local `.app` under `build/`. Set `MAC32_LLVM_SOURCE` to reuse a clean LLVM 17.0.6 checkout, or `MAC32_LEGO_SOURCE` to reuse a 32-bit Ports Git checkout that contains the pinned commit.

For Civilization IV, set `MAC32_CIV4_RUNTIME` to the `Mac32.app` produced by `mac-game-compatibility/build-runtime.sh` with `mac32-civ4-launcher-profile.patch`, and `MAC32_CIV4_PYTHON_IMAGE` to the [Python.org 2.6.6 i386/PPC installer image](https://www.python.org/downloads/release/python-266/). The build checks the image digest, extracts the required guest framework files without running the installer, and signs the separate game runtime.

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
