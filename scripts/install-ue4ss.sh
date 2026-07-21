#!/bin/bash
# Installs UE4SS (the Palworld-specific Okaetsu/RE-UE4SS build) into the
# Windows server's Binaries/Win64 directory so Lua/DLL mods can load.
# Only relevant for RUN_MODE=windows - UE4SS has no native Linux support.
# shellcheck source=scripts/helper_functions.sh
source "/home/steam/server/helper_functions.sh"

WIN64_DIR="/palworld/Pal/Binaries/Win64"
UE4SS_URL="https://github.com/Okaetsu/RE-UE4SS/releases/download/experimental-palworld/UE4SS-Palworld.zip"

if ! isTrue "${ENABLE_UE4SS}"; then
    LogInfo "ENABLE_UE4SS is not true, skipping UE4SS installation"
    exit 0
fi

dirExists "${WIN64_DIR}" || exit 1

# dwmapi.dll is UE4SS's loader (DLL-hijacked via the DWM API). If it's
# already present we leave the install and the user's Mods/ folder alone -
# steamcmd validate does not touch files outside the depot manifest, so
# this only needs to happen once per volume.
if [ -f "${WIN64_DIR}/dwmapi.dll" ]; then
    LogInfo "UE4SS already installed, skipping"
    exit 0
fi

LogAction "Installing UE4SS"
tmp_zip="$(mktemp -u).zip"
if ! wget --progress=dot:giga "${UE4SS_URL}" -O "${tmp_zip}"; then
    LogError "Failed to download UE4SS from ${UE4SS_URL}"
    exit 1
fi

if ! unzip -q "${tmp_zip}" -d "${WIN64_DIR}"; then
    LogError "Failed to extract UE4SS into ${WIN64_DIR}"
    rm -f "${tmp_zip}"
    exit 1
fi
rm -f "${tmp_zip}"

# Configure UE4SS for a headless dedicated server: no GUI console, no
# graphics API that needs a display.
ue4ss_ini="${WIN64_DIR}/ue4ss/UE4SS-settings.ini"
if [ -f "${ue4ss_ini}" ]; then
    sed -i \
        -e 's/GuiConsoleEnabled *= *1/GuiConsoleEnabled = 0/' \
        -e 's/GuiConsoleVisible *= *1/GuiConsoleVisible = 0/' \
        -e 's/GraphicsAPI *= *opengl/GraphicsAPI = dx11/' \
        "${ue4ss_ini}"
fi

LogSuccess "UE4SS installed. Drop Lua mods into ${WIN64_DIR}/ue4ss/Mods and enable them in ${WIN64_DIR}/ue4ss/Mods/mods.txt"
