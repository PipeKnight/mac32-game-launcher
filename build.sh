#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd -P)"
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--smoke" ) ]]; then
    printf 'Usage: bash build.sh [--smoke]\n' >&2
    exit 2
fi

if [[ -n "${MAC32_PREVIEW35_APP:-}${MAC32_PREVIEW34_APP:-}" ]]; then
    printf 'Old helpers cannot retire tracked workers. Unset MAC32_PREVIEW35_APP and MAC32_PREVIEW34_APP.\n' >&2
    exit 2
fi

profile_source="${MAC32_COMPATIBILITY_SOURCE:-$project/../mac-game-compatibility}"
profile_revision="$(cat "$project/profiles-revision")"
if ! git -C "$profile_source" cat-file -e "$profile_revision^{commit}" 2>/dev/null; then
    printf 'Game profiles require mac-game-compatibility at revision %s.\n' "$profile_revision" >&2
    printf 'Fetch it in the sibling checkout or set MAC32_COMPATIBILITY_SOURCE to its path.\n' >&2
    exit 1
fi
scratch="$(mktemp -d "${TMPDIR:-/tmp}/mac32-game-launcher.XXXXXX")"
git -C "$profile_source" archive "$profile_revision" profiles tests/thread_lifetime_i386.c \
    tests/guest_thread_state_i386.c tests/pthread_attr_setstack_i386.c tests/css-shader-series tests/fran-runtime-series \
    tests/isaac-runtime-series \
    tests/source_entry_i386.c tests/css_server_i386.c tests/css_forward_i386.s tests/css_caption_i386.c \
    tools/build-source-entry.sh | tar -xf - -C "$scratch"
profiles=("$scratch/profiles/"*.swift)
grid_sites="$scratch/profiles/GridPatchSites"
grid_sites_object="$scratch/GridPatchSites.o"
swift_grid_sites=(-import-objc-header "$grid_sites.h" "$grid_sites_object")
printf 'Game profiles: %s\n' "$profile_revision"
xcrun clang -target arm64-apple-macos15.0 -O -c "$grid_sites.c" -o "$grid_sites_object"

if [[ "${1:-}" == "--smoke" ]]; then
    mkdir -p "$project/build"
    xcrun swiftc -swift-version 6 -target arm64-apple-macos15.0 -o "$project/build/smoke" \
        "$project/tests/Smoke.swift" "$project/launcher/GameProfile.swift" "$project/launcher/GameLaunch.swift" \
        "$project/launcher/RuntimePayload.swift" "$project/launcher/SteamLibrary.swift" \
        "${profiles[@]}" "${swift_grid_sites[@]}"
    exit 0
fi

runtime="$scratch/mac32"
dirt3="$scratch/dirt3"
upstream=dcfed5b9ad1ca1356bddd39ac6a26e564d536c28
dirt3_revision=232005311a2a649c0ed15803af487bce6b72316b
llvm_revision=6009708b4367171ccdbf4b5905cb6a803753fe18
if [[ -z "${MAC32_CIV4_RUNTIME:-}" || -z "${MAC32_CIV4_PYTHON_IMAGE:-}" ]]; then
    printf 'Set MAC32_CIV4_RUNTIME to the compatibility build’s Mac32.app and MAC32_CIV4_PYTHON_IMAGE to the Python.org 2.6.6 installer image.\n' >&2
    exit 2
fi

export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
export LLVM="$scratch/llvm-project"
export MACOSX_DEPLOYMENT_TARGET=15.0

/usr/bin/arch -x86_64 /usr/bin/true
sdk="$(xcrun --sdk macosx --show-sdk-path)"
jobs="$(sysctl -n hw.logicalcpu)"

git clone --depth 1 --branch v0.5.2 \
    https://github.com/PipeKnight/dirt3-apple-silicon-launcher.git "$dirt3"
git -C "$dirt3" cat-file -e "$dirt3_revision^{commit}"
git clone https://github.com/Shagulka/mac32.git "$runtime"
git -C "$runtime" checkout --detach "$upstream"

patches=(
    feral-entrypoint startup-memory display-and-dualsense steam-cloud
    modern-gamepads gpu-frame-time stadia-rumble language-preferences
)
for name in "${patches[@]}"; do
    git -C "$dirt3" show "$dirt3_revision:patches/mac32-$name.patch" | git -C "$runtime" apply -
done
while IFS= read -r patch; do
    git -C "$runtime" apply "$project/patches/$patch"
done < "$project/patches/series"
for patch in mac32-profile-display mac32-icu-callback-context mac32-partial-munmap \
    mac32-showdown-local-play mac32-saga-local-play mac32-feral-startup-apis mac32-hobbit-steam \
    mac32-grid-boxed-local mac32-batman3-steam mac32-kingdom-runtime mac32-caster-runtime \
    mac32-caster-coreaudio-startup mac32-amnesia-wide-string mac32-openal-source-queries \
    mac32-grid-boxed-startup-ui mac32-amnesia-local-steam mac32-grid-display-choice \
    mac32-process-symbol-lookup mac32-mooseman-backing-layer \
    mac32-windward-mono-sigusr1 mac32-windward-local-steam mac32-grid2-local-steam \
    mac32-dxhr-local-steam mac32-dxhr-local-quota; do
    git -C "$runtime" apply "$scratch/profiles/RuntimePatches/$patch.patch"
done
for patch in posix-named-semaphore carbon-window-property-size carbon-double-click-time \
    carbon-keyboard-layout carbon-flush-event-queue carbon-indexed-resource cf-notification-center \
    apple-event-handler-query apple-event-param-pointer; do
    git -C "$profile_source" show "$profile_revision:patches/mac32-$patch.patch" | git -C "$runtime" apply -
done
git -C "$runtime" apply "$scratch/profiles/RuntimePatches/mac32-carbon-close.patch"
while IFS= read -r patch; do
    git -C "$runtime" apply "$scratch/profiles/RuntimePatches/$patch"
done < "$scratch/profiles/RuntimePatches/virissimo-series"
git -C "$runtime" apply "$scratch/profiles/RuntimePatches/mac32-retire-common.patch"
for patch in jousting-mono-gc jousting-appkit-layer; do
    git -C "$profile_source" show "$profile_revision:patches/mac32-$patch.patch" | git -C "$runtime" apply -
done
while IFS= read -r patch; do
    git -C "$profile_source" show "$profile_revision:patches/$patch" | git -C "$runtime" apply -
done < "$scratch/tests/css-shader-series"
git -C "$profile_source" show "$profile_revision:patches/mac32-css-profile-lock.patch" | git -C "$runtime" apply -
git -C "$profile_source" show "$profile_revision:patches/mac32-showdown-objc.patch" | git -C "$runtime" apply -
git -C "$profile_source" show "$profile_revision:patches/mac32-showdown-retina.patch" | git -C "$runtime" apply -
git -C "$profile_source" show "$profile_revision:patches/mac32-showdown-user-folder.patch" | git -C "$runtime" apply -
cp "$grid_sites.c" "$grid_sites.h" "$runtime/patches/"

if [[ -n "${MAC32_LLVM_SOURCE:-}" ]]; then
    source="$(cd "$MAC32_LLVM_SOURCE" && pwd -P)"
    [[ -d "$source/libcxx/src" ]] || { printf 'LLVM checkout is missing libcxx/src.\n' >&2; exit 1; }
    ln -s "$source" "$LLVM"
else
    "$runtime/tools/get-llvm.sh"
fi
if [[ "$(git -C "$LLVM" rev-parse HEAD)" != "$llvm_revision" || -n "$(git -C "$LLVM" status --porcelain)" ]]; then
    printf 'Expected a clean LLVM 17.0.6 checkout at %s.\n' "$llvm_revision" >&2
    exit 1
fi

# Exercise the shared input bridge with a software controller outside the helpers.
/usr/bin/clang -arch x86_64 -isysroot "$sdk" -I"$runtime/src" "$project/tests/grid_xbox.m" \
    -framework AppKit -framework GameController -framework IOKit -o "$scratch/grid_xbox"
"$scratch/grid_xbox"

# Split before compiling so the default helper and guest libraries remain unchanged.
nested="$scratch/nested"
cp -R "$runtime" "$nested"
git -C "$nested" apply "$scratch/profiles/RuntimePatches/mac32-nested-cgl.patch"
git -C "$nested" apply "$scratch/profiles/RuntimePatches/mac32-frame-panel.patch"
for tree in "$runtime" "$nested"; do
    for series in fran-runtime-series isaac-runtime-series; do
        while IFS= read -r patch; do
            git -C "$profile_source" show "$profile_revision:patches/$patch" | git -C "$tree" apply --whitespace=error -
        done < "$scratch/tests/$series"
    done
    for patch in mac32-unity-fullscreen-action.patch mac32-caster-desktop.patch \
                 mac32-dirt3-fullscreen.patch mac32-dirt3-local-saves.patch; do
        git -C "$profile_source" show "$profile_revision:patches/$patch" |
            git -C "$tree" apply --whitespace=error -
    done
    make -C "$tree" -j"$jobs" CC="/usr/bin/clang -isysroot \"$sdk\"" mac32
    make -C "$tree" -j"$jobs" app
    "$tree/bin/mac32" selftest
done

lego_revision="$(cat "$scratch/profiles/Legosaga/loader-revision")"
lego_source="${MAC32_LEGO_SOURCE:-$scratch/lego-source}"
if [[ -z "${MAC32_LEGO_SOURCE:-}" ]]; then
    git init --quiet "$lego_source"
    git -C "$lego_source" fetch --quiet --depth 1 \
        https://github.com/Yash-Singh1/32-bit-ports.git "$lego_revision"
fi
if [[ "$(git -C "$lego_source" rev-parse --verify "$lego_revision^{commit}")" != "$lego_revision" ]]; then
    printf 'Expected 32-bit Ports at commit %s.\n' "$lego_revision" >&2
    exit 1
fi
lego_build="$scratch/lego-build"
mkdir "$lego_build"
git -C "$lego_source" archive "$lego_revision" native | tar -xf - -C "$lego_build"
git -C "$lego_build" apply "$scratch/profiles/RuntimePatches/32-bit-ports-original-marvel.patch"
make -C "$lego_build/native" -j"$jobs" build/game_loader
lego_loader="$lego_build/native/build/game_loader"
/usr/bin/lipo "$lego_loader" -verify_arch x86_64
codesign --verify --strict "$lego_loader"
printf '32-bit Ports loader: %s\n' "$lego_revision"

mkdir -p "$project/build"
output="$(mktemp -d "$project/build/launcher.XXXXXX")"
app="$output/Mac32 Game Launcher.app"
helper="$app/Contents/Helpers/Mac32.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/Helpers" "$resources" "$app/Contents/MacOS"
bash "$scratch/tools/build-source-entry.sh" "$scratch/tests" "$runtime/guest/libSystem.tbd" "$resources/Source/hl2_osx"
cp "$project/launcher/Info.plist" "$app/Contents/Info.plist"
cp "$lego_loader" "$app/Contents/Helpers/game_loader"
strip -S "$app/Contents/Helpers/game_loader"
codesign --force --sign - "$app/Contents/Helpers/game_loader"
xcrun clang -target x86_64-apple-macos15.0 -O -dynamiclib \
    "$scratch/profiles/Besiege/ProfilePaths.c" -o "$app/Contents/Helpers/BesiegeProfilePaths.dylib"
xcrun clang -target x86_64-apple-macos15.0 -O -dynamiclib \
    "$scratch/profiles/PixelHeroes/ProfilePaths.c" -o "$app/Contents/Helpers/PixelHeroesProfilePaths.dylib"
xcrun clang -target x86_64-apple-macos15.0 -O -dynamiclib -Wl,-undefined,dynamic_lookup \
    "$scratch/profiles/TitanSouls/ProfilePaths.c" -o "$app/Contents/Helpers/TitanSoulsProfilePaths.dylib"
xcrun clang -target x86_64-apple-macos15.0 -O -dynamiclib -Wl,-undefined,dynamic_lookup -framework OpenGL \
    "$scratch/profiles/ASAMU/ProfilePaths.c" "$scratch/profiles/ASAMU/SDLCompatibility.c" \
    -o "$app/Contents/Helpers/ASAMUCompatibility.dylib"
xcrun clang -target x86_64-apple-macos15.0 -O -dynamiclib \
    "$scratch/profiles/Pikuniku/LocalSave.c" -o "$app/Contents/Helpers/PikunikuLocalSave.dylib"
xcrun clang -target x86_64-apple-macos15.0 -O -dynamiclib \
    "$scratch/profiles/GreatPerhaps/MenuExit.c" -o "$app/Contents/Helpers/GreatPerhapsMenuExit.dylib"
xcrun clang -target x86_64-apple-macos15.0 -O -dynamiclib \
    "$scratch/profiles/Blasphemous/DLCPath.c" -o "$app/Contents/Helpers/BlasphemousDLCPath.dylib"
xcrun clang -target x86_64-apple-macos15.0 -O -fobjc-arc -dynamiclib -framework Foundation \
    "$scratch/profiles/Botanicula/ReplacementDirectory.m" -o "$app/Contents/Helpers/BotaniculaReplacementDirectory.dylib"
xcrun clang -target x86_64-apple-macos15.0 -O -dynamiclib \
    "$scratch/profiles/ChildrenOfMorta/LocalStorage.c" -o "$app/Contents/Helpers/ChildrenOfMortaLocalStorage.dylib"
for adapter in "$app/Contents/Helpers/"*.dylib; do
    install_name_tool -id "@rpath/${adapter##*/}" "$adapter"
    codesign --force --sign - "$adapter"
done
cp "$project/launcher/runtime.entitlements" "$resources/"
bash "$scratch/profiles/CivilizationIV/stage-runtime.sh" \
    "$MAC32_CIV4_RUNTIME" "$MAC32_CIV4_PYTHON_IMAGE" "$resources/CivilizationIV" \
    "$resources/runtime.entitlements" "$upstream" "$scratch"
cp -R "$scratch/profiles/ShadowrunReturns" "$resources/"
cp -R "$scratch/profiles/Legosaga" "$resources/"
cp -R "$scratch/profiles/HalfLife" "$resources/"
cp "$project/licenses/MacLauncher.txt" "$resources/LICENSE-MacLauncher.txt"
cp "$runtime/COPYING" "$runtime/NOTICE" "$runtime/third_party/LICENSE-Steamworks.NET.txt" "$resources/"
cp "$runtime/third_party/README.md" "$resources/mac32-third-party.md"
cp "$LLVM/LICENSE.TXT" "$resources/LICENSE-LLVM.txt"
xcrun swiftc -swift-version 6 -target arm64-apple-macos15.0 -O \
    -o "$app/Contents/MacOS/Mac32GameLauncher" "$project/launcher/"*.swift "${profiles[@]}" "${swift_grid_sites[@]}"

stage_helper() {
    local tree="$1" target="$2" manifest="$3" name library
    mkdir -p "$target/Contents/MacOS/guest"
    cp "$tree/Mac32.app/Contents/Info.plist" "$target/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c 'Delete :CFBundleDocumentTypes' "$target/Contents/Info.plist"
    cp "$tree/Mac32.app/Contents/MacOS/mac32" "$target/Contents/MacOS/"
    # Keep function names for stack traces, but omit the debug map's local build paths.
    strip -S "$target/Contents/MacOS/mac32"
    for name in libmac32rt libmac32cxx libmac32cxx2 libmac32ios; do
        library="$target/Contents/MacOS/guest/$name.dylib"
        cp "$tree/Mac32.app/Contents/MacOS/guest/$name.dylib" "$library"
        codesign --force --sign - "$library"
    done
    codesign --force --sign - --options runtime --entitlements "$resources/runtime.entitlements" "$target"
    codesign --verify --deep --strict "$target"
    /usr/bin/python3 - "$target" "$manifest" "$upstream" <<'PY'
import hashlib, json, pathlib, sys

root = pathlib.Path(sys.argv[1])
files = ["Contents/MacOS/mac32"] + [
    f"Contents/MacOS/guest/{name}.dylib"
    for name in ("libmac32rt", "libmac32cxx", "libmac32cxx2", "libmac32ios")
]
entries = []
for relative in files:
    data = (root / relative).read_bytes()
    entries.append({"relativePath": relative, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
manifest = pathlib.Path(sys.argv[2])
payload = {"schemaVersion": 1, "revision": sys.argv[3], "files": entries}
if root.parent.name == "Helpers":
    relative = "Source/hl2_osx"
    data = (manifest.parent / relative).read_bytes()
    payload["source"] = {"relativePath": relative, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
manifest.write_text(json.dumps(payload, indent=2) + "\n")
PY
}
stage_helper "$runtime" "$helper" "$resources/mac32-runtime.json"
stage_helper "$nested" "$resources/NestedCGL/Mac32.app" "$resources/NestedCGL/mac32-runtime.json"
# A stale external Civilization IV host can still be correctly signed. Exercise
# each staged helper, using the guest libraries that will ship with it.
check_workers() {
    bash "$scratch/profiles/RuntimePatches/test-retirement.sh" "$scratch/tests" \
        "$runtime/guest/libSystem.tbd" "$1/Contents/MacOS/mac32" "$2"
}
check_workers "$helper" common
check_workers "$resources/NestedCGL/Mac32.app" nested
check_workers "$resources/CivilizationIV/Mac32.app" civilization
codesign --force --sign - --options runtime "$app"
codesign --verify --deep --strict "$app"
bash "$scratch/profiles/RuntimePatches/test-virissimo.sh" "$runtime" "$helper/Contents/MacOS/mac32"
bash "$scratch/profiles/RuntimePatches/test-virissimo.sh" "$nested" "$resources/NestedCGL/Mac32.app/Contents/MacOS/mac32" nested
printf '\nApplication: %s\n' "$app"
