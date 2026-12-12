Ryby LED firmware v5.0.9 — SOURCE UPDATE, NOT FLASHABLE

Contents:
- firmware/src/ — firmware sources, including the v5.0.9 version guard and startup library-version log
- firmware/CHANGELOG.md — release notes and honest test status
- firmware/patches/platformio-deps-v5.0.9.txt — exact dependency edits for the local PlatformIO project
- version.txt — firmware version marker

Before building, update the local platformio.ini [base] lib_deps exactly as shown in
firmware/patches/platformio-deps-v5.0.9.txt:
    ESP32Async/AsyncTCP @ 3.6.1
    ESP32Async/ESPAsyncWebServer @ 3.12.1

Retain the matching local board definition, partitions.csv, and private secrets.h.
Do not upload or share secrets.h. This package contains no firmware.bin, bootloader,
partition image, platformio.ini, board JSON, partitions.csv, or secrets.h. It cannot
be flashed directly.

The source requires the dependency minimums above and will stop compilation when an
older library is selected. On boot the firmware logs the resolved versions using
 tag=NET-LIB. Confirm the log reports AsyncTCP=3.6.1 and ESPAsyncWebServer=3.12.1.

Build and device-testing status: only the compile-time version check was tested with
real library headers. A full PlatformIO build, flash, and offline/Wi-Fi-loss tests were
not performed in this environment. Firmware already installed on the device is not
changed by this package.
