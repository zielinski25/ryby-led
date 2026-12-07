Ryby LED firmware v5.0.8 — SOURCE ONLY, NOT FLASHABLE

This ZIP contains firmware source code, including the Firebase log-volume
reduction and the RTC loop-checkpoint trace. It does NOT contain firmware.bin,
bootloader.bin, partition-table.bin, platformio.ini, or secrets.h.
Do not try to flash this ZIP directly to the ESP32-S3.

To build safely, copy firmware/src into the matching local PlatformIO project,
retain that project's platformio.ini and private secrets.h, build it, and flash
the resulting firmware image only after the build succeeds. Do not upload or
commit secrets.h. The local build configuration and secrets were not available
here, so this source was not compiled or tested on an ESP32.

The installed ESP firmware remains whatever is currently on the device; this
source archive does not update the ESP by itself.
