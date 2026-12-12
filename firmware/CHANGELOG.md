# Ryby LED Firmware — Changelog

## v5.0.9 — Async network disconnect guard (2026-11-14)

- Required dependency minimums are now checked at compile time:
  - `ESP32Async/AsyncTCP >= 3.6.1`
  - `ESP32Async/ESPAsyncWebServer >= 3.12.1`
- The firmware logs both library versions at startup (`tag=NET-LIB`) to make future crash reports reproducible.
- Rationale: the supplied dumps/logs show WDT/network failures in the async TCP/lwIP path while Wi-Fi may still report connected. Research identified connection-abort/client-lifetime fixes in newer library releases. This is a targeted defensive update, not proof that internet loss alone caused every restart.
- No changes to LED/pump control, Firebase data, credentials, or network retry policy.
- Verification: compile-time version gate tested against real library version headers; old versions are rejected and the required pair is accepted. Full firmware build and hardware/offline tests were not run.

## v5.0.8

See the release notes at the top of `src/Ryby_LED_fi_S3.cpp` and the source archive notes. The supplied source archive is not a flashable binary.
