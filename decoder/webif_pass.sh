#!/bin/sh
# webif_pass.sh v1.0 (2026-11-30) - zmiana hasla WebIF OSCama
#
# Uzycie:
#   webif_pass.sh            -> generuje losowe haslo 16 znakow
#   webif_pass.sh <haslo>    -> ustawia podane haslo (min. 8 znakow, bez spacji)
#
# Robi kopie oscam.conf (rozszerzenie .bak.HHMMSS), podmienia TYLKO linie httppwd,
# restartuje softcam i sprawdza, czy OSCam wstal oraz czy port WebIF nasluchuje.
# Jesli OSCam nie wstanie - przywraca kopie automatycznie.
# Haslo jest pokazywane RAZ, na konsoli. Nie jest zapisywane nigdzie indziej.

CONF="${CONF:-/etc/tuxbox/config/oscam-emu/oscam.conf}"
RESTART="${RESTART:-/usr/local/sbin/softcam_restart_safe.sh}"
WAIT="${WAIT:-15}"
PIDCMD="${PIDCMD:-pidof oscam oscam-emu oscam-smod}"

pid(){ $PIDCMD 2>/dev/null; }
get(){ awk -F= -v k="$1" '$1 ~ "^[ \t]*"k"[ \t]*$" {gsub(/^[ \t]+|[ \t]+$/,"",$2); print $2; exit}' "$CONF" 2>/dev/null; }

NEW="$1"
if [ -z "$NEW" ]; then
  NEW=$(head -c 200 /dev/urandom 2>/dev/null | tr -dc 'A-HJ-NP-Za-km-z2-9' | head -c 16)
  GEN=1
fi
if [ -z "$NEW" ]; then echo "BLAD: nie udalo sie wygenerowac hasla"; exit 1; fi
case "$NEW" in *" "*) echo "BLAD: haslo nie moze zawierac spacji"; exit 1 ;; esac
if [ ${#NEW} -lt 8 ]; then echo "BLAD: haslo musi miec min. 8 znakow"; exit 1; fi
if [ ! -f "$CONF" ]; then echo "BLAD: brak $CONF"; exit 1; fi
if ! grep -q "^[[:space:]]*httppwd[[:space:]]*=" "$CONF"; then
  echo "BLAD: w $CONF nie ma ustawienia 'httppwd' (sekcja [webif])"
  exit 1
fi

PORT=$(get httpport); PORT="${PORT:-8888}"
PORTHEX=$(printf '%04X' "$PORT" 2>/dev/null)
OLDP=$(pid)

BK="$CONF.bak.$(date +%H%M%S)"
cp "$CONF" "$BK" || { echo "BLAD: nie udalo sie zrobic kopii"; exit 1; }
echo "kopia: $BK"

sed "s/^[[:space:]]*httppwd[[:space:]]*=.*/httppwd                       = $NEW/" "$CONF" > /tmp/oscam.conf.pwd 2>/dev/null
if ! grep -q "^[[:space:]]*httppwd[[:space:]]*=[[:space:]]*$NEW[[:space:]]*$" /tmp/oscam.conf.pwd; then
  echo "BLAD: podmiana nie wyszla - nic nie zmieniam"; rm -f /tmp/oscam.conf.pwd; exit 1
fi
cp /tmp/oscam.conf.pwd "$CONF"; rm -f /tmp/oscam.conf.pwd
echo "haslo zmienione w $CONF"

echo "restart softcamu..."
"$RESTART"
sleep "$WAIT"

P=$(pid)
if [ -z "$P" ]; then
  echo "!!! OSCam nie wstal -> przywracam kopie"
  cp "$BK" "$CONF"; "$RESTART"; sleep 15
  echo "przywrocono; PID: $(pid) (stare haslo nadal dziala)"
  exit 1
fi
echo "OSCam PID: $P (przed zmiana: ${OLDP:-brak})"

if [ -n "$PORTHEX" ]; then
  if grep -qi ":$PORTHEX " /proc/net/tcp /proc/net/tcp6 2>/dev/null; then
    echo "WebIF: port $PORT nasluchuje - OK"
  else
    echo "UWAGA: port $PORT nie wyglada na otwarty (sprawdz /proc/net/tcp)"
  fi
fi

echo ""
echo "==================================================="
echo "  HASLO WebIF (login bez zmian: $(get httpuser)):"
echo ""
echo "      $NEW"
echo ""
echo "==================================================="
if [ "$GEN" = "1" ]; then echo "  (wygenerowane automatycznie - zapisz je TERAZ)"; fi
echo "  Pokazywane tylko raz. Zapisz w menedzerze hasel."
echo "  Stare haslo: kopia $BK"
echo "  Powrot do starego:  cp $BK $CONF && $RESTART"
