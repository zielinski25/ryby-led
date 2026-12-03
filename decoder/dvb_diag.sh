#!/bin/sh
# dvb_diag.sh v1.0 - diagnostyka dvbapi: prawdziwa lista boxtype z WebIF + kto trzyma /dev/dvb
# Tryby:  types | who | all        (bez argumentu = all)
# Zrodlo prawdy o boxtype: wlasny WebIF OSCama (lista <option> z config/dvbapi.html)
# Nic nie zmienia. Tylko czyta.

CONF="${CONF:-/etc/tuxbox/config/oscam-emu/oscam.conf}"
DEFURL="http://127.0.0.1:8888"
MODE="${1:-all}"

get() { awk -F= -v k="$1" '$1 ~ "^[ \t]*"k"[ \t]*$" {gsub(/^[ \t]+|[ \t]+$/,"",$2); print $2; exit}' "$CONF" 2>/dev/null; }

PORT=$(get httpport)
USER=$(get httpuser)
PASS=$(get httppwd)
PORT="${PORT:-8888}"

have_py=0
command -v python3 >/dev/null 2>&1 && have_py=1

boxtypes(){
  echo "== boxtype: lista z WebIF OSCama (port ${WEBIF_PORT:-$PORT}) =="
  if [ "$have_py" != "1" ]; then
    echo "  brak python3 na dekoderze - nie moge odpytac WebIF"
    echo "  wejdz recznie: http://<ip-dekodera>:$PORT  ->  Config -> DVB-Api  ->  pole Box type"
    return 0
  fi
  WEBIF_PORT="$PORT" WEBIF_USER="$USER" WEBIF_PASS="$PASS" WEBIF_URL="${WEBIF_URL:-}" HTMLFILE="${HTMLFILE:-}" \
  python3 - <<'PYEOF'
import os, re, sys, base64, urllib.request

html = None
path = os.environ.get("HTMLFILE")
if path:
    try:
        html = open(path, "rb").read().decode("utf-8", "replace")
    except Exception as e:
        print("  BLAD odczytu %s: %s" % (path, e)); sys.exit(0)
else:
    port = os.environ.get("WEBIF_PORT", "8888")
    base = os.environ.get("WEBIF_URL") or ("http://127.0.0.1:%s" % port)
    urls = [base + x for x in ("/config/dvbapi.html", "/config/dvbapi", "/config.html?dvbapi=1", "/dvbapi.html")]
    u, p = os.environ.get("WEBIF_USER") or "", os.environ.get("WEBIF_PASS") or ""
    last = ""
    for url in urls:
        req = urllib.request.Request(url)
        if p:
            req.add_header("Authorization", "Basic " + base64.b64encode(("%s:%s" % (u, p)).encode()).decode())
        try:
            page = urllib.request.urlopen(req, timeout=8).read().decode("utf-8", "replace")
        except Exception as e:
            last = "%s (%s)" % (url, e); continue
        if re.search(r'name\s*=\s*["\']boxtype["\']', page, re.I):
            html = page; break
        last = "%s (brak pola boxtype)" % url
        try:
            open("/tmp/.dvbapi_dump.html", "w").write(page)
        except Exception:
            pass
    if html is None:
        print("  nie znalazlem listy boxtype: %s" % last)
        t = re.search(r"<title>(.*?)</title>", page, re.S | re.I) if 'page' in dir() else None
        if t: print("  tytul strony: %s" % t.group(1).strip()[:60])
        if 'page' in dir():
            hits = [x.strip() for x in re.findall(r"[^<>]{0,40}boxtype[^<>]{0,40}", page, re.I)][:5]
            for h in hits: print("  fragment: %s" % h)
            print("  zapisalem strone: /tmp/.dvbapi_dump.html")
        print("  sprawdz httpport/httppwd w [webif] i httpallowed")
        sys.exit(0)

m = re.search(r'<select[^>]*name\s*=\s*"boxtype"[^>]*>(.*?)</select>', html, re.S | re.I)
if not m:
    m = re.search(r'<select[^>]*name\s*=\s*\'boxtype\'[^>]*>(.*?)</select>', html, re.S | re.I)
if not m:
    print("  nie znalazlem listy boxtype w HTML (strona configu inna niz oczekiwana)")
    sys.exit(0)

opts = re.findall(r'<option[^>]*value\s*=\s*"([^"]*)"[^>]*>', m.group(1), re.I)
if not opts:
    print("  lista pusta w HTML")
    sys.exit(0)
print("  dostepne wartosci (%d):" % len(opts))
for o in opts:
    print("    %s" % o)
cur = re.search(r'<option[^>]*value\s*=\s*"([^"]*)"[^>]*selected', m.group(1), re.I)
if cur:
    print("  aktualnie ustawione: %s" % cur.group(1))
PYEOF
}

who(){
  echo "== kto trzyma urzadzenia /dev/dvb =="
  if [ ! -d /dev/dvb ]; then echo "  brak /dev/dvb"; return 0; fi
  found=0
  for p in /proc/[0-9]*; do
    pid=${p#/proc/}
    comm=$(cat "$p/comm" 2>/dev/null)
    for fd in "$p"/fd/*; do
      tgt=$(readlink "$fd" 2>/dev/null) || continue
      case "$tgt" in
        /dev/dvb/*)
          case "$tgt" in
            *demux*|*ca[0-9]*|*dvr*|*frontend*)
              echo "  PID $pid ($comm) -> $tgt"
              found=1 ;;
          esac ;;
      esac
    done
  done
  [ "$found" = "0" ] && echo "  zaden proces nie ma otwartego /dev/dvb/* (albo brak praw do /proc/PID/fd)"
  echo "== wezly =="
  ls -l /dev/dvb/adapter0/ 2>/dev/null | sed 's/^/  /'
}

ca(){
  echo "== czy da sie otworzyc urzadzenia CA (to na nich OSCam ustawia klucz) =="
  for d in ca0 ca1 ca2 ca3; do
    dev="/dev/dvb/adapter0/$d"
    [ -e "$dev" ] || continue
    if dd if="$dev" of=/dev/null bs=1 count=0 2>/tmp/.dd_err; then
      echo "  $d: OTWIERA SIE"
    else
      echo "  $d: $(tail -1 /tmp/.dd_err 2>/dev/null | sed 's/^dd: //')"
    fi
  done
  rm -f /tmp/.dd_err
}

sys(){
  echo "== system =="
  for f in /etc/image-version /etc/issue; do
    [ -f "$f" ] && sed 's/^/  /' "$f" 2>/dev/null | head -6
  done
  echo "  kernel: $(uname -r 2>/dev/null)  model: $(cat /proc/stb/info/model 2>/dev/null)"
  echo "  chipset: $(grep -m1 -i 'hardware\|model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | sed 's/^ *//')"
  echo "  oscam: $(ls -l /usr/bin/oscam* 2>/dev/null | awk '{print $NF, $5}' | tr '\n' ' ')"
  echo "== [dvbapi] w configu =="
  [ -f "$CONF" ] && awk '/^\[dvbapi\]/{f=1;next} /^\[/{f=0} f && NF' "$CONF" | sed 's/^/  /'
}

case "$MODE" in
  ca)    ca ;;
  sys)   sys ;;
  types) boxtypes ;;
  who)   who ;;
  all)   who; echo; ca; echo; sys; echo; boxtypes ;;
  *) echo "uzycie: $0 [sys|types|who|ca|all]"; exit 1 ;;
esac
