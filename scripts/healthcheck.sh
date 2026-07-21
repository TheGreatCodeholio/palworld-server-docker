#!/bin/bash
# HEALTHCHECK CMD target. RUN_MODE determines which process name to look for
# since the Windows build under Proton runs a different binary than the
# native Linux build.
if [ "${RUN_MODE,,}" = "windows" ]; then
    pgrep -f "PalServer-Win64" > /dev/null
else
    pgrep "PalServer-Linux" > /dev/null
fi
