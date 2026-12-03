#!/bin/sh
# webif_pass.sh v1.1 (2026-11-30) - ustawienie/zmiana hasla WebIF OSCama
#
# Uzycie:
#   webif_pass.sh            -> generuje losowe haslo 16 znakow
#   webif_pass.sh <haslo>    -> ustawia podane haslo (min. 8 znakow, bez spacji)
#
# Dziala w OBU przypadkach:
#   - w [webif] jest juz httppwd  -> podmienia wartosc
#   - w [webif] NIE MA httppwd    -> dopisuje linie (WebIF byl otwarty bez hasla!)
# Jesli brakuje httpuser, dopisuje httpuser = admin (login mozna zmienic recznie).
#
# Kopia oscam.conf (.bak.HHMMSS) przed zmiana, restart softcamu, sprawdzenie PID,
# portu i tego, czy WebIF wymaga teraz logowania (HTTP 401 = dobrze, 200 = bez hasla).
# Gdy OSCam nie wstanie - automatyczny powrot. Haslo pokazywane RAZ, tylko na konsoli.

CONF="${CONF:-/etc/tuxbox/config/oscam-emu/oscam.conf}"
RESTART="${RESTART:-/usr/local/sbin/softcam_restart_safe.sh}"
WAIT="${WAIT:-15}"
PIDCMD="${PIDCMD:-pidof oscam oscam-emu oscam-smod}"

pid(){ $PIDCMD 2>/dev/null; }
get(){ grep "^[[:space:]]*$1[[:space:]]*=" "$CONF" 2>/dev/null | tail -1 | sed 's/.*=[[:space:]]*//' | tr -d ' \r'; }

HTTPCODE(){
  python3 - "$1" <<'PYEOF' 2>/dev/null
import sys, urllib.request, urllib.error
try:
    r = urllib.request.urlopen(sys.argv[1], timeout=6)
    print(r.status if hasattr(r, "status") else r.code)
except urllib.error.HTTPError as e:
    print(e.code)
except Exception:
    print("000")
PYEOF
}

NEW="$1"
if [ -z "$NEW" ]; then
  NEW=$(head -c 200 /dev/urandom 2>/dev/null | tr -dc 'A-HJ-NP-Za-km-z2-9' | head -c 16)
  GEN=1
fi
if [ -z "$NEW" ]; then echo "BLAD: nie udalo sie wygenerowac hasla"; exit 1; fi
case "$NEW" in *" "*) echo "BLAD: haslo nie moze zawierac spacji"; exit 1 ;; esac
if [ ${#NEW} -lt 8 ]; then echo "BLAD: haslo musi miec min. 8 znakow"; exit 1; fi
if [ ! -f "$CONF" ]; then echo "BLAD: brak $CONF"; exit 1; fi
if ! grep -q "^[[:space:]]*\[webif\]" "$CONF"; then
  echo "BLAD: w $CONF nie ma sekcji [webif] - nie zgaduje, gdzie dopisac"
  exit 1
fi

PORT=$(get httpport); PORT="${PORT:-8888}"
PORTHEX=$(printf '%04X' "$PORT" 2>/dev/null)
HASPWD=0
grep -q "^[[:space:]]*httppwd[[:space:]]*=" "$CONF" && HASPWD=1
HASUSR=0
grep -q "^[[:space:]]*httpuser[[:space:]]*=" "$CONF" && HASUSR=1

BK="$CONF.bak.$(date +%H%M%S)"
cp "$CONF" "$BK" || { echo "BLAD: nie udalo sie zrobic kopii"; exit 1; }
echo "kopia: $BK"

if [ "$HASPWD" = "1" ]; then
  echo "tryb: podmiana istniejacego httppwd"
else
  echo "tryb: dopisanie httppwd (w [webif] nie bylo hasla)"
fi

awk -v pw="$NEW" -v haspwd="$HASPWD" -v adduser="$([ "$HASUSR" = "1" ] && echo 0 || echo 1)" '
  BEGIN { inw=0; done=0; usr=0 }
  /^[[:space:]]*\[/ { inw = ($0 ~ /^[[:space:]]*\[webif\]/) ? 1 : 0 }
  {
    if (inw && $0 ~ /^[[:space:]]*httppwd[[:space:]]*=/) {
      print "httppwd                       = " pw; done=1; next
    }
    if (inw && adduser==1 && $0 ~ /^[[:space:]]*httpuser[[:space:]]*=/) {
      print; usr=1; next
    }
    print
    if (inw && haspwd==0 && done==0 && $0 ~ /^[[:space:]]*httpport[[:space:]]*=/) {
      print "httppwd                       = " pw; done=1
    }
  }
  END {
    if (done==0 && haspwd==0) { print "httppwd                       = " pw }
  }
' "$CONF" > /tmp/oscam.conf.pwd

if ! grep -q "^[[:space:]]*httppwd[[:space:]]*=[[:space:]]*$NEW[[:space:]]*$" /tmp/oscam.conf.pwd; then
  echo "BLAD: nie udalo sie wpisac httppwd - nic nie zmieniam"; rm -f /tmp/oscam.conf.pwd; exit 1
fi
if [ "$HASUSR" = "0" ]; then
  awk '/^[[:space:]]*\[webif\]/ { print; print "httpuser                      = admin"; next } { print }' /tmp/oscam.conf.pwd > /tmp/oscam.conf.pwd2
  mv /tmp/oscam.conf.pwd2 /tmp/oscam.conf.pwd
  echo "dopisano httpuser = admin (jesli chcesz inny login - powiedz, zmienimy)"
fi
cp /tmp/oscam.conf.pwd "$CONF"; rm -f /tmp/oscam.conf.pwd
chmod 640 "$CONF" 2>/dev/null
echo "zapisane w $CONF"

echo "restart softcamu..."
"$RESTART"
sleep "$WAIT"

P=$(pid)
if [ -z "$P" ]; then
  echo "!!! OSCam nie wstal -> przywracam kopie"
  cp "$BK" "$CONF"; "$RESTART"; sleep 15
  echo "przywrocono; PID: $(pid)"
  exit 1
fi
echo "OSCam PID: $P"

if [ -n "$PORTHEX" ] && grep -qi ":$PORTHEX " /proc/net/tcp /proc/net/tcp6 2>/dev/null; then
  echo "port WebIF $PORT: nasluchuje"
else
  echo "UWAGA: port $PORT nie nasluchuje"
fi

CODE=$(HTTPCODE "http://127.0.0.1:$PORT/")
case "$CODE" in
  401) echo "WebIF: wymaga logowania (HTTP 401) - DOBRZE" ;;
  200) echo "UWAGA: WebIF odpowiada 200 bez logowania - haslo jeszcze nie dziala" ;;
  000) echo "WebIF: brak odpowiedzi (moze httpallowed nie obejmuje 127.0.0.1)" ;;
  *)   echo "WebIF: HTTP $CODE" ;;
esac

echo ""
echo "==================================================="
echo "  LOGIN WebIF: $(get httpuser)"
echo "  HASLO WebIF:"
echo ""
echo "      $NEW"
echo ""
echo "==================================================="
[ "$GEN" = "1" ] && echo "  (wygenerowane automatycznie - zapisz TERAZ)"
echo "  Pokazywane tylko raz. Stara konfiguracja: $BK"
echo "  Powrot: cp $BK $CONF && $RESTART"
