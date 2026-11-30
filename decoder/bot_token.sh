#!/bin/sh
# bot_token.sh v1.0 (2026-11-30) - rotacja tokenu bota Telegram po /revoke w BotFather
#
# Uzycie (token wpisz TYLKO w konsoli, nigdy w czacie):
#   bot_token.sh 123456789:AAE...nowy_token
#
# Kolejnosc:
#   1. w Telegramie: @BotFather -> /revoke -> wybierz bota -> dostajesz NOWY token
#   2. na dekoderze: bot_token.sh <nowy_token>
#
# Skrypt: sprawdza token przez getMe (zanim cokolwiek zmieni), robi kopie
# /etc/oscam_auto.conf, podmienia TELEGRAM_TOKEN, ubija stara instancje bota,
# uruchamia nowa (przez cron albo recznie) i weryfikuje, ze bot odpowiada.

CONF="${CONF:-/etc/oscam_auto.conf}"
BIN="${BIN:-/usr/local/sbin/tg_bot.py}"
WAITMAX="${WAITMAX:-75}"
NEW="$1"

if [ -z "$NEW" ]; then
  echo "uzycie: $0 <nowy_token_z_BotFather>"
  exit 1
fi
case "$NEW" in
  *" "*) echo "BLAD: token nie moze zawierac spacji"; exit 1 ;;
esac
if ! printf '%s' "$NEW" | grep -Eq '^[0-9]{6,12}:[A-Za-z0-9_-]{30,}$'; then
  echo "BLAD: to nie wyglada na token bota (format: 123456789:AA...) - nie zmieniam nic"
  exit 1
fi
if [ ! -f "$CONF" ]; then echo "BLAD: brak $CONF"; exit 1; fi
if ! grep -q "^[[:space:]]*TELEGRAM_TOKEN[[:space:]]*=" "$CONF"; then
  echo "BLAD: w $CONF nie ma TELEGRAM_TOKEN"
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then echo "BLAD: brak python3"; exit 1; fi

echo "1. sprawdzam nowy token (getMe)..."
if ! python3 - "$NEW" <<'PYEOF'
import json, sys, urllib.request
tok = sys.argv[1]
try:
    r = json.load(urllib.request.urlopen("https://api.telegram.org/bot%s/getMe" % tok, timeout=15))
except Exception as e:
    print("   BLAD sieci: %s" % e); sys.exit(1)
if not r.get("ok"):
    print("   BLAD: Telegram odrzucil token: %s" % r.get("description")); sys.exit(1)
u = r["result"]
print("   OK: bot @%s (id %s)" % (u.get("username"), u.get("id")))
sys.exit(0)
PYEOF
then
  echo "   -> przerywam, nic nie zmieniono"
  exit 1
fi

BK="$CONF.bak.$(date +%H%M%S)"
cp "$CONF" "$BK" || { echo "BLAD: nie udalo sie zrobic kopii"; exit 1; }
echo "2. kopia: $BK"

sed "s|^[[:space:]]*TELEGRAM_TOKEN[[:space:]]*=.*|TELEGRAM_TOKEN = $NEW|" "$CONF" > /tmp/oscam_auto.new 2>/dev/null
if ! grep -q "^[[:space:]]*TELEGRAM_TOKEN[[:space:]]*=[[:space:]]*$NEW[[:space:]]*$" /tmp/oscam_auto.new; then
  echo "BLAD: podmiana tokenu nie wyszla - przywracam kopie"; cp "$BK" "$CONF"; rm -f /tmp/oscam_auto.new; exit 1
fi
cp /tmp/oscam_auto.new "$CONF"; rm -f /tmp/oscam_auto.new
chmod 600 "$CONF" 2>/dev/null
echo "3. token zapisany w $CONF"

echo "4. zatrzymuje stara instancje bota..."
pkill -f "tg_bot.py" 2>/dev/null
sleep 2
rm -f /tmp/tg_bot.lock 2>/dev/null

running(){
  for p in /proc/[0-9]*; do
    tr '\0' ' ' < "$p/cmdline" 2>/dev/null | grep -q "tg_bot.py" && { echo 1; return 0; }
  done
  echo 0
}

USE_CRON=0
if command -v crontab >/dev/null 2>&1; then
  crontab -l 2>/dev/null | grep -q "tg_bot.py" && USE_CRON=1
fi

if [ "$USE_CRON" = "1" ]; then
  echo "5. bot jest pod cronem - czekam, az sam wstanie (do ${WAITMAX}s)..."
  i=0
  while [ "$i" -lt "$WAITMAX" ]; do
    [ "$(running)" = "1" ] && break
    sleep 3; i=$((i+3))
  done
else
  echo "5. brak wpisu w cronie - uruchamiam recznie..."
  nohup python3 "$BIN" >/dev/null 2>&1 &
  sleep 4
fi

if [ "$(running)" = "1" ]; then
  echo "   bot dziala (nowy token)"
else
  echo "   !!! bot nie wstal - sprawdz recznie: python3 $BIN --selftest"
fi

echo "6. weryfikacja przez Telegram..."
python3 - "$NEW" <<'PYEOF'
import json, sys, urllib.request
tok = sys.argv[1]
try:
    r = json.load(urllib.request.urlopen("https://api.telegram.org/bot%s/getMe" % tok, timeout=15))
    u = r.get("result", {})
    print("   bot: @%s" % u.get("username"))
except Exception as e:
    print("   BLAD: %s" % e)
PYEOF

echo "7. ogon logu bota:"
tail -4 /tmp/tg_bot.log 2>/dev/null | cut -c1-120
echo ""
echo "Gotowe. Stary token jest martwy po /revoke; nowy dziala."
echo "Powrot: cp $BK $CONF && pkill -f tg_bot.py   (i restart bota)"
