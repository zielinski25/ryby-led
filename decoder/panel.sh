#!/bin/sh
# panel.sh v2.5 (2026-11-30) - graficzny panel: pierscien, kafelki, wykres ECM, os czasu
# v2.5: liczniki restartow/guardu czytane takze z archiwalnych logow ($SUP.bak.*)
DIR=/tmp/panel; VER=/tmp/.verdict; TXT=/tmp/.body; SHORT=/tmp/.short
GW=192.168.100.1; LOG=/tmp/oscam.log; SUP=/tmp/oscam_supervisor.log
mkdir -p "$DIR"; : > "$VER"; : > "$TXT"; : > "$SHORT"
NOW=$(date '+%Y-%m-%d %H:%M:%S'); HM=$(date '+%H:%M'); DAY=$(date +%Y-%m-%d)
v(){ echo "$1|$2" >> "$VER"; }
hdr(){ { echo ""; echo "----- $* -----"; } >> "$TXT"; }

# ---------- 1. ZBIERANIE DANYCH ----------
OP=$(cat /sys/class/net/eth0/operstate 2>/dev/null)
IPAD=$(ip -4 addr show eth0 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -1)
if ping -c2 -W2 "$GW" >/dev/null 2>&1; then GWOK=1; v OK "brama $GW odpowiada"; else GWOK=0; v BLAD "brama $GW NIE odpowiada"; fi
if ping -c2 -W3 8.8.8.8 >/dev/null 2>&1; then INET=1; v OK "internet dziala"; else INET=0; v BLAD "BRAK internetu"; fi
if [ "$OP" = "up" ]; then v OK "link eth0 up"; else v UWAGA "link eth0 = ${OP:-brak}"; fi
OSPID=$(pidof oscam oscam-emu oscam-smod 2>/dev/null)
[ -z "$OSPID" ] && OSPID=$(ps 2>/dev/null | awk '/[o]scam/ && !/monitor|supervisor|panel|raport/ {print $1; exit}')
if [ -n "$OSPID" ]; then v OK "OSCam dziala (PID $OSPID)"; else v BLAD "OSCam NIE dziala"; fi
if wget -qO- -T 3 http://127.0.0.1:8888/ >/dev/null 2>&1; then v OK "WebIF 8888 odpowiada"; else v UWAGA "WebIF 8888 nie odpowiada"; fi
ECMV=$(grep "(ecm)" "$LOG" 2>/dev/null | sed -n 's/.*found (\([0-9]*\) ms.*/\1/p' | tail -20)
MED=$(echo "$ECMV" | sort -n | awk '{a[NR]=$1} END{if(NR) print a[int((NR+1)/2)]}')
LASTECM=$(grep "(ecm)" "$LOG" 2>/dev/null | tail -1 | awk '{print $2}')
TO=$(grep "^$DAY" "$LOG" 2>/dev/null | grep -ci "timeout")
if [ -n "$MED" ] && [ "$MED" -lt 1000 ]; then MEDS=$(echo "$MED" | awk '{printf "%.2f",$1/1000}' | tr '.' ','); v OK "obraz: odszyfrowuje w ~${MEDS} s"; else MEDS=""; v UWAGA "ECM mediana ${MED:-brak} ms"; fi
if [ "${TO:-0}" = "0" ]; then v OK "timeouty ECM = 0"; else v UWAGA "timeouty ECM = ${TO}"; fi
RST=$(cat "$SUP" "$SUP".bak.* 2>/dev/null | grep -c "Restart softcamu"); RST=${RST:-0}
RSTD=$(cat "$SUP" "$SUP".bak.* 2>/dev/null | grep "Restart softcamu" | grep -c "$DAY"); RSTD=${RSTD:-0}
GRD=$(cat "$SUP" "$SUP".bak.* 2>/dev/null | grep -c "siec padnieta"); GRD=${GRD:-0}
if [ "$RSTD" = "0" ]; then v OK "0 restartow softcamu dzis"; else v UWAGA "restarty softcamu dzis: $RSTD"; fi
if [ -f /tmp/wake_state ]; then
  AGE=$(( $(date +%s) - $(stat -c %Y /tmp/wake_state 2>/dev/null || echo 0) ))
  if [ "$AGE" -lt 240 ]; then v OK "monitor czuwa (${AGE}s)"; else v UWAGA "wake_guard milczy ${AGE}s"; fi
else v UWAGA "brak wake_guard"; fi
FREE=$(df -k /tmp 2>/dev/null | awk 'NR==2{printf "%d",$4/1024}')
USE=$(df / 2>/dev/null | awk 'NR==2{gsub("%","",$5); print $5}')
if [ -n "$FREE" ] && [ "$FREE" -gt 20 ]; then v OK "/tmp wolne ${FREE} MB"; else v UWAGA "/tmp wolne ${FREE:-?} MB"; fi
if [ -n "$USE" ] && [ "$USE" -lt 90 ]; then v OK "dysk zajety ${USE}%"; else v UWAGA "dysk zajety ${USE:-?}%"; fi
SLEEPD=$(grep -c "^$DAY.*standby:true" /tmp/power_events.log 2>/dev/null); SLEEPD=${SLEEPD:-0}
WAKED=$(grep -c "^$DAY.*standby:false" /tmp/power_events.log 2>/dev/null); WAKED=${WAKED:-0}

# ---------- 2. WERDYKT ----------
ERRN=$(grep -c "^BLAD|" "$VER" 2>/dev/null); WARN=$(grep -c "^UWAGA|" "$VER" 2>/dev/null); OKN=$(grep -c "^OK|" "$VER" 2>/dev/null)
TOT=$((OKN+WARN+ERRN))
if [ "$TOT" -gt 0 ]; then HEALTH=$(( OKN*100/TOT )); else HEALTH=0; fi
if [ "$ERRN" -gt 0 ]; then BIG="Jest problem"; BC="#ff6b6b"; BD="Cos nie dziala - szczegoly nizej."
elif [ "$WARN" -gt 0 ]; then BIG="Warto zajrzec"; BC="#ffb454"; BD="Obraz dziala, jeden element wymaga uwagi."
else BIG="Wszystko dziala"; BC="#3ddc84"; BD="Dekoder, siec i obraz - bez zastrzezen."; fi
if [ "$INET" = "1" ]; then ITXT="dziala"; ICOL="#3ddc84"; else ITXT="brak"; ICOL="#ff6b6b"; fi
if [ -n "$MEDS" ]; then IMTXT="~$MEDS s"; IMCOL="#3ddc84"; else IMTXT="brak"; IMCOL="#ffb454"; fi
if [ "$OP" = "up" ]; then LTXT="podlaczony"; LCOL="#3ddc84"; else LTXT="brak"; LCOL="#ff6b6b"; fi
if [ "$RSTD" = "0" ]; then RCTXT="0 dzis"; RCCOL="#3ddc84"; else RCTXT="$RSTD dzis"; RCCOL="#ffb454"; fi
ECMN=$(echo "$ECMV" | grep -c .)
if [ "$ECMN" -gt 0 ]; then
  SPARK=$(echo "$ECMV" | awk '{n++; y=38-($1>1500?1500:$1)/1500*34; printf "%s%.1f,%.1f",(n>1?" ":""),(n-1)*11.4,y}')
else SPARK="2,20 224,20"; fi

# ---------- 3. RAPORT TEKSTOWY (technika) ----------
t(){ echo "$*" >> "$TXT"; }
hdr "SYSTEM"; t "$NOW  $(uptime 2>/dev/null)"
[ -f /etc/version ] && t "openATV: $(cat /etc/version)"
t "kernel: $(uname -r)"; free >> "$TXT" 2>/dev/null; df -h / /tmp >> "$TXT" 2>/dev/null
hdr "SIEC"; t "operstate: $OP"; t "ip: ${IPAD:-brak}"; t "brama: $GW (ok=$GWOK, internet=$INET)"
ip route >> "$TXT" 2>/dev/null; grep eth0 /proc/net/dev >> "$TXT" 2>/dev/null
hdr "FLAPY"; tail -10 /tmp/link_events.log >> "$TXT" 2>/dev/null; tail -10 /tmp/power_events.log >> "$TXT" 2>/dev/null; tail -10 /tmp/wake_guard.log >> "$TXT" 2>/dev/null
ECMSUM=$(echo "$ECMV" | grep . | sort -n | awk 'NF{a[++n]=$1} END{if(n) printf "min=%s med=%s max=%s n=%s",a[1],a[int((n+1)/2)],a[n],n; else printf "brak odczytow"}')
hdr "OSCAM"; t "proces: ${OSPID:-brak}"; t "ECM ostatni: ${LASTECM:-brak}"; t "ECM: $ECMSUM"; t "ECM lacznie: $(grep -c '(ecm)' "$LOG" 2>/dev/null)"
hdr "MONITOR"; grep "START v" "$SUP" 2>/dev/null | tail -1 >> "$TXT"
t "restarty: dzis=$RSTD calosc=$RST | guard=$GRD"
hdr "CRON"; crontab -l 2>/dev/null >> "$TXT"
MASK='s/(password|pass|pwd|token|secret)[^ =]*[[:space:]]*=[[:space:]]*[^[:space:]]*/\1 = <zamaskowane>/Ig'
PL="$DIR/pliki"; rm -rf "$PL"; mkdir -p "$PL"; : > "$DIR/pliki.txt"
pub(){ [ -f "$1" ] || return 0
  case "$(basename "$1")" in *.bak|*.bak.*|*~) return 0 ;; esac
  B=$(basename "$1"); SZ=$(wc -c < "$1" 2>/dev/null); DT=$(date -r "$1" '+%Y-%m-%d %H:%M' 2>/dev/null)
  [ -z "$DT" ] && DT="?"
  if [ "${SZ:-0}" -gt 200000 ]; then N="$B.ostatnie2000.txt"; tail -n 2000 "$1" 2>/dev/null | sed -E "$MASK" > "$PL/$N"
  else N="$B.txt"; sed -E "$MASK" "$1" 2>/dev/null > "$PL/$N"; fi
  printf '%s|%s|%s|%s|%s\n' "$2" "$B" "$SZ" "$DT" "$N" >> "$DIR/pliki.txt"; }
for f in /usr/local/sbin/*.sh /usr/local/sbin/*.py; do pub "$f" "Skrypty"; done
for f in /etc/tuxbox/config/oscam-emu/*; do pub "$f" "OSCam"; done
pub /etc/oscam_auto.conf "Konfig"
for f in /tmp/oscam.log /tmp/oscam_supervisor.log /tmp/wake_guard.log /tmp/power_events.log /tmp/link_events.log /tmp/tg_bot.log; do pub "$f" "Logi"; done
PN=$(wc -l < "$DIR/pliki.txt" 2>/dev/null); PN=${PN:-0}
hdr "PLIKI"; awk -F'|' '{print $1" | "$2" | "$3" B | "$4}' "$DIR/pliki.txt" >> "$TXT" 2>/dev/null
sed -E "$MASK" "$TXT" > "$DIR/raport.txt" 2>/dev/null
{
  echo "ZGEMMA H8.2H - SKROT TECHNICZNY  $NOW"; echo ""
  echo "WERDYKT:"; while IFS='|' read -r LV TX; do echo "  $LV - $TX"; done < "$VER"; echo ""
  echo "AKCJE wake_guard:"; tail -6 /tmp/wake_guard.log 2>/dev/null
  echo "WYBUDZENIA:"; tail -6 /tmp/power_events.log 2>/dev/null
  echo "FLAPY:"; tail -6 /tmp/link_events.log 2>/dev/null
  echo "ECM: $ECMSUM"; echo "ECM ostatni: ${LASTECM:-brak}"
  echo "MONITOR: restarty dzis=$RSTD calosc=$RST guard=$GRD"
  echo "STAN: $(cat /tmp/wake_state 2>/dev/null)"
} > "$SHORT" 2>/dev/null
sed -E "$MASK" "$SHORT" > "$DIR/raport_short.txt" 2>/dev/null
H="$DIR/index.html"
cat > "$H" <<'H1'
<!DOCTYPE html><html lang="pl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="refresh" content="120"><title>Dekoder - panel</title>
<style>
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;background:#080b10;color:#e8eef5;font-family:system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;padding-bottom:92px}
.wrap{max-width:760px;margin:0 auto;padding:18px 14px 8px}
.top{display:flex;align-items:center;gap:9px}
h1{font-size:19px;margin:0;letter-spacing:-.3px}
.dot{width:9px;height:9px;border-radius:50%;background:#3ddc84;animation:p 2s infinite}
@keyframes p{0%{box-shadow:0 0 0 0 rgba(61,220,132,.55)}70%{box-shadow:0 0 0 9px rgba(61,220,132,0)}100%{box-shadow:0 0 0 0 rgba(61,220,132,0)}}
.sub{color:#8a97a5;font-size:11px;margin-top:3px}
.hero{display:flex;align-items:center;gap:16px;margin:14px 0;padding:16px;border-radius:18px;background:linear-gradient(135deg,rgba(90,169,255,.08),rgba(255,255,255,.015)),#131a24;border:1px solid #22303f}
.ring{flex:0 0 auto;width:104px;height:104px;border-radius:50%;display:grid;place-items:center;background:conic-gradient(var(--col) calc(var(--pct)*1%),#1b2430 0)}
.ring .in{width:80px;height:80px;border-radius:50%;background:#0b1017;display:grid;place-items:center;text-align:center}
.ring b{font-size:22px;line-height:1}.ring span{display:block;font-size:9px;color:#8a97a5;margin-top:2px}
.hero h2{margin:0 0 5px;font-size:18px;color:var(--col)}
.hero p{margin:0;font-size:12px;color:#8a97a5;line-height:1.35}
.grid{display:grid;grid-template-columns:repeat(2,1fr);gap:10px;margin:12px 0}
@media(min-width:620px){.grid{grid-template-columns:repeat(3,1fr)}}
.card{background:#131a24;border:1px solid #22303f;border-radius:14px;padding:12px;border-top:3px solid var(--tint,#22303f)}
.ci{font-size:17px;line-height:1}.cl{font-size:11px;color:#8a97a5;margin-top:7px}
.cv{font-size:15px;font-weight:600;margin-top:2px}
.sect{margin:18px 0 8px;font-size:11px;color:#8a97a5;text-transform:uppercase;letter-spacing:.6px}
.panel{background:#131a24;border:1px solid #22303f;border-radius:14px;padding:12px}
details{background:#131a24;border:1px solid #22303f;border-radius:14px;margin-bottom:9px;overflow:hidden}
summary{padding:13px 14px;font-size:14px;font-weight:600;cursor:pointer;list-style:none}
summary::-webkit-details-marker{display:none}
summary span{float:right;color:#8a97a5;font-weight:400;font-size:12px}
.body{padding:0 14px 14px;font-size:13px;line-height:1.55}
.ok{color:#3ddc84}.warn{color:#ffb454}.bad{color:#ff6b6b}
.tl{list-style:none;margin:0;padding:0}
.tl li{padding:5px 0 5px 15px;position:relative;border-left:2px solid #22303f;margin-left:4px;font-size:12.5px}
.tl li:before{content:"";position:absolute;left:-6px;top:11px;width:9px;height:9px;border-radius:50%;background:var(--d,#3ddc84)}
pre.t{white-space:pre-wrap;font-size:11px;color:#b9c4d0;margin:0;font-family:ui-monospace,Menlo,Consolas,monospace}
textarea{width:100%;height:86px;background:#0b1017;color:#e8eef5;border:1px solid #22303f;border-radius:10px;font-size:11px;padding:8px}
.bar{position:fixed;left:0;right:0;bottom:0;display:flex;gap:8px;padding:10px 12px;background:rgba(11,16,23,.95);border-top:1px solid #22303f;backdrop-filter:blur(6px)}
.bar button,.bar a{flex:1;padding:12px 4px;border-radius:12px;border:1px solid #22303f;background:#131a24;color:#e8eef5;font-size:12px;text-align:center;text-decoration:none;font-family:inherit}
.bar button.primary{background:#1d4ed8;border-color:#1d4ed8;color:#fff;font-weight:600}
.pl a{display:flex;justify-content:space-between;gap:10px;padding:9px 0;border-bottom:1px solid #22303f;color:#e8eef5;text-decoration:none;font-size:12.5px}
.pl a:last-child{border-bottom:0}
.pl a span{color:#8a97a5;font-size:10.5px;white-space:nowrap}
.pl b{font-weight:500;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
</style></head><body><div class="wrap">
H1

# ---------- 5. STRONA: tresc ----------
{
printf '<div class="top"><span class="dot"></span><div><h1>Dekoder Zgemma</h1><div class="sub">%s &middot; %s</div></div></div>\n' "$HM" "${IPAD:-brak IP}"
printf '<div class="hero" style="--col:%s;--pct:%s"><div class="ring"><div class="in"><div><b>%s%%</b><span>kontroli OK</span></div></div></div>' "$BC" "$HEALTH" "$HEALTH"
printf '<div><h2>%s</h2><p>%s<br>%s z %s kontroli bez zastrzezen</p></div></div>\n' "$BIG" "$BD" "$OKN" "$TOT"
printf '<div class="grid">\n'
printf '<div class="card" style="--tint:%s"><div class="ci">&#x1F310;</div><div class="cl">Internet</div><div class="cv" style="color:%s">%s</div></div>\n' "$ICOL" "$ICOL" "$ITXT"
printf '<div class="card" style="--tint:%s"><div class="ci">&#x1F3AC;</div><div class="cl">Obraz</div><div class="cv" style="color:%s">%s</div></div>\n' "$IMCOL" "$IMCOL" "$IMTXT"
printf '<div class="card" style="--tint:%s"><div class="ci">&#x1F50C;</div><div class="cl">Kabel</div><div class="cv" style="color:%s">%s</div></div>\n' "$LCOL" "$LCOL" "$LTXT"
printf '<div class="card" style="--tint:#5aa9ff"><div class="ci">&#x1F634;</div><div class="cl">Dzis spal</div><div class="cv">%s x</div></div>\n' "$SLEEPD"
printf '<div class="card" style="--tint:%s"><div class="ci">&#x1F6E0;</div><div class="cl">Restarty</div><div class="cv" style="color:%s">%s</div></div>\n' "$RCCOL" "$RCCOL" "$RCTXT"
printf '<div class="card" style="--tint:#5aa9ff"><div class="ci">&#x1F4BE;</div><div class="cl">Miejsce /tmp</div><div class="cv">%s MB</div></div>\n' "${FREE:-?}"
printf '</div>\n'
printf '<div class="sect">Obraz - czas odszyfrowania (ms)</div>\n' 
printf '<div class="panel"><svg viewBox="0 0 226 44" width="100%%" height="58" preserveAspectRatio="none"><polyline fill="none" stroke="#5aa9ff" stroke-width="2" points="%s"/></svg><div class="cl">mediana %s ms &middot; ostatni %s &middot; %s pomiar.</div></div>\n' "$SPARK" "${MED:-brak}" "${LASTECM:-brak}" "$ECMN"
printf '<div class="sect">Szczegoly</div>\n'
printf '<details open><summary>Kontrole <span>%s / %s OK</span></summary><div class="body"><ul class="tl">\n' "$OKN" "$TOT"
while IFS='|' read -r LV TX; do
  case "$LV" in
    BLAD) C="#ff6b6b"; I="&#x2716;";;
    UWAGA) C="#ffb454"; I="&#x26A0;";;
    *) C="#3ddc84"; I="&#x2714;";;
  esac
  printf '<li style="--d:%s"><span style="color:%s">%s</span> %s</li>\n' "$C" "$C" "$I" "$TX"
done < "$VER"
printf '</ul></div></details>\n'
printf '<details><summary>Co robic</summary><div class="body">\n'
if [ "$ERRN" -gt 0 ]; then
  printf '<p class="bad">Sa bledy - nie klikaj restartu w kolko:</p>'
  printf '<p>1. W Telegramie: Siec - pokaze, czy to kabel, router czy DNS.<br>'
  printf '2. Potem Napraw - dziala bez restartu OSCam.<br>'
  printf '3. Jesli dalej zle: Softcam (wymaga potwierdzenia).</p>'
elif [ "$WARN" -gt 0 ]; then
  printf '<p class="warn">Obraz dziala. Uwaga dotyczy jednego elementu - lista w zakladce Kontrole.</p><p>Jesli obraz nie znika, nie rob nic.</p>'
else
  printf '<p class="ok">Nic nie trzeba robic. Dekoder, kabel i obraz dzialaja.</p><p>Gdyby obraz zamarl: Telegram - Napraw.</p>'
fi
printf '</div></details>\n'
printf '<details><summary>Naprawy i wybudzenia <span>%s restart.</span></summary><div class="body"><pre class="t">\n' "$RSTD"
tail -8 /tmp/wake_guard.log 2>/dev/null
tail -5 /tmp/power_events.log 2>/dev/null
printf '</pre></div></details>\n'
printf '<details><summary>Pliki <span>%s</span></summary><div class="body"><p class="cl">Kliknij nazwe, zeby pobrac kopie. Hasla i tokeny sa zamaskowane.</p><div class="pl">\n' "$PN"
while IFS='|' read -r PG PB PSZ PDT PNK; do
  printf '<a href="pliki/%s"><b>%s</b><span>%s B &middot; %s</span></a>\n' "$PNK" "$PB" "$PSZ" "$PDT"
done < "$DIR/pliki.txt"
printf '</div></div></details>\n'
printf '<details><summary>Technika <span>skrot</span></summary><div class="body"><textarea id="short" readonly>\n'
cat "$SHORT" 2>/dev/null
printf '</textarea><p class="cl">Pliki: <a href="raport.txt" style="color:#5aa9ff">raport.txt</a> &middot; <a href="raport_short.txt" style="color:#5aa9ff">raport_short.txt</a></p></div></details>\n'
printf '<textarea id="cpb" style="position:fixed;left:-9999px;top:0;width:10px;height:10px;opacity:0"></textarea><div class="bar"><button id="cpy" class="primary" onclick="cp()">Kopiuj dla technika</button><a href="raport_short.txt">Skrot</a><a href="raport.txt">Pelny</a></div>\n'
printf '<script>function cp(){var y=window.scrollY,t=document.getElementById("cpb"),s=document.getElementById("short"),b=document.getElementById("cpy"),ok=false;t.value=s.value;try{t.focus({preventScroll:true});}catch(e){t.focus();}t.select();try{t.setSelectionRange(0,999999);}catch(e){}try{ok=document.execCommand("copy");}catch(e){ok=false;}window.scrollTo(0,y);if(ok){b.textContent="Skopiowane";}else{s.parentNode.parentNode.open=true;try{s.focus({preventScroll:true});}catch(e){}s.select();b.textContent="Zaznaczono - przytrzymaj i Kopiuj";}setTimeout(function(){b.textContent="Kopiuj dla technika";},2000);}%s\n' '</script>'
printf '</div></body></html>\n'
} >> "$H"

# ---------- 6. SERWER + KONIEC ----------
if ! wget -qO- -T 2 http://127.0.0.1:8080/ >/dev/null 2>&1; then
  ( cd "$DIR" && python3 -m http.server 8080 --bind 0.0.0.0 >/dev/null 2>&1 & )
  sleep 1
fi
echo "panel: $H ($(wc -l < "$H") linii) | kontroli $TOT, OK $OKN | $BIG"
exit 0
