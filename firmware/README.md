# Firmware — v4.7.5+build.283

`src/` to **dokładnie to, co jest wgrane na ESP32-S3**, rozpakowane z
`src.zip` (SHA256 `6f3e3998ee45055092c05d9bc8947d153b67a72646bc5551c18cf40e749950c9`).

## Jak zbudować

1. Skopiuj swoje `secrets.h` do `src/`.
   Wymagane makra: `FIREBASE_HOST`, `FIREBASE_API_KEY`, `FIREBASE_USER_EMAIL`,
   `FIREBASE_USER_PASSWORD`, `CMD_TOKEN`.
   Kod ma `#error` + `static_assert(!rybySecretIsTemplate(CMD_TOKEN))`,
   więc brak pliku albo wartość szablonowa wywalą build z jasnym komunikatem.
2. Dołóż `platformio.ini` ze swojego projektu — **nie ma go w `src.zip`**,
   więc nie ma go też tutaj. Płytka: `esp32-s3-devkitc-1`.
3. `pio run -t upload` albo OTA z panelu.

Katalog `src/` mirroruje `src.zip` z dwoma wyjątkami:
- pominięte 4 backupy (`*.bak`, `*.pre-v253`) — historia, część z tokenami;
- `PLAN_WDROZENIOWY_lwip_sntp_crash.md` przeniesiony do `docs/`.

## Kodowanie plików

Zachowane oryginalne, nie normalizowane:
- `Ryby_LED_fi_S3.cpp` — **CRLF**, 19 089 linii, bez BOM
- pozostałe moduły — **LF**

Przy edycji pilnuj tego, żeby diff nie pokazywał zmiany całego pliku.

## Znane pułapki w tym kodzie

- **`setHandshakeTimeout()` bierze SEKUNDY, nie milisekundy.**
  `NetworkClientSecure.cpp` robi `handshake_timeout = arg * 1000`.
  W `src/` jest to już poprawne (8 miejsc, wartości `4`/`5`) — naprawione
  w build283. **Ale `ota_github.cpp` został wtedy pominięty** i ma `8000`
  oraz `15000`, czyli 2,2 h i 4,17 h. Patrz `patches/`.
- `setTimeout()` to milisekundy (Stream) — tam wartości są poprawne.
- `setConnectionTimeout()` **jest** dostępna w arduino-esp32 3.3.8 i kod jej
  używa; komentarz przy `tgEnsureConnected()` mówiący „niedostępna” jest
  nieaktualny.
- Wersja firmware była logowana przed `LittleFS.begin()`, więc nie trafiała
  do pliku logu. `logToFile()` zaczyna się od `if (!littlefsReady) return;`.
  Dlatego w logach urządzenia nie ma linii `tag=FW`. Naprawione w `patches/`.

## OTA a widoczność repo

`ota_github.cpp` pobiera release'y z
`api.github.com/repos/zielinski25/ryby-led/releases?per_page=1` **bez
uwierzytelnienia**. Repo musi zostać publiczne, inaczej OTA przestanie
widzieć nowe wersje. Dlatego sekrety wynosimy z repo, a nie zamykamy repo.

Porównanie wersji bierze tylko pierwsze 3 segmenty semver (`4.7.5`),
więc samo podbicie `+build.NNN` nie wyzwoli aktualizacji.
