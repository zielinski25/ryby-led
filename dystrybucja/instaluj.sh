#!/bin/sh
# instaluj.sh v1.0 (2026-11-30) - instalacja pakietu (z pakuj.sh) na DRUGIM dekoderze
#
# Uzycie:
#   instaluj.sh /sciezka/ryby_kit_YYYYMMDD_HHMM.tar.gz
#
# Co robi:
#   1. sprawdza archiwum i pokazuje manifest (wersja image, lista plikow),
#   2. pyta o potwierdzenie (pomin: YES=1),
#   3. robi kopie istniejacych plikow do /root/ryby_backup_<data>/ (zmien: BKDIR=...)
#   4. instaluje skrypty do SBIN (BEZ czesci telegramowej - zawsze),
#   5. instaluje konfiguracje OSCama do CONFDIR (pomin: NO_CONF=1),
#   6. dokleja brakujace wpisy cron (bez telegramu; pomin: NO_CRON=1),
#   7. restartuje softcam (pomin: NO_RESTART=1) i wypisuje liste kontrolna.
#
# Nic nie kasuje: istniejace pliki sa najpierw kopiowane.

SBIN="${SBIN:-/usr/local/sbin}"
CONFDIR="${CONFDIR:-/etc/tuxbox/config/oscam-emu}"
RESTART="${RESTART:-/usr/local/sbin/softcam_restart_safe.sh}"
AUTO_DEST="${AUTO_DEST:-/etc/oscam_auto.conf}"
MARKER="${MARKER:-/etc/ryby_no_telegram}"
DEST_BIN="${DEST_BIN:-/usr/bin}"
DEST_INITD="${DEST_INITD:-/etc/init.d}"
DEST_DEF="${DEST_DEF:-/etc/default}"
HOSTS="${HOSTS:-/etc/hosts}"
NO_TG_HOSTS="${NO_TG_HOSTS:-1}"
NO_CONF="${NO_CONF:-0}"; NO_CRON="${NO_CRON:-0}"; NO_RESTART="${NO_RESTART:-0}"
YES="${YES:-0}"
BKDIR="${BKDIR:-/root}"
BLACKLIST="tg_bot.py bot_token.sh"

said(){ echo "  $*"; }
have_tty(){ { true >/dev/tty; } 2>/dev/null; }
die(){ echo "BLAD: $*"; [ -n "$WORK" ] && rm -rf "$WORK"; exit 1; }

KIT="$1"
[ -n "$KIT" ] || { echo "uzycie: $0 <pakiet.tar.gz>"; exit 1; }
[ -f "$KIT" ] || die "nie ma pliku $KIT"

WORK="/tmp/ryby_install.$$"
mkdir -p "$WORK" || die "nie moge utworzyc $WORK"
trap 'rm -rf "$WORK"' EXIT INT TERM
tar xzf "$KIT" -C "$WORK" 2>/dev/null || die "archiwum uszkodzone albo to nie tar.gz"

echo "== MANIFEST z pakietu =="
[ -f "$WORK/MANIFEST.txt" ] && sed -n '1,12p' "$WORK/MANIFEST.txt" | sed 's/^/  /'

echo ""
echo "== CO ZOSTANIE ZROBIONE =="
said "skrypty      -> $SBIN ($(ls -1 "$WORK/sbin" 2>/dev/null | grep -c .) plikow, bez telegramu)"
if [ "$NO_CONF" = "1" ]; then said "konfiguracja -> POMINIETA (NO_CONF=1)"
elif [ -d "$WORK/oscam" ]; then said "konfiguracja -> $CONFDIR ($(ls -1 "$WORK/oscam" | grep -c .) plikow, z danymi readera)"
else said "konfiguracja -> brak w pakiecie"; fi
if [ "$NO_CRON" = "1" ]; then said "cron         -> POMINIETY (NO_CRON=1)"
else said "cron         -> doklejone brakujace wpisy (bez telegramu)"; fi
[ "$NO_RESTART" = "1" ] && said "restart      -> POMINIETY (NO_RESTART=1)" || said "restart      -> $RESTART"

if [ "$YES" != "1" ]; then
  printf "\nKontynuowac? [t/N]: "
  if have_tty; then
    read -r ANS < /dev/tty 2>/dev/null || ANS=""
  else
    read -r ANS 2>/dev/null || ANS=""
  fi
  case "$ANS" in
    t|T|y|Y|tak|TAK) ;;
    "")
      echo "przerwane - brak potwierdzenia."
      echo "  Jesli nie ma konsoli (WebIF/ssh bez terminala), uruchom:"
      echo "    YES=1 $0 $KIT"
      exit 0 ;;
    *) echo "przerwane - nic nie zmieniono"; exit 0 ;;
  esac
fi

BK="$BKDIR/ryby_backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BK/sbin" "$BK/oscam" "$BK/cron" || die "nie moge utworzyc $BK"
echo ""
echo "== 1. kopia istniejacych plikow -> $BK =="

echo "== 2. skrypty =="
mkdir -p "$SBIN"
for f in "$WORK"/sbin/*; do
  [ -f "$f" ] || continue
  b=$(basename "$f")
  skip=0
  for x in $BLACKLIST; do [ "$b" = "$x" ] && skip=1; done
  if [ "$skip" = "1" ]; then said "pomijam $b (telegram)"; continue; fi
  [ -f "$SBIN/$b" ] && cp "$SBIN/$b" "$BK/sbin/$b"
  cp "$f" "$SBIN/$b" && chmod 755 "$SBIN/$b"
  said "$b"
done
[ -f "$WORK/oscam_auto.conf" ] && {
  [ -f "$AUTO_DEST" ] && cp "$AUTO_DEST" "$BK/oscam_auto.conf"
  cp "$WORK/oscam_auto.conf" "$AUTO_DEST"
  chmod 600 "$AUTO_DEST"
  said "$AUTO_DEST (bez TELEGRAM_*)"
}

: > "$MARKER" 2>/dev/null && said "znacznik $MARKER (check_all pominie kontrole bota)"
mkdir -p "$DEST_BIN" "$DEST_INITD" 2>/dev/null
if [ -d "$WORK/bin" ]; then
  echo "== 2b. binarka OSCama =="
  SRCH=$(grep -m1 '^arch:' "$WORK/MANIFEST.txt" 2>/dev/null | sed 's/arch:[[:space:]]*//')
  MYARCH=$(uname -m)
  if [ -n "$SRCH" ] && [ "$SRCH" != "$MYARCH" ]; then
    said "UWAGA: binarka z architektury $SRCH, a ten dekoder to $MYARCH"
    said "       (binarka moze sie nie uruchomic - wtedy zostaje instalacja z feedu)"
  fi
  for f in "$WORK"/bin/*; do
    [ -f "$f" ] || continue
    b=$(basename "$f")
    [ -f "$DEST_BIN/$b" ] && cp "$DEST_BIN/$b" "$BK/sbin/$b.bin" 2>/dev/null
    cp "$f" "$DEST_BIN/$b" && chmod 755 "$DEST_BIN/$b" && said "$DEST_BIN/$b"
  done
fi
if [ -d "$WORK/initd" ]; then
  echo "== 2c. skrypty startowe softcamu =="
  for f in "$WORK"/initd/*; do
    [ -f "$f" ] || continue
    b=$(basename "$f")
    case "$b" in
      softcam*) DEST="$DEST_INITD/$b" ;;
      *) DEST="$DEST_DEF/$b" ;;
    esac
    [ -f "$DEST" ] && cp "$DEST" "$BK/sbin/$b.init" 2>/dev/null
    cp "$f" "$DEST" && chmod 755 "$DEST" && said "$DEST"
  done
fi

if [ "$NO_CONF" != "1" ] && [ -d "$WORK/oscam" ]; then
  echo "== 3. konfiguracja OSCama =="
  mkdir -p "$CONFDIR"
  for f in "$WORK"/oscam/*; do
    [ -f "$f" ] || continue
    b=$(basename "$f")
    [ -f "$CONFDIR/$b" ] && cp "$CONFDIR/$b" "$BK/oscam/$b"
    cp "$f" "$CONFDIR/$b"
    said "$b"
  done
  echo "  (poprzednia konfiguracja: $BK/oscam)"
else
  echo "== 3. konfiguracja OSCama: pominieta =="
fi

if [ "$NO_CRON" != "1" ] && [ -s "$WORK/crontab.txt" ]; then
  echo "== 4. cron =="
  if command -v crontab >/dev/null 2>&1; then
    crontab -l 2>/dev/null | grep -v -i "tg_bot\|telegram\|bot_token" > /tmp/cron_new.$$ 2>/dev/null
    cp /tmp/cron_new.$$ "$BK/cron/crontab.txt" 2>/dev/null
    ADD=0
    while IFS= read -r line; do
      case "$line" in ""|\#*) continue ;; esac
      if ! grep -qxF "$line" /tmp/cron_new.$$ 2>/dev/null; then
        printf '%s\n' "$line" >> /tmp/cron_new.$$
        said "dodaje: $(echo "$line" | cut -c1-70)"
        ADD=$((ADD+1))
      fi
    done < "$WORK/crontab.txt"
    if [ "$ADD" -gt 0 ]; then
      crontab /tmp/cron_new.$$ && said "cron zapisany (+$ADD wpisow)"
    else
      said "cron juz aktualny - bez zmian"
    fi
    rm -f /tmp/cron_new.$$
  else
    said "brak crontab - pomijam"
  fi
else
  echo "== 4. cron: pominety =="
fi

echo "== 5. blokada telegramu =="
# 5a. stub tg_bot.py - jesli jakis skrypt wola bota, dostanie "cicho i bez wysylki"
if [ -f "$SBIN/tg_bot.py" ]; then
  case "$(head -3 "$SBIN/tg_bot.py" | grep -c 'BOT OFF')" in
    0) cp "$SBIN/tg_bot.py" "$BK/sbin/tg_bot.py.real" 2>/dev/null; said "uwaga: istniejacego tg_bot.py odlozono do $BK/sbin/tg_bot.py.real" ;;
  esac
fi
cat > "$SBIN/tg_bot.py.stub" <<'STUBEOF'
#!/usr/bin/env python3
# STUB - telegram wylaczony na tym dekoderze (instaluj.sh)
# Kazde wywolanie konczy sie cicho: nic nie jest wysylane, argumenty trafiaja do logu.
import sys, time
try:
    with open('/tmp/tg_bot_stub.log', 'a') as f:
        f.write('%s %s\n' % (time.strftime('%Y-%m-%d %H:%M:%S'), ' '.join(sys.argv[1:])[:200]))
except Exception:
    pass
print('BOT OFF (telegram wylaczony)')
sys.exit(0)
STUBEOF
mv "$SBIN/tg_bot.py.stub" "$SBIN/tg_bot.py"
chmod 755 "$SBIN/tg_bot.py"
said "podstawiono atrape tg_bot.py (BOT OFF) - wywolania nie wysylaja nic"

# 5b. api.telegram.org -> 127.0.0.1 (twarda blokada na poziomie DNS/hosts)
if [ "$NO_TG_HOSTS" = "1" ]; then
  if [ -f "$HOSTS" ]; then
    cp "$HOSTS" "$BK/hosts" 2>/dev/null
    if grep -q "api.telegram.org" "$HOSTS"; then
      said "$HOSTS: wpis api.telegram.org juz jest"
    else
      printf '\n# dodane przez instaluj.sh %s - telegram wylaczony\n127.0.0.1 api.telegram.org\n::1 api.telegram.org\n' "$(date '+%Y-%m-%d %H:%M')" >> "$HOSTS"
      said "$HOSTS: dodano api.telegram.org -> 127.0.0.1 (kopie: $BK/hosts)"
    fi
  else
    said "brak $HOSTS - pomijam blokade DNS"
  fi
else
  said "blokada hosts pominieta (NO_TG_HOSTS=0)"
fi

if [ "$NO_RESTART" != "1" ] && [ -x "$RESTART" ]; then
  echo "== 5. restart softcamu =="
  "$RESTART"
else
  echo "== 5. restart: pominety =="
fi

echo ""
echo "== 6. KONTROLA =="
BAD=0
for f in check_all.sh panel.sh verify_changes.sh oscam_supervisor.sh; do
  if [ -f "$SBIN/$f" ]; then said "$f: jest"; else said "$f: BRAK"; BAD=$((BAD+1)); fi
done
if [ -f "$SBIN/tg_bot.py" ]; then
  if head -5 "$SBIN/tg_bot.py" 2>/dev/null | grep -q "STUB\|BOT OFF"; then
    said "tg_bot.py = atrapa (BOT OFF) - nic nie wysyla"
  else
    said "UWAGA: prawdziwy tg_bot.py na dysku - podmien na atrape albo usun"
  fi
fi
if grep -q "api.telegram.org" "$HOSTS" 2>/dev/null; then
  said "hosts: api.telegram.org zablokowany"
fi
if crontab -l 2>/dev/null | grep -qi "tg_bot\|telegram"; then
  said "UWAGA: w cronie sa wpisy telegramowe - usun je recznie: crontab -e"
else
  said "cron: brak wpisow telegramowych"
fi
if [ -f "$CONFDIR/oscam.conf" ]; then
  said "pmt_mode=$(grep -m1 '^[[:space:]]*pmt_mode' "$CONFDIR/oscam.conf" | sed 's/.*=[[:space:]]*//')  extended_cw_api=$(grep -m1 '^[[:space:]]*extended_cw_api' "$CONFDIR/oscam.conf" | sed 's/.*=[[:space:]]*//')  boxtype=$(grep -m1 '^[[:space:]]*boxtype' "$CONFDIR/oscam.conf" | sed 's/.*=[[:space:]]*//')"
fi

echo ""
echo "  kopia poprzednich plikow: $BK"
echo "  nastepne kroki:"
echo "    1) /usr/local/sbin/verify_changes.sh"
echo "    2) /usr/local/sbin/check_all.sh"
echo "    3) panel: http://<ip-dekodera>:8080"
echo ""
echo "  Telegram NIE zostal zainstalowany ani wpisany do crona."
[ "$BAD" = "0" ] && echo "  Instalacja zakonczona." || echo "  Uwaga: brakuje $BAD skryptow - sprawdz pakiet."
