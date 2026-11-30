#!/bin/sh
# try_cw_api.sh v1.0 (2026-11-30) - test extended_cw_api dla HiSilicon, z auto-powrotem
# Uzycie:  try_cw_api.sh          -> kopia, zmiana na 2, restart, weryfikacja, auto-powrot gdy OSCam nie wstanie
#          try_cw_api.sh revert   -> przywrocenie najnowszej kopii i restart
#          try_cw_api.sh show     -> tylko pokaz aktualne ustawienia (nic nie zmienia)
#          try_cw_api.sh list     -> lista kopii i jakie maja wartosci
#
# Wszystko konfigurowalne przez zmienne srodowiskowe (do testow):
#   CONF, LOG, RESTART, VALUE, WAIT

CONF="${CONF:-/etc/tuxbox/config/oscam-emu/oscam.conf}"
LOG="${LOG:-/tmp/oscam.log}"
RESTART="${RESTART:-/usr/local/sbin/softcam_restart_safe.sh}"
VALUE="${VALUE:-2}"
WAIT="${WAIT:-20}"
PIDCMD="${PIDCMD:-pidof oscam oscam-emu oscam-smod}"

pid(){ $PIDCMD 2>/dev/null; }
cnt(){ grep -c "$1" "$LOG" 2>/dev/null; }

show_state(){
  echo "  plik: $CONF"
  grep -n "boxtype\|extended_cw_api" "$CONF" 2>/dev/null | sed 's/^/    /'
  echo "  ECM found   : $(cnt 'found (')"
  echo "  blad ca0    : $(cnt "Can't open device")"
  echo "  PID OSCam   : $(pid)"
}

case "$1" in
  show)
    echo "== stan biezacy =="
    show_state
    exit 0
    ;;
  list)
    echo "== kopie $CONF =="
    for f in $(ls -1t "$CONF".bak.* 2>/dev/null); do
      echo "  $f   ->  $(grep "^[[:space:]]*extended_cw_api" "$f" | tr -s ' ')"
    done
    exit 0
    ;;
  revert)
    B=$(ls -1t "$CONF".bak.* 2>/dev/null | tail -1)
    if [ -z "$B" ]; then
      echo "BLAD: brak kopii $CONF.bak.* - nic nie przywracam"
      exit 1
    fi
    echo "przywracam NAJSTARSZA kopie (stan pierwotny): $B"
    cp "$B" "$CONF" || exit 1
    "$RESTART"
    sleep 10
    echo "  po przywroceniu: $(grep "^[[:space:]]*extended_cw_api" "$CONF" | tr -s ' ')"
    echo "  PID: $(pid)"
    exit 0
    ;;
esac

if [ ! -f "$CONF" ]; then echo "BLAD: brak $CONF"; exit 1; fi
if ! grep -q "^[[:space:]]*extended_cw_api" "$CONF"; then
  echo "BLAD: w $CONF nie ma linii extended_cw_api - nie zgaduje, koncze"
  exit 1
fi

echo "== 1. stan PRZED =="
show_state

echo "== 2. kopia zapasowa =="
BK="$CONF.bak.$(date +%H%M%S)"
cp "$CONF" "$BK" || { echo "BLAD: nie moge zrobic kopii"; exit 1; }
echo "  $BK"

echo "== 3. zmiana extended_cw_api -> $VALUE =="
sed "s/^[[:space:]]*extended_cw_api[[:space:]]*=.*/extended_cw_api                 = $VALUE/" "$CONF" > /tmp/oscam.conf.new 2>/dev/null
if ! grep -q "^[[:space:]]*extended_cw_api[[:space:]]*=[[:space:]]*$VALUE" /tmp/oscam.conf.new; then
  echo "BLAD: podmiana sie nie udala - przywracam kopie i koncze"
  cp "$BK" "$CONF"
  exit 1
fi
grep -n "extended_cw_api" /tmp/oscam.conf.new | sed 's/^/  nowy plik: /'
cp /tmp/oscam.conf.new "$CONF"

echo "== 4. restart softcamu =="
"$RESTART"
sleep "$WAIT"

P=$(pid)
echo "== 5. czy OSCam wstal =="
echo "  PID: ${P:-BRAK}"

if [ -z "$P" ]; then
  echo "  !!! OSCam NIE wstal - automatyczny powrot do kopii"
  cp "$BK" "$CONF"
  "$RESTART"
  sleep 15
  echo "  przywrocono z: $BK"
  echo "  PID po przywroceniu: $(pid)"
  exit 1
fi

echo "== 6. stan PO =="
show_state
echo "== 7. ogon logu =="
tail -6 "$LOG" 2>/dev/null | cut -c1-130

echo ""
echo "JAK CZYTAC:"
echo "  - 'blad ca0' stoi w miejscu, a ECM found rosnie  -> rozszerzone API dziala"
echo "  - 'blad ca0' rosnie dalej przy kazdym ECM        -> trzeba zmienic boxtype"
echo "  - obraz nadal czarny                             -> powrot:  $0 revert"
echo "  kopia: $BK"
