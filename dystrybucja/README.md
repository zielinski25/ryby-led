# Przenoszenie systemu na drugi dekoder (bez Telegramu)

Cel: drugi dekoder dostaje **ten sam system** co główny — watchdog sieci, supervisor softcamu,
panel, monitor ECM, `check_all`, `verify_changes` — ale **bez żadnej części telegramowej**.

## Dwa pliki, dwie komendy

| Krok | Gdzie | Komenda |
|---|---|---|
| 1. spakuj | **stary** dekoder (działający) | `pakuj.sh` → `/tmp/ryby_kit_<data>.tar.gz` |
| 2. zainstaluj | **nowy** dekoder | `instaluj.sh /ścieżka/pakiet.tar.gz` |

Pakiet zawiera: skrypty z `/usr/local/sbin`, konfigurację OSCama z `/etc/tuxbox/config/oscam-emu`,
cron (bez wpisów telegramowych), `/etc/oscam_auto.conf` bez linii `TELEGRAM_*` oraz `MANIFEST.txt`
z wersją image, kernelem, rozmiarami i sumami kontrolnymi.

## Co pakowanie wyrzuca automatycznie

- `tg_bot.py` i `bot_token.sh` — **nie wchodzą do archiwum**,
- `TELEGRAM_TOKEN`, `TELEGRAM_CHAT_ID` — wycinane z `/etc/oscam_auto.conf`,
- wpisy cron zawierające `tg_bot`, `telegram`, `bot_token` — wycinane.

Instalator zakłada też znacznik `/etc/ryby_no_telegram` — od tej chwili `check_all.sh` nie zgłasza
braku bota ani błędów telegramowych (sekcja pokazuje „telegram wylaczony”).

Instalator dodatkowo sprawdza na końcu, czy w cronie nie ma wpisów telegramowych, i wypisuje
ostrzeżenie, jeśli `tg_bot.py` został na dysku z wcześniejszych prób (nie jest uruchamiany).

## Bezpieczeństwo pakietu

Archiwum zawiera **dane logowania readera** (`oscam.server`). Dlatego:

- plik ma prawa `600`, powstaje w `/tmp`,
- przenosić **pendrivem albo `scp`**, nigdy mailem ani komunikatorem,
- **po instalacji skasować** i z drugiego dekodera, i ze źródłowego `/tmp`.

## Kolejność na nowym dekoderze

1. Sprawdź, czym jest: `/usr/local/sbin/dvb_diag.sh sys` (image, kernel, chipset, ścieżka OSCama).
2. `instaluj.sh <pakiet>` — pyta o potwierdzenie, robi kopię starej konfiguracji do
   `/root/ryby_backup_<data>/`.
3. Jeśli OSCam leży gdzie indziej: `CONFDIR=/inna/sciezka instaluj.sh <pakiet>`.
4. Restart softcamu robi instalator; jeśli obraz nie wstanie — **restart dekodera**
   (SoftCSA wymaga ponownego połączenia enigma2 z OSCamem).
5. `/usr/local/sbin/verify_changes.sh` i `/usr/local/sbin/check_all.sh`.

## Czego ten pakiet NIE przenosi

- **Telegramu** — celowo, na życzenie właściciela drugiego dekodera,
- użytkowników/uprawnień systemowych, sterowników, list kanałów,
- konta u operatora. Uwaga: **jedno konto CCcam = jedno połączenie**. Dwa dekodery na tym samym
  loginie będą się wzajemnie wyrzucać — drugi dekoder powinien dostać własną linię od dostawcy
  albo osobne konto.

## Flagi instalatora

| Zmienna | Efekt |
|---|---|
| `NO_CONF=1` | tylko skrypty, bez ruszania konfiguracji OSCama |
| `NO_CRON=1` | bez zmian w cronie |
| `NO_RESTART=1` | bez restartu softcamu |
| `YES=1` | bez pytania o potwierdzenie (do automatyzacji) |
| `BKDIR=...` | gdzie kopie zapasowe (domyślnie `/root`) |
| `MARKER=...` | ścieżka znacznika „bez telegramu" (domyślnie `/etc/ryby_no_telegram`) |
| `SBIN=...`, `CONFDIR=...`, `AUTO_DEST=...` | inne ścieżki docelowe |
