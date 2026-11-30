#!/bin/sh
# oscam_cfg_test.sh v1.0 (2026-11-30) - bezpieczna zmiana JEDNEGO ustawienia w oscam.conf
#
# Uzycie:
#   oscam_cfg_test.sh types                 -> jakie boxtype zna Twoja binarka (tylko czyta)
#   oscam_cfg_test.sh show                  -> aktualne boxtype / extended_cw_api (tylko czyta)
#   oscam_cfg_test.sh boxtype dreambox      -> kopia, zmiana, restart, weryfikacja, auto-powrot
#   oscam_cfg_test.sh revert                -> powrot do najstarszej kopii
#   oscam_cfg_test.sh list                  -> lista kopii
#
# Zasady: zmienia TYLKO wskazana linie; jesli jej nie ma - konczy bez zmian;
#         jesli OSCam nie wstanie po restarcie - sam przywraca kopie.

CONF="${CONF:-/etc/tuxbox/config/oscam-emu/oscam.conf}"
LOG="${LOG:-/tmp/oscam.log}"
RESTART="${RESTART:-/usr/local/sbin/softcam_restart_safe.sh}"
BIN="${BIN:-/usr/bin/oscam-emu}"
WAIT="${WAIT:-20}"
PIDCMD="${PIDCMD:-pidof oscam oscam-emu oscam-smod}"
STRINGS="${STRINGS:-/tmp/.oscam_strings}"

pid(){ $PIDCMD 2>/dev/null; }
cnt(){ grep -c "$1" "$LOG" 2>/dev/null; }
val(){ grep "^[[:space:]]*$1[[:space:]]*=" "$CONF" 2>/dev/null | tail -1 | sed 's/.*=[[:space:]]*//' | tr -d ' \r'; }

nwords(){
  n=0
  [ -s "$STRINGS" ] || { echo 0; return; }
  for b in auto dreambox dbox2 duolabs dm800 cslink generic hisilicon pc pc_nodmx coolstream; do
    grep -qx "$b" "$STRINGS" 2>/dev/null && n=$((n+1))
  done
  echo "$n"
}

mkstrings(){
  [ -f "$BIN" ] || return 0
  [ "$(nwords)" -ge 3 ] && return 0
  rm -f "$STRINGS"
  python3 - "$BIN" "$STRINGS" <<'PYEOF' 2>/dev/null
import sys, re
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
words = set()
for m in re.finditer(rb'[\x20-\x7e]{2,}', data):
    words.add(m.group(0).decode('latin-1'))
open(dst, 'w', encoding='latin-1').write('\n'.join(sorted(words)))
PYEOF
}

case "$1" in
  strings)
    mkstrings
    echo "== podglad cache $STRINGS =="
    echo "  linii: $(grep -c '' "$STRINGS" 2>/dev/null)"
    grep -x -e generic -e pc -e dreambox -e hisilicon -e auto "$STRINGS" 2>/dev/null | sed 's/^/  trafienie: /'
    exit 0
    ;;
  types)
    mkstrings
    echo "== boxtype znane tej binarce =="
    for b in auto dreambox dbox2 dbox2_old duolabs tripledragon dm800 cslink generic hisilicon pc pc_nodmx azbox enigma2 coolstream; do
      grep -qx "$b" "$STRINGS" 2>/dev/null && echo "  [tak] $b"
    done
    echo "  rozpoznanych nazw: $(nwords) (0-2 = binarka spakowana, lista niewiarygodna)"
    echo "  (lista pliku: $STRINGS)"
    exit 0
    ;;
  show)
    echo "== stan biezacy =="
    echo "  boxtype         : $(val boxtype)"
    echo "  extended_cw_api : $(val extended_cw_api)"
    echo "  pmt_mode        : $(val pmt_mode)"
    echo "  request_mode    : $(val request_mode)"
    echo "  ECM found       : $(cnt 'found (')"
    echo "  blad ca0        : $(cnt "Can't open device")"
    echo "  PID OSCam       : $(pid)"
    exit 0
    ;;
  list)
    echo "== kopie $CONF =="
    for f in $(ls -1t "$CONF".bak.* 2>/dev/null); do
      echo "  $f"
      echo "     boxtype=$(grep "^[[:space:]]*boxtype" "$f" | tail -1 | sed 's/.*=[[:space:]]*//')  cw_api=$(grep "^[[:space:]]*extended_cw_api" "$f" | tail -1 | sed 's/.*=[[:space:]]*//')"
    done
    exit 0
    ;;
  combo)
    shift
    if [ $# -lt 1 ]; then echo "uzycie: $0 combo klucz=wartosc [klucz=wartosc ...]"; exit 1; fi
    for kv in "$@"; do
      k=${kv%%=*}; v=${kv#*=}
      if [ "$k" = "$kv" ]; then echo "BLAD: '$kv' bez znaku '='"; exit 1; fi
      grep -q "^[[:space:]]*$k[[:space:]]*=" "$CONF" || { echo "BLAD: w configu nie ma '$k'"; exit 1; }
    done
    echo "== 1. PRZED ==   ECM: $(cnt 'found (')  ca0: $(cnt "Can't open device")"
    BK="$CONF.bak.$(date +%H%M%S)"
    cp "$CONF" "$BK" || { echo "BLAD: kopia sie nie udala"; exit 1; }
    echo "== 2. kopia: $BK =="
    cp "$CONF" /tmp/oscam.conf.new
    for kv in "$@"; do
      k=${kv%%=*}; v=${kv#*=}
      sed "s/^[[:space:]]*$k[[:space:]]*=.*/$k = $v/" /tmp/oscam.conf.new > /tmp/oscam.conf.new2
      if ! grep -q "^[[:space:]]*$k[[:space:]]*=[[:space:]]*$v[[:space:]]*$" /tmp/oscam.conf.new2; then
        echo "BLAD: podmiana '$k' nie wyszla - nic nie zmieniam"
        rm -f /tmp/oscam.conf.new /tmp/oscam.conf.new2; exit 1
      fi
      mv /tmp/oscam.conf.new2 /tmp/oscam.conf.new
      echo "  $k = $v"
    done
    cp /tmp/oscam.conf.new "$CONF"; rm -f /tmp/oscam.conf.new
    echo "== 3. restart =="
    "$RESTART"; sleep "$WAIT"
    P=$(pid)
    echo "== 4. PID: ${P:-BRAK} =="
    if [ -z "$P" ]; then
      echo "  !!! OSCam nie wstal -> przywracam $BK"
      cp "$BK" "$CONF"; "$RESTART"; sleep 15
      echo "  przywrocono; PID: $(pid)"; exit 1
    fi
    echo "== 5. PO =="
    echo "  ECM found: $(cnt 'found (')"
    echo "  blad ca0 : $(cnt "Can't open device")"
    echo "== 6. ogon logu =="
    tail -6 "$LOG" 2>/dev/null | cut -c1-130
    echo ""
    echo "powrot: $0 revert"
    exit 0
    ;;
  revert)
    B=$(ls -1t "$CONF".bak.* 2>/dev/null | tail -1)
    if [ -z "$B" ]; then echo "BLAD: brak kopii"; exit 1; fi
    echo "przywracam najstarsza kopie: $B"
    cp "$B" "$CONF" || exit 1
    "$RESTART"; sleep 10
    echo "  boxtype=$(val boxtype)  cw_api=$(val extended_cw_api)  PID=$(pid)"
    exit 0
    ;;
esac

NAME="$1"; VAL="$2"
if [ -z "$NAME" ] || [ -z "$VAL" ]; then
  echo "uzycie: $0 {types|show|list|revert} | $0 <klucz> <wartosc> | $0 combo <k=v> [<k=v> ...]"
  exit 1
fi
if [ ! -f "$CONF" ]; then echo "BLAD: brak $CONF"; exit 1; fi
if ! grep -q "^[[:space:]]*$NAME[[:space:]]*=" "$CONF"; then
  echo "BLAD: w $CONF nie ma ustawienia '$NAME' - nie zgaduje"
  exit 1
fi
if [ "$NAME" = "boxtype" ]; then
  mkstrings
  if [ "$(nwords)" -ge 3 ]; then
    if ! grep -qx "$VAL" "$STRINGS"; then
      if [ "${FORCE:-0}" = "1" ]; then
        echo "UWAGA: '$VAL' nie ma na liscie napisow, ale FORCE=1 -> zmieniam (auto-powrot w razie problemu)"
      else
        echo "BLAD: binarka $BIN nie zna boxtype='$VAL' - nie zmieniam"
        echo "      sprawdz liste: $0 types        wymus: FORCE=1 $0 boxtype $VAL"
        exit 1
      fi
    fi
  else
    echo "UWAGA: z $BIN wyciagnalem tylko $(nwords) rozpoznawalnych nazw boxtype (binarka spakowana?)"
    echo "       nie sprawdzam wartosci - zmieniam z auto-powrotem"
  fi
fi

echo "== 1. PRZED =="
echo "  $NAME = $(val $NAME)   (ECM: $(cnt 'found (') , ca0: $(cnt "Can't open device"))"

BK="$CONF.bak.$(date +%H%M%S)"
cp "$CONF" "$BK" || { echo "BLAD: kopia sie nie udala"; exit 1; }
echo "== 2. kopia: $BK =="

echo "== 3. zmiana $NAME -> $VAL =="
sed "s/^[[:space:]]*$NAME[[:space:]]*=.*/$NAME = $VAL/" "$CONF" > /tmp/oscam.conf.new 2>/dev/null
if ! grep -q "^[[:space:]]*$NAME[[:space:]]*=[[:space:]]*$VAL[[:space:]]*$" /tmp/oscam.conf.new; then
  echo "BLAD: podmiana nie wyszla - przywracam kopie"
  cp "$BK" "$CONF"; exit 1
fi
cp /tmp/oscam.conf.new "$CONF"
echo "  teraz: $(val $NAME)"

echo "== 4. restart =="
"$RESTART"
sleep "$WAIT"

P=$(pid)
echo "== 5. PID po restarcie: ${P:-BRAK} =="
if [ -z "$P" ]; then
  echo "  !!! OSCam nie wstal -> przywracam $BK"
  cp "$BK" "$CONF"; "$RESTART"; sleep 15
  echo "  przywrocono; PID: $(pid)"
  exit 1
fi

echo "== 6. PO =="
echo "  $NAME = $(val $NAME)"
echo "  ECM found: $(cnt 'found (')   (przed: patrz punkt 1)"
echo "  blad ca0 : $(cnt "Can't open device")"
echo "== 7. ogon logu =="
tail -6 "$LOG" 2>/dev/null | cut -c1-130
echo ""
echo "powrot: $0 revert      podglad: $0 show"
