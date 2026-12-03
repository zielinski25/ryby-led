#!/bin/sh
# zmien_konto.sh v1.0 (2026-11-30) - zmiana konta readera (przy oddawaniu dekodera koledze)
#
# Uzycie:
#   zmien_konto.sh show                 -> pokazuje obecne konto (haslo zamaskowane)
#   zmien_konto.sh set                  -> pyta o dane i podmienia je w oscam.server
#   zmien_konto.sh set <label>          -> to samo, ale dla readera o podanym label
#
# Dane wpisujesz TYLKO na konsoli dekodera - skrypt nigdy ich nie wypisuje
# (poza maskowanym podgladem) i nie zapisuje nigdzie poza oscam.server.
# Przed zmiana: kopia .bak.HHMMSS. Po zmianie: restart softcamu + kontrola PID.
# Jesli OSCam nie wstanie - automatyczny powrot do kopii.

SRV="${SRV:-/etc/tuxbox/config/oscam-emu/oscam.server}"
RESTART="${RESTART:-/usr/local/sbin/softcam_restart_safe.sh}"
WAIT="${WAIT:-15}"
PIDCMD="${PIDCMD:-pidof oscam oscam-emu oscam-smod}"
MODE="${1:-show}"
WANT="${2:-}"

pid(){ $PIDCMD 2>/dev/null; }
have_tty(){ { true >/dev/tty; } 2>/dev/null; }
ask(){ printf "%s" "$1" >&2; if have_tty; then read -r A < /dev/tty; else read -r A; fi; printf '%s' "$A"; }
askpass(){ printf "%s" "$1" >&2; if have_tty; then stty -echo < /dev/tty 2>/dev/null; read -r A < /dev/tty; stty echo < /dev/tty 2>/dev/null; else read -r A; fi; printf '%s' "$A"; }
mask(){ if [ -z "$1" ]; then echo "(brak)"; else echo "****** (${#1} znakow)"; fi; }

# wypisz sekcje [reader] z zamaskowanym haslem
show(){
  [ -f "$SRV" ] || { echo "BLAD: brak $SRV"; exit 1; }
  awk '
    /^[[:space:]]*\[/ { sec = $0 }
    sec ~ /\[reader\]/ {
      if ($0 ~ /^[[:space:]]*(label|protocol|device|user|password|cccversion|ccckeepalive|group|caid)[[:space:]]*=/) {
        line = $0
        if (line ~ /^[[:space:]]*password[[:space:]]*=/) {
          sub(/=.*/, "= ****** (ukryte)", line)
        }
        print "  " line
      }
    }
  ' "$SRV"
}
label_of(){ grep "^[[:space:]]*label[[:space:]]*=" "$SRV" 2>/dev/null | head -1 | sed 's/.*=[[:space:]]*//' | tr -d ' \r'; }

case "$MODE" in
  show)
    echo "== reader w $SRV =="
    show
    echo ""
    echo "  PID OSCama: $(pid)"
    ;;
  set)
    [ -f "$SRV" ] || { echo "BLAD: brak $SRV"; exit 1; }
    echo "== obecne konto =="
    show
    LBL="$WANT"
    if [ -z "$LBL" ]; then
      LBL=$(label_of)
      IN=$(ask "
Nazwa readera (label) [$LBL]: ")
      [ -n "$IN" ] && LBL="$IN"
    fi
    [ -n "$LBL" ] || { echo "BLAD: nie znam label readera - podaj: $0 set <label>"; exit 1; }

    HOST=$(ask "Serwer (host lub host,port) [bez zmian]: ")
    USR=$(ask "Uzytkownik: ")
    PWD_=$(askpass "Haslo (nie bedzie pokazane): ")
    echo ""
    [ -n "$USR" ] && [ -n "$PWD_" ] || { echo "BLAD: uzytkownik i haslo sa wymagane - nic nie zmieniam"; exit 1; }

    BK="$SRV.bak.$(date +%H%M%S)"
    cp "$SRV" "$BK" || { echo "BLAD: nie udalo sie zrobic kopii"; exit 1; }
    echo "kopia: $BK"

    awk -v lbl="$LBL" -v host="$HOST" -v usr="$USR" -v pw="$PWD_" '
      function flush() {
        if (inlbl) {
          if (host != "" && have_device == 0) print "device                        = " host
          if (have_user == 0)  print "user                          = " usr
          print "password                      = " pw
        }
      }
      BEGIN { sec=""; inlbl=0 }
      /^[[:space:]]*\[/ { sec=$0; inlbl=0; have_device=0; have_user=0 }
      sec ~ /\[reader\]/ && $0 ~ /^[[:space:]]*label[[:space:]]*=/ {
        v=$0; sub(/.*=[[:space:]]*/,"",v); gsub(/[ \r]/,"",v)
        inlbl = (v == lbl)
      }
      {
        if (!inlbl) { print; next }
        if ($0 ~ /^[[:space:]]*device[[:space:]]*=/) {
          have_device=1
          if (host != "") { print "device                        = " host } else { print }
          next
        }
        if ($0 ~ /^[[:space:]]*user[[:space:]]*=/) {
          have_user=1; print "user                          = " usr; next
        }
        if ($0 ~ /^[[:space:]]*password[[:space:]]*=/) {
          print "password                      = " pw; next
        }
        print
      }
    ' "$SRV" > /tmp/oscam.server.new

    if ! grep -q "^[[:space:]]*password[[:space:]]*=[[:space:]]*$PWD_[[:space:]]*$" /tmp/oscam.server.new; then
      echo "BLAD: nie udalo sie podmienic hasla - nic nie zmieniam"; rm -f /tmp/oscam.server.new; exit 1
    fi
    cp /tmp/oscam.server.new "$SRV"; rm -f /tmp/oscam.server.new
    chmod 640 "$SRV" 2>/dev/null
    echo "zapisane w $SRV"

    echo "restart softcamu..."
    "$RESTART"
    sleep "$WAIT"
    P=$(pid)
    if [ -z "$P" ]; then
      echo "!!! OSCam nie wstal -> przywracam kopie"
      cp "$BK" "$SRV"; "$RESTART"; sleep 15
      echo "przywrocono; PID: $(pid)"
      exit 1
    fi
    echo "OSCam PID: $P"
    echo ""
    echo "== konto po zmianie =="
    show
    echo ""
    echo "  Sprawdz obraz na kanale kodowanym. Powrot: cp $BK $SRV && $RESTART"
    ;;
  *)
    echo "uzycie: $0 show | $0 set [label]"
    exit 1
    ;;
esac
