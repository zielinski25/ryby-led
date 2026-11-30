#!/bin/sh
# verify_changes.sh v1.0 (2026-11-30) - sprawdza, czy wszystkie zmiany z 30.11 sa na miejscu
# Nic nie zmienia. Tylko czyta i wypisuje OK / UWAGA.

CONFDIR="${CONFDIR:-/etc/tuxbox/config/oscam-emu}"
CONF="$CONFDIR/oscam.conf"
SRV="$CONFDIR/oscam.server"
AUTO="${AUTO:-/etc/oscam_auto.conf}"
PANEL="${PANEL:-/usr/local/sbin/panel.sh}"
BOT="${BOT:-/usr/local/sbin/tg_bot.py}"
LOG="${LOG:-/tmp/oscam.log}"
OK=0; BAD=0
ok(){ OK=$((OK+1)); echo "  [OK]   $*"; }
bad(){ BAD=$((BAD+1)); echo "  [UWAGA] $*"; }

val(){ grep "^[[:space:]]*$2[[:space:]]*=" "$1" 2>/dev/null | tail -1 | sed 's/.*=[[:space:]]*//' | tr -d ' \r'; }

echo "== 1. PANEL v2.5 =="
V=$(sed -n '2p' "$PANEL" 2>/dev/null | cut -c1-40)
case "$V" in
  *v2.5*) ok "zainstalowany: $V" ;;
  "") bad "brak $PANEL" ;;
  *) bad "stara wersja: $V" ;;
esac
if grep -q 'cat "$SUP" "$SUP".bak' "$PANEL" 2>/dev/null; then
  ok "liczniki czytaja tez archiwa .bak.*"
else
  bad "brak odczytu z .bak.* (to poprawka v2.5)"
fi

echo "== 2. READER reconnecttimeout =="
RT=$(val "$SRV" reconnecttimeout)
if [ -z "$RT" ]; then
  bad "nie znaleziono reconnecttimeout w $SRV"
elif [ "$RT" = "20" ]; then
  ok "reconnecttimeout = $RT"
else
  bad "reconnecttimeout = $RT (mialo byc 20) - uruchom: CONF=$SRV /usr/local/sbin/oscam_cfg_test.sh reconnecttimeout 20"
fi

echo "== 3. WEBIF - haslo =="
if [ -f "$CONF" ]; then
  P=$(val "$CONF" httppwd)
  PORT=$(val "$CONF" httpport); PORT="${PORT:-8888}"
  HEX=$(printf '%04X' "$PORT" 2>/dev/null)
  if grep -qi ":$HEX " /proc/net/tcp /proc/net/tcp6 2>/dev/null; then ok "port WebIF $PORT nasluchuje"
  else bad "port WebIF $PORT nie nasluchuje"; fi
  CODE=""
  if command -v python3 >/dev/null 2>&1; then
    CODE=$(python3 - "http://127.0.0.1:$PORT/" <<'PYEOF' 2>/dev/null
import sys, urllib.request, urllib.error
try:
    r = urllib.request.urlopen(sys.argv[1], timeout=6)
    print(r.status if hasattr(r, "status") else r.code)
except urllib.error.HTTPError as e:
    print(e.code)
except Exception:
    print("000")
PYEOF
)
  fi
  if [ -z "$P" ]; then
    case "$CODE" in
      200) ok "WebIF bez hasla - otwarty (swiadoma decyzja wlasciciela, HTTP 200)" ;;
      *)   ok "WebIF bez hasla (swiadoma decyzja wlasciciela)" ;;
    esac
  elif [ ${#P} -lt 8 ]; then
    bad "httppwd ma tylko ${#P} znakow - wyglada na stare/krotkie"
  elif [ "$CODE" = "401" ]; then
    ok "haslo ustawione (${#P} znakow), WebIF wymaga logowania (401)"
  elif [ "$CODE" = "200" ]; then
    bad "haslo jest w configu, ale WebIF odpowiedzial 200 - wymaga restartu OSCama"
  else
    ok "haslo ustawione (${#P} znakow); test HTTP: ${CODE:-pominiety}"
  fi
else bad "brak $CONF"; fi

echo "== 4. BOT Telegram =="
BPID=""
for p in /proc/[0-9]*; do
  if tr '\0' ' ' < "$p/cmdline" 2>/dev/null | grep -q "tg_bot.py"; then BPID="${BPID}${p#/proc/} "; fi
done
if [ -n "$BPID" ]; then ok "proces bota dziala (PID:$BPID)"
else bad "bot nie dziala"; fi
if [ -f "$AUTO" ]; then
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$AUTO" <<'PYEOF'
import re, sys, json, urllib.request
try:
    raw = open(sys.argv[1], encoding='utf-8', errors='replace').read()
except Exception as e:
    print("  [UWAGA] nie moge odczytac %s: %s" % (sys.argv[1], e)); raise SystemExit
m = re.search(r'^\s*TELEGRAM_TOKEN\s*=\s*(.+)$', raw, re.M)
tok = m.group(1).strip().strip('"').strip("'") if m else ''
if not tok:
    print("  [UWAGA] brak TELEGRAM_TOKEN"); raise SystemExit
try:
    r = json.load(urllib.request.urlopen("https://api.telegram.org/bot%s/getMe" % tok, timeout=15))
except Exception as e:
    print("  [UWAGA] getMe nie odpowiedzialo: %s" % e); raise SystemExit
if r.get("ok"):
    print("  [OK]   token wazny, bot @%s" % r["result"].get("username"))
else:
    print("  [UWAGA] Telegram odrzuca token: %s" % r.get("description"))
PYEOF
  else bad "brak python3 - nie sprawdze tokenu"; fi
else bad "brak $AUTO"; fi
BSTART=""
FIRSTP=$(echo $BPID | awk '{print $1}')
if [ -n "$FIRSTP" ] && [ -d "/proc/$FIRSTP" ]; then
  BSTART=$(date -r "/proc/$FIRSTP" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)
fi
[ -z "$BSTART" ] && BSTART="0000-00-00 00:00:00"
E4L=$(grep "HTTP 4\|Unauthorized" /tmp/tg_bot.log 2>/dev/null | awk -v s="$BSTART" '($1" "$2) >= s')
E4=$(echo "$E4L" | grep -c "HTTP 4\|Unauthorized")
if [ "${E4:-0}" -gt 0 ]; then
  bad "bledy HTTP 4xx po starcie obecnego procesu bota ($BSTART): $E4"
  echo "$E4L" | tail -2 | cut -c1-110 | sed 's/^/         /'
else
  ok "brak bledow HTTP 4xx od startu bota ($BSTART)"
fi

E4OLD=$(grep -c "HTTP 4\|Unauthorized" /tmp/tg_bot.log 2>/dev/null)
if [ "${E4OLD:-0}" -gt "${E4:-0}" ]; then
  echo "  [INFO] w calym logu bota jest ${E4OLD} wpisow 4xx, z tego $((E4OLD-E4)) sprzed startu obecnego procesu (historia, m.in. po /revoke)"
fi

echo "== 5. SOFTCSA (obraz) =="
PM=$(val "$CONF" pmt_mode); CW=$(val "$CONF" extended_cw_api); BT=$(val "$CONF" boxtype)
[ "$PM" = "6" ] && ok "pmt_mode = 6" || bad "pmt_mode = ${PM:-brak} (ma byc 6)"
[ "$CW" = "1" ] && ok "extended_cw_api = 1" || bad "extended_cw_api = ${CW:-brak} (ma byc 1)"
[ "$BT" = "dreambox" ] && ok "boxtype = dreambox" || bad "boxtype = ${BT:-brak}"
if grep -q "protocol version = 3" "$LOG" 2>/dev/null; then ok "enigma2 polaczony z OSCamem (protocol version = 3)"
else bad "brak 'protocol version = 3' w biezacym logu (po restarcie dekodera pojawi sie od nowa)"; fi
if grep -q "Can't open device" "$LOG" 2>/dev/null; then
  bad "w logu jest 'Can't open device' ($(grep -c "Can't open device" "$LOG") x)"
else ok "brak bledu 'Can't open device'"; fi

echo ""
echo "== PODSUMOWANIE: OK=$OK  UWAGA=$BAD =="
[ "$BAD" = "0" ] && echo "Wszystko na miejscu."
exit 0
