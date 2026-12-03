#!/bin/sh
# pakuj.sh v1.0 (2026-11-30) - pakiet przenosny calego systemu na drugi dekoder
#
# Uruchamiac NA DEKODERZE ZRODLOWYM (u siebie). Tworzy JEDEN plik .tar.gz
# z:

#   - skryptami z katalogu SBIN (bez czesci telegramowej),
#   - konfiguracja OSCama z CONFDIR (UWAGA: zawiera dane logowania readera!),
#   - wpisami cron (bez linii telegramowych),
#   - MANIFEST.txt z wersjami, rozmiarami i sumami kontrolnymi.
#
# Telegram jest WYKLUCZONY na poziomie pakowania:
#   - tg_bot.py i bot_token.sh nie trafiaja do archiwum,
#   - z /etc/oscam_auto.conf usuwane sa linie TELEGRAM_*,
#   - z crona usuwane sa linie zawierajace tg_bot / telegram.
#
# Uzycie:
#   pakuj.sh                 -> /tmp/ryby_kit_YYYYMMDD_HHMM.tar.gz
#   pakuj.sh /sciezka/plik   -> wlasna nazwa pliku

SBIN="${SBIN:-/usr/local/sbin}"
CONFDIR="${CONFDIR:-/etc/tuxbox/config/oscam-emu}"
AUTO="${AUTO:-/etc/oscam_auto.conf}"
OUT="${1:-/tmp/ryby_kit_$(date +%Y%m%d_%H%M).tar.gz}"
WORK=/tmp/ryby_kit_work.$$
BLACKLIST="tg_bot.py bot_token.sh tg_bot_keep.sh"
DROP_REFS="${DROP_REFS:-0}"
BINARIES="${BINARIES:-0}"
BINDIR="${BINDIR:-/usr/bin}"
INITDIR="${INITDIR:-/etc/init.d}"
DEFDIR="${DEFDIR:-/etc/default}"

say(){ echo "  $*"; }
die(){ echo "BLAD: $*"; rm -rf "$WORK"; exit 1; }

mkdir -p "$WORK/sbin" "$WORK/oscam" || die "nie moge utworzyc $WORK"
trap 'rm -rf "$WORK"' EXIT INT TERM

echo "== 1. skrypty z $SBIN =="
[ -d "$SBIN" ] || die "brak katalogu $SBIN"
N=0
for f in "$SBIN"/*; do
  [ -f "$f" ] || continue
  case "$f" in *.sh|*.py) ;; *) continue ;; esac
  b=$(basename "$f")
  skip=0
  for x in $BLACKLIST; do [ "$b" = "$x" ] && skip=1; done
  case "$b" in *tg_bot*|*telegram*|*bot_token*) skip=1 ;; esac
  if [ "$skip" = "1" ]; then say "pomijam: $b (telegram)"; continue; fi
  refs=$(grep -c -i "telegram\|tg_bot\|bot_token" "$f" 2>/dev/null); refs=${refs:-0}
  if [ "$refs" -gt 0 ]; then
    REFLIST="$REFLIST$b ($refs)\n"
    if [ "$DROP_REFS" = "1" ]; then
      say "pomijam: $b (odwoluje sie do telegramu: $refs razy, DROP_REFS=1)"; continue
    fi
  fi
  cp "$f" "$WORK/sbin/$b" || die "nie moge skopiowac $f"
  N=$((N+1))
  say "$b ($(cat "$f" | wc -c) B)"
done
[ "$N" -gt 0 ] || die "nie znalazlem zadnych skryptow w $SBIN"

echo "== 1b. skrypty odwolujace sie do telegramu (zostaly w pakiecie) =="
if [ -n "$REFLIST" ]; then
  printf "$REFLIST" | while IFS= read -r ln; do [ -n "$ln" ] && say "$ln"; done
  echo "  (jesli ktorys ma byc calkiem usuniety: DROP_REFS=1 pakuj.sh)"
else
  say "brak - zaden pakowany skrypt nie wspomina telegramu"
fi

if [ "$BINARIES" = "1" ]; then
  echo "== 1c. binarka OSCama i skrypty startowe (BINARIES=1) =="
  mkdir -p "$WORK/bin" "$WORK/initd"
  for f in "$BINDIR"/oscam* /usr/local/bin/oscam*; do
    [ -f "$f" ] || continue
    cp "$f" "$WORK/bin/$(basename "$f")" || die "nie moge skopiowac $f"
    say "bin/$(basename "$f") ($(cat "$f" | wc -c) B)"
  done
  for f in "$INITDIR"/softcam "$INITDIR"/softcam.*; do
    [ -f "$f" ] || continue
    cp "$f" "$WORK/initd/$(basename "$f")" || die "nie moge skopiowac $f"
    say "initd/$(basename "$f")"
  done
  for f in "$DEFDIR"/softcam*; do
    [ -f "$f" ] || continue
    cp "$f" "$WORK/initd/$(basename "$f")" 2>/dev/null && say "initd/$(basename "$f")"
  done
  [ -d "$WORK/bin" ] && [ "$(ls -1 "$WORK/bin" | grep -c .)" = "0" ] && say "UWAGA: nie znalazlem binarki oscam w $BINDIR ani /usr/local/bin"
else
  echo "== 1c. binarka OSCama: pomijam (uzyj BINARIES=1, zeby dolaczyc) =="
fi

echo "== 2. konfiguracja OSCama z $CONFDIR =="
if [ -d "$CONFDIR" ]; then
  for f in "$CONFDIR"/*; do
    [ -f "$f" ] || continue
    b=$(basename "$f")
    case "$b" in
      *.bak.*|*.bak) say "pomijam kopie: $b"; continue ;;
    esac
    case "$b" in
      oscam.conf|oscam.server|oscam.user|oscam.dvbapi|oscam.srvid|oscam.srvid2|oscam.services|oscam.whitelist|oscam.cacheex|oscam.ccache|oscam.tiers|oscam.guess|oscam.provid|oscam.ratelimit|oscam.emu|SoftCam.Key|softcam.key)
        cp "$f" "$WORK/oscam/$b" || die "nie moge skopiowac $f"
        say "$b ($(cat "$f" | wc -c) B)" ;;
      *) say "pomijam: $b" ;;
    esac
  done
  [ -f "$WORK/oscam/oscam.conf" ] || say "UWAGA: nie ma oscam.conf w $CONFDIR"
else
  say "UWAGA: brak katalogu $CONFDIR - pakuje bez konfiguracji OSCama"
fi

echo "== 3. cron bez telegramu =="
if command -v crontab >/dev/null 2>&1 && crontab -l >/dev/null 2>&1; then
  crontab -l 2>/dev/null | grep -v -i "tg_bot\|telegram\|bot_token" > "$WORK/crontab.txt"
  say "wpisow zachowanych: $(grep -c '' "$WORK/crontab.txt") (telegram wyciety)"
  DROP=$(crontab -l 2>/dev/null | grep -i "tg_bot\|telegram\|bot_token")
  if [ -n "$DROP" ]; then
    echo "  USUNIETE wpisy cron:"
    echo "$DROP" | cut -c1-90 | sed 's/^/    /'
  fi
else
  : > "$WORK/crontab.txt"
  say "brak crona / pusty"
fi

echo "== 4. /etc/oscam_auto.conf bez TELEGRAM_* =="
if [ -f "$AUTO" ]; then
  grep -v -i "^[[:space:]]*TELEGRAM_" "$AUTO" > "$WORK/oscam_auto.conf"
  say "zapisano (linie TELEGRAM_* usuniete)"
else
  say "brak $AUTO - pomijam"
fi

echo "== 5. MANIFEST =="
{
  echo "PAKIET SYSTEMU - dekoder zrodlowy"
  echo "data: $(date '+%Y-%m-%d %H:%M:%S')"
  echo "host: $(cat /proc/stb/info/model 2>/dev/null || uname -n)"
  echo "image: $(head -3 /etc/image-version 2>/dev/null | tr '\n' ' ')"
  echo "kernel: $(uname -r)"
  echo "arch: $(uname -m)"
  echo "oscam: $(ls -l /usr/bin/oscam* 2>/dev/null | awk '{print $NF, $5}' | tr '\n' ' ')"
  echo ""
  echo "PLIKI:"
  ( cd "$WORK" && find . -type f ! -name MANIFEST.txt | sort | while read -r f; do
      if command -v sha256sum >/dev/null 2>&1; then
        echo "  $f  $(cat "$f" | wc -c) B  $(sha256sum "$f" | cut -c1-16)"
      else
        echo "  $f  $(cat "$f" | wc -c) B"
      fi
    done )
  echo ""
  echo "UWAGA: archiwum zawiera dane logowania readera (oscam.server)."
  echo "Przenosic wylacznie prywatnie (pendrive / scp), po instalacji skasowac."
} > "$WORK/MANIFEST.txt"

( cd "$WORK" && tar czf "$OUT" . ) || die "nie udalo sie spakowac"
chmod 600 "$OUT" 2>/dev/null

echo ""
echo "== GOTOWE =="
say "plik: $OUT"
say "rozmiar: $(cat "$OUT" | wc -c) B"
say "zawartosc: $(tar tzf "$OUT" | grep -c .) pozycji"
echo ""
echo "  Zawiera dane logowania readera - nie wysylaj mailem ani przez messengery."
echo "  Na drugim dekoderze:  instaluj.sh $OUT"
