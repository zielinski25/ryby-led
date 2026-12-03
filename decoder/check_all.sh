#!/bin/sh
# check_all.sh v1.2 (2026-11-29) - jeden przebieg kontrolny dla Zgemma H8.2H
# Uruchomienie: check_all.sh            (albo z Telegrama:  ! check_all.sh)
# Nic nie zmienia: tylko czyta /proc, logi, konfig i pyta OSCam WebIF.

TELEGRAM_OFF="${TELEGRAM_OFF:-/etc/ryby_no_telegram}"
GW=192.168.100.1
LOG=/tmp/oscam.log
SUP=/tmp/oscam_supervisor.log
CONF=/etc/oscam_auto.conf
BIN=/usr/local/sbin
OK=0; WARN=0; ERR=0

ok(){ echo "  [OK]    $*"; OK=$((OK+1)); }
uw(){ echo "  [UWAGA] $*"; WARN=$((WARN+1)); }
bl(){ echo "  [BLAD]  $*"; ERR=$((ERR+1)); }
sec(){ echo ""; echo "== $* =="; }
line(){ echo "  $*"; }

# ---------- SYSTEM ----------
sec "SYSTEM"
echo "  $(date '+%Y-%m-%d %H:%M:%S')"
echo "  $(uptime)"
UP=$(cut -d. -f1 /proc/uptime 2>/dev/null)
if [ -n "$UP" ]; then
  line "uptime: $((UP/86400))d $(((UP%86400)/3600))h $(((UP%3600)/60))m"
fi
line "load:   $(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)"
awk 'BEGIN{t=0;a=0}
     /^MemTotal:/{t=$2}
     /^MemAvailable:/{a=$2}
     /^MemFree:/{if(!a)f=$2}
     END{if(t>0){u=(a>0)?a:f; printf "  pamiec: %d MB wolne z %d MB (%.0f%% zajete)\n", u/1024, t/1024, (t-u)*100/t}}' /proc/meminfo 2>/dev/null
DFR=$(df -k / 2>/dev/null | awk 'NR==2{print $5}' | tr -d '%')
DFT=$(df -k /tmp 2>/dev/null | awk 'NR==2{printf "%d",$4/1024}')
[ -n "$DFR" ] && line "dysk /: zajete ${DFR}%   |   /tmp wolne ${DFT:-?} MB"
if [ -n "$DFR" ] && [ "$DFR" -lt 90 ]; then ok "dysk / zajety ${DFR}%"; else uw "dysk / zajety ${DFR:-?}%"; fi
if [ -n "$DFT" ] && [ "$DFT" -gt 20 ]; then ok "/tmp wolne ${DFT} MB"; else uw "/tmp wolne ${DFT:-?} MB"; fi
DR=0; DT=0
for f in /proc/[0-9]*/stat; do
  S=$(awk '{print $3}' "$f" 2>/dev/null)
  [ "$S" = "D" ] && DR=$((DR+1))
  DT=$((DT+1))
done
line "procesy: $DT, w stanie D (czekanie na I/O): $DR  <- load ~8 to te watki jadra, nie awaria"
CPUID=$(top -bn1 2>/dev/null | awk '/%Cpu/{for(i=1;i<=NF;i++) if($i=="id"){print $(i-1)"%"; exit}}')
[ -n "$CPUID" ] && line "cpu: $CPUID (bezczynny)"

# ---------- SIEC ----------
sec "SIEC"
OP=$(cat /sys/class/net/eth0/operstate 2>/dev/null)
[ "$OP" = "up" ] && ok "link eth0 up" || uw "link eth0: ${OP:-brak}"
IP=$(ip -4 addr show eth0 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -1)
line "ip eth0: ${IP:-brak}"
if ping -c2 -W2 "$GW" >/dev/null 2>&1; then ok "brama $GW odpowiada"; else bl "brama $GW NIE odpowiada"; fi
if ping -c2 -W3 8.8.8.8 >/dev/null 2>&1; then ok "internet (8.8.8.8) dziala"; else bl "BRAK internetu"; fi
if ping -c1 -W3 api.telegram.org >/dev/null 2>&1; then ok "DNS + trasa do api.telegram.org"; else uw "DNS nie rozwiazuje api.telegram.org"; fi
EST=$(awk 'NR>1 && $4=="01"{split($3,a,":"); if(a[2]=="01BB") n++} END{print n+0}' /proc/net/tcp 2>/dev/null)
if [ "$EST" -gt 0 ]; then ok "polaczenia HTTPS (443): $EST"; else uw "brak polaczen HTTPS (bot moze nie miec lacznosci)"; fi

# ---------- PORTY ----------
sec "PORTY"
LT=$( { awk 'NR>1 && $4=="0A"{split($2,a,":"); print a[2]}' /proc/net/tcp  2>/dev/null
        awk 'NR>1 && $4=="0A"{split($2,a,":"); print a[2]}' /proc/net/tcp6 2>/dev/null; } | sort -u | tr '\n' ' ')
line "nasluchuje (hex, IPv4+IPv6): ${LT:-brak}"
case " $LT " in *" 1F90 "*) ok "8080 panel WWW nasluchuje" ;; *) uw "8080 panel NIE nasluchuje" ;; esac
case " $LT " in *" 22B8 "*) ok "8888 OSCam WebIF nasluchuje" ;; *) uw "8888 WebIF NIE nasluchuje" ;; esac
case " $LT " in *" 223D "*) bl "8765 ZMARTWYCHWSTAL - powinien byc martwy" ;; *) ok "8765 martwy (tak ma byc)" ;; esac
case " $LT " in *" 1FA3 "*) bl "8099 nasluchuje - stary raport_www (zombie), ubic" ;; *) ok "8099 martwy (tak ma byc)" ;; esac

# ---------- PROCESY ----------
sec "PROCESY (przez /proc, bo BusyBox ps obcina CMD)"
MON=""; SUPP=""; BOT=""; WWW=""; CD=""
for f in /proc/[0-9]*/cmdline; do
  C=$(tr '\0' ' ' < "$f" 2>/dev/null)
  P=${f#/proc/}; P=${P%/cmdline}
  case "$C" in
    *oscam_monitor.py*)    MON="$MON $P" ;;
    *collect_deploy*)      CD="$CD $P" ;;
    *oscam_supervisor.sh*) SUPP="$SUPP $P" ;;
    *tg_bot.py*)           BOT="$BOT $P" ;;
    *http.server*)
      PRT=$(echo "$C" | awk '{for(i=1;i<=NF;i++) if($i=="http.server") print $(i+1)}')
      WWW="$WWW $P:$PRT" ;;
  esac
done
[ -n "$MON" ] && ok "monitor OSCam dziala (PID$MON)" || bl "monitor OSCam NIE dziala"
SEC_CRON=$(crontab -l 2>/dev/null | grep -c "oscam_supervisor.sh check")
if [ -n "$SUPP" ]; then
  ok "supervisor dziala jako demon (PID$SUPP)"
elif [ "${SEC_CRON:-0}" -gt 0 ]; then
  ok "supervisor: tryb cron (check co 5 min, wpis w cronie jest)"
else
  uw "supervisor: brak procesu i brak wpisu w cronie"
fi
[ -n "$CD" ] && ok "collect_deploy dziala (PID$CD)" || uw "collect_deploy nie dziala"
WN=$(echo $WWW | wc -w)
if [ "$WN" = "1" ]; then
  case "$WWW" in *:8080) ok "serwer WWW panelu dziala (PID$WWW)" ;; *) uw "serwer WWW na innym porcie (PID$WWW)" ;; esac
elif [ "$WN" = "0" ]; then uw "serwer WWW panelu nie dziala"
else uw "$WN serwery WWW: PID$WWW (powinien byc jeden, na 8080)"; fi
BN=$(echo $BOT | wc -w)
if [ "$BN" = "1" ]; then ok "bot Telegram: 1 instancja (PID$BOT)"
elif [ "$BN" = "0" ]; then bl "bot Telegram NIE dziala"
else uw "bot Telegram: $BN instancje (PID$BOT) - powinna byc jedna"; fi
OOM=$(awk '/^oom_kill /{print $2}' /proc/vmstat 2>/dev/null)
[ "${OOM:-0}" = "0" ] && ok "OOM killer nie zadzialal" || uw "OOM killer zabil proces $OOM razy (brak swapu!)"

# ---------- OSCAM ----------
sec "OSCAM"
OSPID=$(pidof oscam oscam-emu oscam-smod 2>/dev/null)
[ -n "$OSPID" ] && ok "OSCam dziala (PID $OSPID)" || bl "OSCam NIE dziala"
if wget -qO- -T 3 http://127.0.0.1:8888/ >/dev/null 2>&1; then ok "WebIF 8888 odpowiada"; else uw "WebIF 8888 nie odpowiada"; fi
ECMV=$(grep "(ecm)" "$LOG" 2>/dev/null | sed -n 's/.*found (\([0-9]*\) ms.*/\1/p' | tail -20)
if [ -n "$ECMV" ]; then
  echo "$ECMV" | sort -n | awk 'NF{a[++n]=$1} END{printf "  ECM (ostatnie %d): min=%s med=%s max=%s ms\n", n, a[1], a[int((n+1)/2)], a[n]}'
  MED=$(echo "$ECMV" | sort -n | awk 'NF{a[++n]=$1} END{if(n) print a[int((n+1)/2)]}')
  MX=$(echo "$ECMV" | sort -n | awk 'NF{a[++n]=$1} END{if(n) print a[n]}')
  [ -n "$MED" ] && [ "$MED" -lt 1000 ] && ok "mediana ECM ${MED} ms" || uw "mediana ECM ${MED:-?} ms"
  [ -n "$MX" ] && [ "$MX" -lt 2000 ] && ok "najgorszy ECM ${MX} ms" || uw "skok ECM ${MX} ms (pojedynczy?)"
  line "ostatni ECM: $(grep "(ecm)" "$LOG" 2>/dev/null | tail -1 | awk '{print $2}')"
else
  uw "brak probek ECM w $LOG"
fi
DAY=$(date +%Y-%m-%d)
TO=$(grep "^$DAY" "$LOG" 2>/dev/null | grep -ci "timeout")
[ "${TO:-0}" = "0" ] && ok "timeouty ECM dzis: 0" || uw "timeouty ECM dzis: $TO"
RS=$(cat "$SUP" "$SUP".bak.* 2>/dev/null | grep -c "Restart softcamu")
RD=$(cat "$SUP" "$SUP".bak.* 2>/dev/null | grep "Restart softcamu" | grep -c "$DAY")
GR=$(cat "$SUP" "$SUP".bak.* 2>/dev/null | grep -c "siec padnieta")
line "restarty softcamu: dzis=${RD:-0} calosc=${RS:-0}  |  cykli z padnieta siecia: ${GR:-0}"
[ "${RD:-0}" = "0" ] && ok "0 restartow softcamu dzis" || uw "restarty softcamu dzis: $RD"

# ---------- BOT ----------
sec "BOT TELEGRAM"
if [ -f "$TELEGRAM_OFF" ]; then
  line "telegram wylaczony na tym dekoderze ($TELEGRAM_OFF) - pomijam kontrole"
else
  if [ -f "$BIN/tg_bot.py" ]; then
    BZ=$(cat "$BIN/tg_bot.py" | wc -c)
    line "plik: $BZ B, naglowek: $(sed -n '2p' "$BIN/tg_bot.py" | cut -c1-40)"
    [ "$BZ" = "16885" ] && ok "rozmiar bota zgodny z v2.0 (16885)" || uw "rozmiar bota $BZ B (v2.0 to 16885)"
  else
    bl "brak $BIN/tg_bot.py"
  fi
  [ -f /tmp/tg_bot.lock ] && line "lock: $(cat /tmp/tg_bot.lock 2>/dev/null) ($(wc -c < /tmp/tg_bot.lock) B)"
  ST=$(python3 "$BIN/tg_bot.py" --selftest 2>&1 | head -2)
  case "$ST" in
    *"BOT OK"*) ok "token + API: $(echo "$ST" | head -1)" ;;
    *) uw "selftest: $(echo "$ST" | head -1)" ;;
  esac
  ERRB=$(grep -c "HTTP 4\|petla:" /tmp/tg_bot.log 2>/dev/null)
  DUP=$(grep -c "Inna kopia" /tmp/tg_bot.log 2>/dev/null); DNS=$(grep -c "ERR getUpdates" /tmp/tg_bot.log 2>/dev/null)
  line "log bota: $((DUP)) wpisow 'inna kopia' (cron co 5 min), $((DNS)) bledow DNS (standby)"
  [ "${ERRB:-0}" = "0" ] && ok "log bota bez bledow HTTP" || uw "bledy w logu bota: $ERRB"
  line "ostatnie polecenie z Telegrama:"
  tail -2 /tmp/tg_sh.log 2>/dev/null | sed 's/^/    /'
  if [ -f /tmp/tg_sh.log ]; then :; else line "    (brak /tmp/tg_sh.log - jeszcze nikt nie uzywal konsoli)"; fi

  # ---------- LOGI ----------
fi

sec "LOGI"
for f in /tmp/oscam.log "$SUP" /tmp/wake_guard.log /tmp/power_events.log /tmp/link_events.log /tmp/tg_bot.log /tmp/tg_sh.log; do
  if [ -f "$f" ]; then
    line "$(ls -l "$f" 2>/dev/null | awk '{printf "%10s B  %s", $5, $9}')  ($(grep -c "" "$f" 2>/dev/null) linii)"
  else
    line "brak: $f"
  fi
done
line "ogon wake_guard:"
tail -3 /tmp/wake_guard.log 2>/dev/null | sed 's/^/    /'
line "ostatni START supervisora:"
grep "START v" "$SUP" 2>/dev/null | tail -1 | sed 's/^/    /'
line "ostatni START monitora:"
if [ -f /tmp/oscam_monitor.log ]; then
  grep "START v" /tmp/oscam_monitor.log 2>/dev/null | tail -1 | sed 's/^/    /'
else
  line "    (log monitora nie w /tmp/oscam_monitor.log)"
fi

# ---------- PLIKI I KONFIG ----------
sec "PLIKI"
PS=$(cat "$BIN/panel.sh" 2>/dev/null | wc -c)
[ "$PS" = "16532" ] && ok "panel.sh v2.4 ($PS B)" || uw "panel.sh: ${PS:-brak} B (v2.4 to 16532)"
for f in oscam_monitor.py oscam_supervisor.sh wake_guard.sh net_watchdog.sh softcam_restart_safe.sh panel.sh tg_bot.py; do
  [ -f "$BIN/$f" ] && line "$(printf '%-26s' "$f") $(wc -c < "$BIN/$f") B  $(ls -l "$BIN/$f" | awk '{print $6, $7, $8}')"
done
NB=$(ls "$BIN"/*.bak.* 2>/dev/null | wc -l)
line "kopii .bak w $BIN: $NB"
LB=$(ls -l /tmp/oscam_supervisor.log.bak.* 2>/dev/null | awk '{printf "%s B %s; ", $5, $9}')
[ -n "$LB" ] && line "kopie logu supervisora: $LB"

sec "KONFIG (bez sekretow)"
if [ -f "$CONF" ]; then
  grep -e "^[[:space:]]*NOTIFY_" -e "^[[:space:]]*AUTOCONF_" -e "^[[:space:]]*ECM_" -e "^[[:space:]]*HEAL_" "$CONF" 2>/dev/null | sed 's/^/  /'
  grep -q "^[[:space:]]*TELEGRAM_TOKEN" "$CONF" && ok "token bota jest w konfigu" || uw "brak TELEGRAM_TOKEN w konfigu"
else
  uw "brak $CONF"
fi

sec "CRON"
crontab -l 2>/dev/null | grep -v '^#' | grep . | sed 's/^/  /'

# ---------- PODSUMOWANIE ----------
TOT=$((OK+WARN+ERR))
if [ "$TOT" -gt 0 ]; then HEALTH=$(( OK*100/TOT )); else HEALTH=0; fi
echo ""
echo "==================================================="
echo " WYNIK: $OK OK, $WARN uwag, $ERR bledow  (zdrowie ${HEALTH}%)"
if [ "$ERR" -gt 0 ]; then
  echo " WERDYKT: JEST PROBLEM - patrz [BLAD] wyzej"
elif [ "$WARN" -gt 0 ]; then
  echo " WERDYKT: Warto zajrzec - patrz [UWAGA] wyzej"
else
  echo " WERDYKT: WSZYSTKO DZIALA"
fi
echo "==================================================="
date
