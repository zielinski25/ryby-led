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

## Gdy drugi dekoder nie ma OSCama

`/etc/init.d/softcam` + `/etc/init.d/softcam.None` = jest tylko szkielet startowy, żadnego softcamu.
Dwie drogi:

- **z feedu openATV** (bezpieczniejsze przy innym modelu): menu → Wtyczki → softcam, albo
  `opkg update; opkg list | grep -i oscam`,
- **skopiowanie binarki z dekodera źródłowego** — **tylko ten sam model i image**. Pakowanie:

```sh
BINARIES=1 pakuj.sh
```

Do paczki dochodzą wtedy `bin/` (np. `/usr/bin/oscam-emu`) i `initd/` (`/etc/init.d/softcam*`,
`/etc/default/softcam*`). Instalator sprawdza architekturę (`uname -m`) i ostrzega, jeśli binarka
pochodzi z innego typu procesora.

## Testowanie na własnym koncie, oddanie na koncie kolegi

Podczas testów można użyć swojego konta, ale **jedno konto = jedno połączenie** — dwa dekodery
na tym samym loginie będą się wzajemnie wyrzucać. Dwa scenariusze:

**A. Instaluj bez konfiguracji, testuj cały system bez obrazu** (nic nie koliduje z Twoim dekoderem):

```sh
NO_CONF=1 instaluj.sh /tmp/ryby_kit_XXXX.tar.gz
```

Sprawdzasz wtedy panel, watchdog sieci, supervisor, `check_all`, `check_now` — wszystko poza
dekodowaniem. Konfigurację wgrywasz dopiero przy oddaniu.

**B. Instaluj z konfiguracją, testuj obraz** — wtedy Twój dekoder na chwilę traci połączenie
(albo Ty go wyłączasz na czas testu).

### Zmiana konta przy oddaniu

```sh
zmien_konto.sh show        # podglad (haslo zamaskowane)
zmien_konto.sh set         # pyta o serwer / uzytkownika / haslo i podmienia
```

Skrypt zmienia tylko wybrany `[reader]` (domyślnie pierwszy, albo podaj `label`), robi kopię
`.bak.HHMMSS`, restartuje softcam i przywraca kopię, jeśli OSCam nie wstanie. Hasła nie wypisuje
ani nie zapisuje nigdzie poza `oscam.server` (prawa 640).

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
