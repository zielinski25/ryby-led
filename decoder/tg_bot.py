#!/usr/bin/env python3
# tg_bot.py v2.0 (2026-11-28) - bot Telegram dla Zgemma H8.2H
# Menu: raport, szczegoly, plik, siec, naprawa, restarty z potwierdzeniem, POMOC.
# KONSOLA: /sh <polecenie>  albo  !<polecenie>  -> wykonuje na dekoderze i odsyla wynik.
# Plik jest czysto ASCII (bez polskich znakow i bez surowych emoji) - nic nie psuje sie przy kopiowaniu.

import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

CONF = '/etc/oscam_auto.conf'
LOG = '/tmp/tg_bot.log'
SHLOG = '/tmp/tg_sh.log'
DAILY = '/tmp/.tg_daily'
LOCKFILE = '/tmp/tg_bot.lock'
PANEL = '/usr/local/sbin/panel.sh'
WWW = '/tmp/panel'
VERDICT = '/tmp/.verdict'
STATE = '/tmp/wake_state'
SOFTCAM = '/usr/local/sbin/softcam_restart_safe.sh'
GUARD = '/usr/local/sbin/wake_guard.sh'
SUPERVISOR = '/usr/local/sbin/oscam_supervisor.sh'
CHAT_DEFAULT = '429181594'
TIMEOUT_SH = 90
MAX_SH = 3200
GW = '192.168.100.1'


def log(msg):
    try:
        with open(LOG, 'a', encoding='utf-8') as f:
            f.write('%s %s\n' % (time.strftime('%Y-%m-%d %H:%M:%S'), msg))
    except Exception:
        pass


def conf_value(key, default=''):
    try:
        raw = open(CONF, encoding='utf-8', errors='replace').read()
    except Exception:
        return default
    m = re.search(r'^\s*' + key + r'\s*=\s*(.+)$', raw, re.M)
    if not m:
        return default
    return m.group(1).strip().strip('"').strip("'")


TOKEN = conf_value('TELEGRAM_TOKEN', '')
ALLOW = str(conf_value('TELEGRAM_CHAT_ID', CHAT_DEFAULT)).strip()
if not ALLOW:
    ALLOW = CHAT_DEFAULT


def esc(t):
    return str(t).replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')


def cut(t, n=3900):
    t = str(t)
    return t if len(t) <= n else t[:n] + '\n... [skrocone]'


def api(method, payload=None, raw_body=None, content_type=None):
    if not TOKEN:
        log('brak tokenu w %s' % CONF)
        return {'ok': False, 'error': 'brak tokenu'}
    url = 'https://api.telegram.org/bot' + TOKEN + '/' + method
    data = raw_body
    headers = {}
    if data is None and payload is not None:
        data = json.dumps(payload).encode('utf-8')
        headers['Content-Type'] = 'application/json'
    if content_type:
        headers['Content-Type'] = content_type
    req = urllib.request.Request(url, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=70) as r:
            return json.loads(r.read().decode('utf-8', 'replace'))
    except urllib.error.HTTPError as e:
        body = e.read().decode('utf-8', 'replace')
        log('HTTP %s %s: %s' % (method, e.code, body[:200]))
        return {'ok': False, 'code': e.code, 'error': body[:200]}
    except Exception as e:
        log('ERR %s: %s' % (method, e))
        return {'ok': False, 'error': str(e)}


def send(chat, text, markup=None):
    payload = {'chat_id': chat, 'text': cut(text), 'parse_mode': 'HTML',
               'disable_web_page_preview': True}
    if markup:
        payload['reply_markup'] = markup
    return api('sendMessage', payload)


def send_doc(chat, path, caption=''):
    try:
        data = open(path, 'rb').read()
    except Exception as e:
        return send(chat, 'Nie moge otworzyc pliku:\n<code>%s</code>' % esc(e))
    b = 'zgemma%s' % int(time.time())
    body = b''
    body += ('--%s\r\nContent-Disposition: form-data; name="chat_id"\r\n\r\n%s\r\n' % (b, chat)).encode()
    if caption:
        body += ('--%s\r\nContent-Disposition: form-data; name="caption"\r\n\r\n%s\r\n' % (b, caption)).encode()
    body += ('--%s\r\nContent-Disposition: form-data; name="document"; filename="%s"\r\n'
             'Content-Type: text/plain\r\n\r\n' % (b, os.path.basename(path))).encode()
    body += data + b'\r\n'
    body += ('--%s--\r\n' % b).encode()
    return api('sendDocument', raw_body=body,
               content_type='multipart/form-data; boundary=%s' % b)


def run(cmd, timeout=60):
    p = None
    try:
        p = subprocess.Popen(cmd, shell=True, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT)
        out, _ = p.communicate(timeout=timeout)
        return p.returncode, out.decode('utf-8', 'replace')
    except subprocess.TimeoutExpired:
        try:
            p.kill()
        except Exception:
            pass
        return 124, 'TIMEOUT po %ss' % timeout
    except Exception as e:
        return 1, str(e)


def verdict():
    ok = warn = bad = 0
    issues = []
    try:
        for ln in open(VERDICT, encoding='utf-8', errors='replace'):
            ln = ln.strip()
            if '|' not in ln:
                continue
            lvl, txt = ln.split('|', 1)
            if lvl == 'OK':
                ok += 1
            elif lvl == 'UWAGA':
                warn += 1
                issues.append(('UWAGA', txt))
            elif lvl == 'BLAD':
                bad += 1
                issues.append(('BLAD', txt))
    except Exception:
        pass
    return ok, warn, bad, issues


def state_text():
    try:
        return open(STATE, encoding='utf-8', errors='replace').read().strip() or '?'
    except Exception:
        return '?'


def headline(ok, warn, bad):
    if bad:
        return '\U0001F534 <b>Jest problem</b>'
    if warn:
        return '\U0001F7E1 <b>Warto zajrzec</b>'
    return '\U0001F7E2 <b>Wszystko dziala</b>'


def menu_markup():
    kb = [
        [('\U0001F4CA', 'Raport', 'r_short'), ('\U0001F527', 'Szczegoly', 'r_tech')],
        [('\U0001F4C4', 'Plik', 'r_file'), ('\U0001FA7A', 'Siec', 'c_ping')],
        [('\U0001F6E0', 'Napraw', 'c_fix'), ('\u267B', 'Softcam', 'ask_softcam')],
        [('\U0001F501', 'Monitor', 'ask_monitor'), ('\u2328', 'Konsola', 'sh_help'),
         ('\u2139', 'Pomoc', 'help')],
    ]
    return {'inline_keyboard': [[{'text': e + ' ' + t, 'callback_data': c}
                                 for (e, t, c) in row] for row in kb]}


def brief(extra=''):
    ok, warn, bad, issues = verdict()
    txt = '%s\n\nKontrole: <b>%d OK</b> | %d uwag | %d bledow\nStan: %s | %s' % (
        headline(ok, warn, bad), ok, warn, bad, esc(state_text()),
        time.strftime('%H:%M'))
    if issues:
        txt += '\n\n' + '\n'.join(esc('%s - %s' % i) for i in issues[:6])
    return txt + extra


def cmd_menu(chat):
    send(chat, brief(), menu_markup())


def cmd_report(chat):
    run(PANEL, timeout=70)
    send(chat, brief(), menu_markup())


def cmd_tech(chat):
    path = os.path.join(WWW, 'raport_short.txt')
    if not os.path.isfile(path):
        run(PANEL, timeout=70)
    try:
        txt = open(path, encoding='utf-8', errors='replace').read()
    except Exception as e:
        return send(chat, 'Brak pliku:\n<code>%s</code>' % esc(e), menu_markup())
    send(chat, '<b>Skrot techniczny</b>\n<pre>' + esc(cut(txt, 3500)) + '</pre>',
         menu_markup())


def cmd_file(chat):
    path = os.path.join(WWW, 'raport.txt')
    if not os.path.isfile(path):
        run(PANEL, timeout=70)
    if not os.path.isfile(path):
        return send(chat, 'Nie ma pliku raportu - sprawdz /tmp/panel', menu_markup())
    r = send_doc(chat, path, 'raport.txt %s' % time.strftime('%Y-%m-%d %H:%M'))
    if not r.get('ok'):
        send(chat, 'Wysylka pliku nie udala sie: <code>%s</code>' % esc(r.get('error', '?')),
             menu_markup())


def cmd_ping(chat):
    lines = []
    rc, o = run('cat /sys/class/net/eth0/operstate', 5)
    lines.append('link eth0: %s' % (o.strip() or '?'))
    rc, o = run("ip -4 addr show eth0 | sed -n 's/.*inet \\([0-9.]*\\)\\/.*/\\1/p' | head -1", 8)
    lines.append('adres IP: %s' % (o.strip() or 'brak'))
    rc, o = run('ping -c2 -W2 %s >/dev/null 2>&1 && echo OK || echo BRAK' % GW, 15)
    lines.append('brama %s: %s' % (GW, o.strip()))
    rc, o = run('ping -c2 -W3 8.8.8.8 >/dev/null 2>&1 && echo OK || echo BRAK', 20)
    lines.append('internet 8.8.8.8: %s' % o.strip())
    rc, o = run('ping -c1 -W3 h13.kcccam.cc >/dev/null 2>&1 && echo OK || echo BRAK', 20)
    lines.append('wezel h13.kcccam.cc: %s' % o.strip())
    rc, o = run('pidof oscam oscam-emu oscam-smod', 5)
    lines.append('OSCam PID: %s' % (o.strip() or 'BRAK'))
    send(chat, '<b>Siec i softcam</b>\n<pre>' + esc('\n'.join(lines)) + '</pre>',
         menu_markup())


def cmd_fix(chat):
    send(chat, 'Naprawiam: przywracam adres, sprawdzam trase i przelaczam reader...')
    rc, o = run(GUARD, 90)
    rc2, tail = run('tail -6 /tmp/wake_guard.log', 10)
    send(chat, '<b>Naprawa wykonana</b> (rc=%d)\n<pre>%s</pre>' % (rc, esc(cut(tail, 1200))),
         menu_markup())


def ask_softcam(chat):
    send(chat, 'Restart softcamu przerwie obraz na kilkanascie sekund. Na pewno?',
         {'inline_keyboard': [[{'text': '\u2705 Tak, restartuj', 'callback_data': 'do_softcam'},
                               {'text': '\u274C Nie', 'callback_data': 'cancel'}]]})


def do_softcam(chat):
    send(chat, 'Restartuje softcam...')
    rc, o = run(SOFTCAM, 120)
    time.sleep(2)
    rc2, pid = run('pidof oscam oscam-emu oscam-smod', 8)
    send(chat, '<b>Softcam</b> rc=%d\nOSCam PID: <code>%s</code>\n<pre>%s</pre>' % (
        rc, esc(pid.strip() or 'BRAK'), esc(cut(o.strip(), 900))), menu_markup())


def ask_monitor(chat):
    send(chat, 'Restart monitora (obraz dziala dalej). Na pewno?',
         {'inline_keyboard': [[{'text': '\u2705 Tak, restartuj', 'callback_data': 'do_monitor'},
                               {'text': '\u274C Nie', 'callback_data': 'cancel'}]]})


def do_monitor(chat):
    rc, o = run('%s restart' % SUPERVISOR, 90)
    time.sleep(2)
    rc2, pid = run("ps | grep '[o]scam_monitor' | awk '{print $1}'", 8)
    send(chat, '<b>Monitor</b> rc=%d\nPID: <code>%s</code>\n<pre>%s</pre>' % (
        rc, esc(pid.strip() or 'BRAK'), esc(cut(o.strip() or '(wykonano - brak komunikatu)', 900))),
        menu_markup())


HELP = ('<b>Co potrafie</b>\n'
        '\u2022 /menu - to menu\n'
        '\u2022 /raport - stan dekodera po ludzku\n'
        '\u2022 /techniczny - skrot dla technika\n'
        '\u2022 /plik - raport.txt jako plik\n'
        '\u2022 /siec - kabel, brama, internet, OSCam\n'
        '\u2022 /napraw - naprawa lacza bez restartu OSCam\n'
        '\u2022 /softcam - restart softcamu (z potwierdzeniem)\n'
        '\u2022 /monitor - restart monitora (z potwierdzeniem)\n'
        '\u2022 <b>/sh &lt;polecenie&gt;</b> - wykonaj polecenie na dekoderze\n'
        '\u2022 <b>!&lt;polecenie&gt;</b> - to samo, krocej (np. <code>! uptime</code>)\n'
        'Kazde polecenie z konsoli idzie do /tmp/tg_sh.log.')


def ask_sh_help(chat):
    send(chat, '<b>Konsola</b>\nWyslij polecenie w jednej z form:\n'
               '<code>/sh df -h</code>\n<code>! uptime</code>\n<code>! tail -5 /tmp/wake_guard.log</code>\n\n'
               'Wynik wraca jako blok do skopiowania. Limit %ds, wyjscie do %d znakow.'
               % (TIMEOUT_SH, MAX_SH), menu_markup())


def do_sh(chat, cmd):
    cmd = (cmd or '').strip()
    if not cmd:
        return ask_sh_help(chat)
    try:
        with open(SHLOG, 'a', encoding='utf-8') as f:
            f.write('%s | %s\n' % (time.strftime('%Y-%m-%d %H:%M:%S'),
                                   cmd.replace('\n', ' ; ')))
    except Exception:
        pass
    low = cmd.lower()
    background = ('reboot' in low or 'poweroff' in low or 'halt' in low
                  or 'init 4' in low or 'init 3' in low or 'opkg upgrade' in low)
    if background:
        try:
            subprocess.Popen(['/bin/sh', '-c', 'sleep 3; ' + cmd],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
            return send(chat, '<b>Uruchomione w tle</b> - bot moze zniknac na chwile:\n'
                              '<code>%s</code>' % esc(cmd))
        except Exception as e:
            return send(chat, 'Blad: ' + esc(e))
    t0 = time.time()
    rc, out = run(cmd, timeout=TIMEOUT_SH)
    dur = time.time() - t0
    out = out.rstrip()
    if not out:
        out = '(brak wyjscia)'
    if len(out) > MAX_SH:
        out = out[:MAX_SH] + '\n... [skrocone]'
    send(chat, '<b>$ %s</b>  <i>rc=%d | %.1fs</i>\n<pre>%s</pre>' % (
        esc(cmd.split('\n')[0][:100]), rc, dur, esc(out)), menu_markup())


def on_callback(cq):
    chat = str(cq.get('message', {}).get('chat', {}).get('id', ''))
    data = cq.get('data', '')
    api('answerCallbackQuery', {'callback_query_id': cq.get('id', '')})
    if chat != ALLOW:
        log('obcy callback z chat %s' % chat)
        return
    if data == 'r_short':
        cmd_report(chat)
    elif data == 'r_tech':
        cmd_tech(chat)
    elif data == 'r_file':
        cmd_file(chat)
    elif data == 'c_ping':
        cmd_ping(chat)
    elif data == 'c_fix':
        cmd_fix(chat)
    elif data == 'ask_softcam':
        ask_softcam(chat)
    elif data == 'do_softcam':
        do_softcam(chat)
    elif data == 'ask_monitor':
        ask_monitor(chat)
    elif data == 'do_monitor':
        do_monitor(chat)
    elif data == 'sh_help':
        ask_sh_help(chat)
    elif data == 'help':
        send(chat, HELP, menu_markup())
    elif data == 'cancel':
        send(chat, 'Anulowane - nic nie zmienione.', menu_markup())
    else:
        send(chat, 'Nie znam tej akcji.', menu_markup())


def on_message(msg):
    chat = str(msg.get('chat', {}).get('id', ''))
    text = (msg.get('text') or '').strip()
    if chat != ALLOW:
        log('obca wiadomosc z chat %s' % chat)
        send(chat, 'Brak dostepu.')
        return
    if not text:
        return send(chat, 'Obsluguje tekst i polecenia. /help', menu_markup())
    low = text.lower()
    if low.startswith('/menu') or low.startswith('/start'):
        cmd_menu(chat)
    elif low.startswith('/raport'):
        cmd_report(chat)
    elif low.startswith('/techniczny'):
        cmd_tech(chat)
    elif low.startswith('/plik'):
        cmd_file(chat)
    elif low.startswith('/siec') or low.startswith('/siec'):
        cmd_ping(chat)
    elif low.startswith('/napraw'):
        cmd_fix(chat)
    elif low.startswith('/softcam'):
        ask_softcam(chat)
    elif low.startswith('/monitor'):
        ask_monitor(chat)
    elif low.startswith('/id'):
        send(chat, 'chat_id: <code>%s</code>' % esc(chat))
    elif low.startswith('/sh'):
        do_sh(chat, text[3:])
    elif text.startswith('!'):
        do_sh(chat, text[1:])
    elif low.startswith('/help') or low.startswith('/pomoc'):
        send(chat, HELP, menu_markup())
    else:
        do_sh(chat, text)


def daily_check():
    try:
        today = time.strftime('%Y-%m-%d')
        hh = int(time.strftime('%H'))
        mm = int(time.strftime('%M'))
        if hh != 7 or mm < 5:
            return
        try:
            if open(DAILY, encoding='utf-8').read().strip() == today:
                return
        except Exception:
            pass
        run(PANEL, timeout=70)
        ok, warn, bad, issues = verdict()
        send(ALLOW, '<b>Raport dzienny %s</b>\n' % today + brief(), menu_markup())
        with open(DAILY, 'w', encoding='utf-8') as f:
            f.write(today)
    except Exception as e:
        log('daily: %s' % e)


def lock_instance():
    try:
        import fcntl
        f = open(LOCKFILE, 'w')
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        f.write(str(os.getpid()))
        f.flush()
        return f
    except Exception:
        return None


def main():
    if '--selftest' in sys.argv:
        r = api('getMe')
        if r.get('ok'):
            me = r.get('result', {})
            print('BOT OK: @%s (id %s)' % (me.get('username'), me.get('id')))
            print('chat dozwolony: %s' % (ALLOW == str(me.get('id')) or bool(ALLOW)))
            print('token z: %s' % CONF)
            return 0
        print('BOT BLAD: %s' % r.get('error'))
        return 1
    if not TOKEN:
        print('Brak TELEGRAM_TOKEN w %s' % CONF)
        return 1
    keep = lock_instance()
    if keep is None:
        print('Inna kopia bota juz dziala - koncze.')
        return 0
    log('START v2.0, chat=%s' % ALLOW)
    offset = 0
    while True:
        try:
            r = api('getUpdates', {'offset': offset, 'timeout': 25,
                                   'allowed_updates': ['message', 'callback_query']})
            if not r.get('ok'):
                time.sleep(3)
                continue
            for u in r.get('result', []):
                offset = u.get('update_id', offset) + 1
                try:
                    if 'message' in u:
                        on_message(u['message'])
                    elif 'callback_query' in u:
                        on_callback(u['callback_query'])
                except Exception as e:
                    log('handler: %s' % e)
            daily_check()
        except Exception as e:
            log('petla: %s' % e)
            time.sleep(5)


if __name__ == '__main__':
    sys.exit(main())
