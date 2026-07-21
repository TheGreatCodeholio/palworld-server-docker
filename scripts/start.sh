#!/bin/bash
# shellcheck source=scripts/helper_functions.sh
source "/home/steam/server/helper_functions.sh"

# shellcheck source=scripts/negative_delta_recovery.sh
source "/home/steam/server/negative_delta_recovery.sh"

if ! ValidateNegativeDeltaRecoverySetting; then
    LogError "PALWORLD_ALLOW_NEGATIVE_DELTA_TIME must be true or false."
    exit 1
fi

# Helper Functions for installation & updates
# shellcheck source=scripts/helper_install.sh
source "/home/steam/server/helper_install.sh"

dirExists "/palworld" || exit
isWritable "/palworld" || exit
isExecutable "/palworld" || exit

cd /palworld || exit

# Get the architecture using dpkg
architecture=$(dpkg --print-architecture)

IsInstalled
ServerInstalled=$?
if [ "$ServerInstalled" == 1 ]; then
    LogInfo "Server installation not detected."
    LogAction "Starting Installation"
    InstallServer
fi

# Always update on boot even if the server is installed, to prevent appmanifest issues
if [ "$ServerInstalled" == 0 ] && [ "${UPDATE_ON_BOOT,,}" == true ]; then
    rm /palworld/steamapps/appmanifest_2394010.acf
    InstallServer
fi

if [ "${RUN_MODE,,}" = "windows" ]; then
    WIN64_DIR="/palworld/Pal/Binaries/Win64"
    SERVER_EXE="${WIN64_DIR}/PalServer-Win64-Shipping-Cmd.exe"
    if [ ! -f "${SERVER_EXE}" ] && [ -f "${WIN64_DIR}/PalServer-Win64-Test.exe" ]; then
        SERVER_EXE="${WIN64_DIR}/PalServer-Win64-Test.exe"
    fi
    fileExists "${SERVER_EXE}" || exit 1
    isExecutable "${PROTON_DIR}/proton" || exit 1

    # Palworld picks up an existing world by its DedicatedServerName in
    # GameUserSettings.ini matching a folder under Pal/Saved/SaveGames/0 - if
    # WindowsServer's ini doesn't exist yet (first boot in this mode) it
    # generates a random new name and silently starts a brand new world,
    # orphaning any world migrated over from RUN_MODE=linux. Seed it from the
    # LinuxServer config, which already has the right DedicatedServerName, so
    # switching modes on an existing world resumes it instead.
    win_config_dir="/palworld/Pal/Saved/Config/WindowsServer"
    linux_config_ini="/palworld/Pal/Saved/Config/LinuxServer/GameUserSettings.ini"
    if [ ! -f "${win_config_dir}/GameUserSettings.ini" ] && [ -f "${linux_config_ini}" ]; then
        LogWarn "No WindowsServer GameUserSettings.ini yet - seeding it from LinuxServer's so DedicatedServerName keeps pointing at your existing world"
        mkdir -p "${win_config_dir}"
        cp "${linux_config_ini}" "${win_config_dir}/GameUserSettings.ini"
    fi

    /home/steam/server/install-ue4ss.sh || exit

    export SteamAppId=2394010
    if isTrue "${ENABLE_UE4SS}"; then
        # Wine's builtin dwmapi.dll stub otherwise wins over UE4SS's proxy
        # DLL of the same name, so UE4SS never actually loads. Confirmed by
        # a UE4SS maintainer and reproduced by multiple users:
        # https://github.com/UE4SS-RE/RE-UE4SS/issues/1189
        export WINEDLLOVERRIDES="dwmapi.dll=n,b"
    fi
    STARTCOMMAND=("${PROTON_DIR}/proton" "run" "${SERVER_EXE}")
else
    STARTCOMMAND=("./PalServer.sh")

    #Validate Installation
    if ! fileExists "${STARTCOMMAND[0]}"; then
        LogError "Server Not Installed Properly"
        exit 1
    fi

    # Check if the architecture is arm64
    if [ "$architecture" == "arm64" ]; then
        # create an arm64 version of ./PalServer.sh

        cp ./PalServer.sh ./PalServer-arm64.sh

        sed -i "s|\(\"\$UE_PROJECT_ROOT\/Pal\/Binaries\/Linux\/PalServer-Linux-Shipping\" Pal \"\$@\"\)|LD_LIBRARY_PATH=/home/steam/steamcmd/linux64:\$LD_LIBRARY_PATH /usr/local/bin/box64 \1|" ./PalServer-arm64.sh
        chmod +x ./PalServer-arm64.sh
        STARTCOMMAND=("./PalServer-arm64.sh")
    fi

    isReadable "${STARTCOMMAND[0]}" || exit
    if ! isExecutable "${STARTCOMMAND[0]}"; then
        LogWarn "Attempt to make \"${STARTCOMMAND[0]}\" executable"
        chmod +x "${STARTCOMMAND[0]}" || exit
        isExecutable "${STARTCOMMAND[0]}" || exit
    fi
fi

# Prepare Arguments
if [ -n "${PORT}" ]; then
    STARTCOMMAND+=("-port=${PORT}")
fi

if [ -n "${QUERY_PORT}" ]; then
    STARTCOMMAND+=("-queryport=${QUERY_PORT}")
fi

if [ "${COMMUNITY,,}" = true ]; then
    STARTCOMMAND+=("-publiclobby")
fi

if [ "${ENABLE_PERF_THREADING_ARGS,,}" = true ]; then
    STARTCOMMAND+=("-useperfthreads" "-NoAsyncLoadingThread" "-UseMultithreadForDS")
fi

if [ "${PALWORLD_ALLOW_NEGATIVE_DELTA_TIME,,}" = true ]; then
    STARTCOMMAND+=("-ini:Engine:[ConsoleVariables]:Pal.AllowNegativeDeltaTime=1")
fi

if [ -n "${WORKER_THREADS_SERVER}" ]; then
    STARTCOMMAND+=("-NumberOfWorkerThreadsServer=${WORKER_THREADS_SERVER}")
fi

# Backward compatibility (deprecated)
if [ "${MULTITHREADING,,}" = true ]; then
    LogWarn "MULTITHREADING is deprecated. Use ENABLE_PERF_THREADING_ARGS and WORKER_THREADS_SERVER instead."
    if [ "${ENABLE_PERF_THREADING_ARGS,,}" != true ]; then
        STARTCOMMAND+=("-useperfthreads" "-NoAsyncLoadingThread" "-UseMultithreadForDS")
    fi

    if [ -z "${WORKER_THREADS_SERVER}" ]; then
        STARTCOMMAND+=("-NumberOfWorkerThreadsServer=$(nproc --all)")
    fi
fi

if [ "${ENABLE_GAMEDATA_API,,}" = true ]; then
    STARTCOMMAND+=("-enable-gamedata-api")
fi

LogAction "Checking for available container updates"
container_version_check

if [ "${RUN_MODE,,}" = "windows" ]; then
    bootstrap_settings_file="/palworld/Pal/Saved/Config/WindowsServer/PalWorldSettings.ini"
else
    bootstrap_settings_file="/palworld/Pal/Saved/Config/LinuxServer/PalWorldSettings.ini"
fi

if [ "${DISABLE_GENERATE_SETTINGS,,}" = true ]; then
  LogAction "GENERATING CONFIG"
  LogWarn "Env vars will not be applied due to DISABLE_GENERATE_SETTINGS being set to TRUE!"

  # shellcheck disable=SC2143
  if [ ! "$(grep -s '[^[:space:]]' "$bootstrap_settings_file")" ]; then
      LogAction "GENERATING CONFIG"
      # Server will generate all ini files after first run.
      if [ "${RUN_MODE,,}" = "windows" ]; then
          timeout --preserve-status 15s "${STARTCOMMAND[@]}" 1> /dev/null
      elif [ "$architecture" == "arm64" ]; then
          timeout --preserve-status 15s ./PalServer-arm64.sh 1> /dev/null
      else
          timeout --preserve-status 15s ./PalServer.sh 1> /dev/null
      fi

      # Wait for shutdown
      sleep 5
      cp /palworld/DefaultPalWorldSettings.ini "$bootstrap_settings_file"
  fi
else
  LogAction "GENERATING CONFIG"
  LogInfo "Using Env vars to create PalWorldSettings.ini"
  /home/steam/server/compile-settings.sh || exit
fi

if [ "${DISABLE_GENERATE_ENGINE,,}" = false ]; then
    /home/steam/server/compile-engine.sh || exit
fi

LogAction "GENERATING CRONTAB"
truncate -s 0  "/home/steam/server/crontab"

if [ "${BACKUP_ENABLED,,}" = true ]; then
    LogInfo "BACKUP_ENABLED=${BACKUP_ENABLED,,}"
    LogInfo "Adding cronjob for auto backups"
    echo "$BACKUP_CRON_EXPRESSION bash /usr/local/bin/backup" >> "/home/steam/server/crontab"
    supercronic -quiet -test -no-reap "/home/steam/server/crontab" || exit
fi

if [ "${AUTO_UPDATE_ENABLED,,}" = true ] && [ "${RUN_MODE,,}" = "windows" ]; then
    LogWarn "AUTO_UPDATE_ENABLED is not supported with RUN_MODE=windows (version tracking is Linux-depot-specific). UPDATE_ON_BOOT still updates on every container start."
elif [ "${AUTO_UPDATE_ENABLED,,}" = true ] && [ "${UPDATE_ON_BOOT}" = true ]; then
    LogInfo "AUTO_UPDATE_ENABLED=${AUTO_UPDATE_ENABLED,,}"
    LogInfo "Adding cronjob for auto updating"
    echo "$AUTO_UPDATE_CRON_EXPRESSION bash /usr/local/bin/update" >> "/home/steam/server/crontab"
    supercronic -quiet -test -no-reap "/home/steam/server/crontab" || exit
fi

if [ "${AUTO_REBOOT_ENABLED,,}" = true ] && [ "${REST_API_ENABLED,,}" = true ]; then
    LogInfo "AUTO_REBOOT_ENABLED=${AUTO_REBOOT_ENABLED,,}"
    LogInfo "Adding cronjob for auto rebooting via REST API"
    echo "$AUTO_REBOOT_CRON_EXPRESSION bash /home/steam/server/auto_reboot.sh" >> "/home/steam/server/crontab"
    supercronic -quiet -test -no-reap "/home/steam/server/crontab" || exit
fi

if [ -s "/home/steam/server/crontab" ]; then
    supercronic -passthrough-logs -no-reap "/home/steam/server/crontab" &
    LogInfo "Cronjobs started"
else
    LogInfo "No Cronjobs found"
fi

# Configure RCON settings.
# DEPRECATED: RCON will be removed in a future release.
cat >/home/steam/server/rcon.yaml  <<EOL
default:
  address: "127.0.0.1:${RCON_PORT}"
  password: "${ADMIN_PASSWORD}"
EOL

CHILD_PIDS=()
if PlayerLogging_isEnabled; then
    if [[ "$(id -u)" -eq 0 ]]; then
        su steam -c /home/steam/server/player_logging.sh &
    else
        /home/steam/server/player_logging.sh &
    fi
    CHILD_PIDS+=($!)
fi

LogAction "Starting Server"
DiscordMessage "Start" "${DISCORD_PRE_START_MESSAGE}" "success" "${DISCORD_PRE_START_MESSAGE_ENABLED}" "${DISCORD_PRE_START_MESSAGE_URL}"

echo "${STARTCOMMAND[*]}"
"${STARTCOMMAND[@]}"

LogAction "Ending Server"
if [ ${#CHILD_PIDS[@]} -ne 0 ]; then
    wait "${CHILD_PIDS[@]}"
fi

DiscordMessage "Stop" "${DISCORD_POST_SHUTDOWN_MESSAGE}" "failure" "${DISCORD_POST_SHUTDOWN_MESSAGE_ENABLED}" "${DISCORD_POST_SHUTDOWN_MESSAGE_URL}"
exit 0
