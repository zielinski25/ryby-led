// ═════════════════════════════════════════════════════════════════════════════
// ota_github.cpp — [4.1.0 OTA-GITHUB] Etap 1 planu upgrade
// ═════════════════════════════════════════════════════════════════════════════
// IMPLEMENTACJA — patrz ota_github.h po opis architektury i uzasadnienia.
// Port z Centrali Pieca (wzorce: sprawdzNajnowszaWersjeGithub / porownajWersje /
// wykonajAktualizacjeOTA / potwierdzPartycjeJesliCzeka).
// ═════════════════════════════════════════════════════════════════════════════

#include "ota_github.h"

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>      // [4.1.0] osobny TU — celowo NIE w Ryby_LED_fi_S3.cpp
#include <HTTPUpdate.h>      //        (tam usunięty w v105-FC; tu niezależny od Firebase)
#include <Update.h>
#include <esp_ota_ops.h>     // esp_ota_get_state_partition / mark_app_valid_cancel_rollback (IDF 5.5)
#include <Preferences.h>     // NVS: czas startu walidacji OTA + otaSelfTag/otaSelfTrwa
#include <esp_task_wdt.h>    // rejestracja/karmienie TWDT własnego taska
#include <ESPAsyncWebServer.h>
#include "critlog.h"         // [4.4.0 CRIT-LOG] Etap 5 — błędy OTA do log_krytyczny.txt

// [4.4.0 CRIT-LOG] Zdarzenie krytyczne OTA (uptime — NTP może być jeszcze niezsynchronizowany)
static void otaCritLine(const char* msg) {
  char buf[256];
  snprintf(buf, sizeof(buf), "%lu lvl=CRIT tag=OTA-GH msg=\"%s\"", (unsigned long)(millis() / 1000UL), msg);
  critlog::append(buf);
}

// ── helpery URL ─────────────────────────────────────────────────────────────
const char* otaGithubApiUrl() {
  return "https://api.github.com/repos/zielinski25/ryby-led/releases/latest";
}

const char* otaGithubDownloadUrl(const String &tag) {
  static String url;
  url = "https://github.com/zielinski25/ryby-led/releases/download/" + tag + "/firmware.bin";
  return url.c_str();
}

// ── stan modułu (muszą być przed otaSetLastError) ────────────────────────────
static volatile bool     s_otaRunning   = false;  // task OTA aktywny (guard single-instance)
static volatile int      s_progressPct  = -1;     // -1 = brak aktywnego pobierania
static volatile bool     s_lastOk       = false;  // wynik ostatniego podejścia
static volatile unsigned long s_lastFinishMs = 0;
static char              s_lastTag[32]  = {0};    // tag ostatnio sprawdzony/pobrany
static char              s_lastError[96] = {0};   // ostatni błąd ("" = brak)
static char              s_currentVer[48] = {0};  // FW_VERSION podstawione w setup()
static TaskHandle_t      s_otaTaskHandle = nullptr;

// ── NVS: ostatni błąd OTA ───────────────────────────────────────────────────
void otaSetLastError(const char* msg) {
  strncpy(s_lastError, msg ? msg : "", sizeof(s_lastError) - 1);
  s_lastError[sizeof(s_lastError) - 1] = '\0';
}

// ── styk z resztą firmware (symbole z Ryby_LED_fi_S3.cpp) ──────────────────
extern AsyncWebServer webserialServer;   // port 8080
extern unsigned long restartRequestedAt; // flaga restartu obsługiwana przez loop()
extern void logPrintf(const char* format, ...);
extern void logPrintln(const String &msg);
extern bool httpCheckLocalAccess(AsyncWebServerRequest *request, bool requireTokenIfCrossOrigin);
extern void lanAddReadCors(AsyncWebServerResponse *resp);

// ── konfiguracja repozytorium release ───────────────────────────────────────
#define OTA_GH_OWNER  "zielinski25"
#define OTA_GH_REPO   "ryby-led"
#define OTA_GH_ASSET  "firmware.bin"
#define OTA_GH_UA     "RybyLED-ESP32S3"   // api.github.com WYMAGA User-Agent (inaczej 403)

// ── 1. sprawdzenie najnowszego tagu BEZ pobierania binarki ────────────────────
// [port: sprawdzNajnowszaWersjeGithub] Ręczne parsowanie "tag_name":"..." —
// bez ArduinoJson, body rośnie dynamicznie (String), więc liczba assetów
// w release nie ma wpływu (lekcja SYNC-OTA/11.1 Centrali).
bool otaSprawdzNajnowszyTag(String &tagOut, String &bladOut) {
  WiFiClientSecure client;
  client.setInsecure();     // jak w Centrali dla OTA; weryfikacja TLS = osobny etap planu
  client.setHandshakeTimeout(8000);
  client.setTimeout(8000);

  HTTPClient http;
  http.setUserAgent(OTA_GH_UA);
  http.setTimeout(8000);

  if (!http.begin(client, otaGithubApiUrl())) {
    bladOut = "http.begin() nieudane";
    return false;
  }

  esp_task_wdt_reset();
  int kodHttp = http.GET();
  esp_task_wdt_reset();

  if (kodHttp != 200) {
    bladOut = "GitHub API zwrocilo kod " + String(kodHttp);
    http.end();
    return false;
  }

  String body = http.getString();
  http.end();
  esp_task_wdt_reset();

  // Parsowanie reczne (bez ArduinoJson) — ten sam styl co pollTelegramCommands()
  int p = body.indexOf("\"tag_name\":\"");
  if (p < 0) { bladOut = "Brak pola tag_name w odpowiedzi"; return false; }
  p += strlen("\"tag_name\":\"");
  int e = body.indexOf('"', p);
  if (e < 0) { bladOut = "Nie udalo sie sparsowac tag_name"; return false; }

  tagOut = body.substring(p, e);
  return true;
}

// [FIX-OTA-DOWNGRADE, port z Centrali] Porównanie wersji semver (MAJOR.MINOR.PATCH),
// NIE leksykograficzne na stringu. Zwraca: >0 gdy a NOWSZA niz b, 0 gdy identyczne,
// <0 gdy a STARSZA niz b.
int otaPorownajWersje(const String &a, const String &b) {
  auto segment = [](const String &s, int idx) -> long {
    String v = s;
    if (v.length() && (v[0] == 'v' || v[0] == 'V')) v = v.substring(1);
    int start = 0;
    for (int i = 0; i < idx; i++) {
      int dot = v.indexOf('.', start);
      if (dot < 0) return 0;              // brak tego segmentu = 0
      start = dot + 1;
    }
    int dot = v.indexOf('.', start);
    String part = (dot < 0) ? v.substring(start) : v.substring(start, dot);
    return part.toInt();                  // toInt() zwraca 0 dla nie-liczbowego wejscia
  };
  for (int i = 0; i < 3; i++) {
    long va = segment(a, i);
    long vb = segment(b, i);
    if (va != vb) return (va > vb) ? 1 : -1;
  }
  return 0;
}

// ── 2. wykonajAktualizacjeOTA() — port z Centrali Pieca ──
// Pobiera firmware.bin z GitHub i flashuje przez HTTPUpdate.
// Nie sprawdza wersji (to robi wywołujący — TG_OTA_UPDATE lub force=true).
bool wykonajAktualizacjeOTA(const String &tag, String &errOut) {
  WiFiClientSecure client;
  client.setInsecure();
  client.setHandshakeTimeout(15000);
  client.setTimeout(15000);

  httpUpdate.rebootOnUpdate(false);  // restart robimy przez restartRequestedAt
  httpUpdate.setFollowRedirects(HTTPC_FORCE_FOLLOW_REDIRECTS);
  httpUpdate.onProgress([](int cur, int total) {
    esp_task_wdt_reset();
    if (total > 0) s_progressPct = (int)((100L * cur) / total);
  });

  esp_task_wdt_reset();
  t_httpUpdate_return wynik = httpUpdate.update(client, otaGithubDownloadUrl(tag));
  esp_task_wdt_reset();

  switch (wynik) {
    case HTTP_UPDATE_OK: {
      s_lastOk = true; s_lastFinishMs = millis(); s_progressPct = 100;
      logPrintln("lvl=INFO tag=OTA-GH msg=\"Flash OK - restart za ~1s\" tag=" + tag);
      restartRequestedAt = millis();
      return true;
    }
    case HTTP_UPDATE_FAILED:
      errOut = String("Blad OTA (") + httpUpdate.getLastErrorString().c_str() + ")";
      otaSetLastError(errOut.c_str());
      otaCritLine(errOut.c_str());
      break;
    case HTTP_UPDATE_NO_UPDATES:
      errOut = "Serwer zglosil brak aktualizacji";
      break;
    default:
      errOut = "Nieznany wynik HTTPUpdate";
      break;
  }
  s_lastOk = false; s_lastFinishMs = millis();
  return false;
}

// ═════════════════════════════════════════════════════════════════════════════
// Potwierdzenie partycji po restarcie (wzór Centrala Pieca: potwierdzPartycjeJesliCzeka())
// Wywoływane w setup(). Sprawdza czy poprzednie OTA się udało:
// Jeśli otaSelfTrwa == true w NVS i partycja w stanie PENDING_VERIFY -> potwierdź natychmiast.
// ═════════════════════════════════════════════════════════════════════════════
static Preferences s_otaSelfPrefs;  // NVS: otaSelfTag / otaSelfTrwa (przetrwa restart)

static bool otaSelfPrefsOpen(bool writeMode) {
  if (!s_otaSelfPrefs.begin("ota_self", writeMode)) {
    logPrintln("lvl=WARN tag=OTA-GH msg=\"Nie można otworzyć NVS ota_self\"");
    return false;
  }
  return true;
}

void potwierdzPartycjeJesliCzeka() {
  const esp_partition_t* running = esp_ota_get_running_partition();
  if (!running) return;
  esp_ota_img_states_t state = ESP_OTA_IMG_UNDEFINED;
  if (esp_ota_get_state_partition(running, &state) != ESP_OK) return;
  if (state != ESP_OTA_IMG_PENDING_VERIFY) return;  // nie ma czego potwierdzać

  if (!otaSelfPrefsOpen(false)) return;
  bool trwa = s_otaSelfPrefs.getBool("otaSelfTrwa", false);
  String tag = s_otaSelfPrefs.getString("otaSelfTag", "");
  s_otaSelfPrefs.end();

  if (!trwa) return;

  // Poprzednie OTA było w toku — potwierdź partycję natychmiast
  if (esp_ota_mark_app_valid_cancel_rollback() == ESP_OK) {
    logPrintln("lvl=INFO tag=OTA-GH msg=\"Partycja potwierdzona po udanym OTA (VALID)\" tag=\"" + tag + "\"");
    if (otaSelfPrefsOpen(true)) {
      s_otaSelfPrefs.remove("otaSelfTrwa");
      s_otaSelfPrefs.remove("otaSelfTag");
      s_otaSelfPrefs.end();
    }
  } else {
    logPrintln("lvl=ERR tag=OTA-GH msg=\"Nie można potwierdzić partycji po OTA\"");
    otaCritLine("Nie można potwierdzić partycji po OTA");
  }
}

// ── NVS: zapisz tag przed flashowaniem (wywolane przed wykonajAktualizacjeOTA) ──
void otaSelfSetTag(const String &tag) {
  if (!otaSelfPrefsOpen(true)) return;
  s_otaSelfPrefs.putString("otaSelfTag", tag);
  s_otaSelfPrefs.putBool("otaSelfTrwa", true);
  s_otaSelfPrefs.end();
}

// ── NVS: wyczyść tag po nieudanym OTA ──
void otaSelfClearTag() {
  if (!otaSelfPrefsOpen(true)) return;
  s_otaSelfPrefs.remove("otaSelfTrwa");
  s_otaSelfPrefs.remove("otaSelfTag");
  s_otaSelfPrefs.end();
}

// ═════════════════════════════════════════════════════════════════════════════
// TASK OTA (Core 0, stos w DRAM — patrz komentarz przy tgTaskFn: flash-write
// wyłącza cache, stos w PSRAM = assert esp_task_stack_is_sane_cache_disabled)
// ═════════════════════════════════════════════════════════════════════════════
static void otaGithubTaskFn(void* pvParams) {
  const bool force = (pvParams != nullptr);

  esp_task_wdt_add(NULL);            // ten task karmi TWDT sam (timeout z setup(): 15s)
  s_progressPct = -1;
  otaSetLastError("");
  logPrintln("lvl=INFO tag=OTA-GH msg=\"Start task OTA\" force=" + String(force ? 1 : 0));

  // ── 1. najnowszy tag ──
  String tag, blad;
  if (!otaSprawdzNajnowszyTag(tag, blad)) {
    otaSetLastError(blad.c_str());
    logPrintln("lvl=WARN tag=OTA-GH msg=\"Blad sprawdzenia release\" err=" + blad);
    s_lastOk = false; s_lastFinishMs = millis();
    s_otaRunning = false; s_progressPct = -1;
    esp_task_wdt_delete(NULL);
    vTaskDelete(NULL);
    return;
  }
  strncpy(s_lastTag, tag.c_str(), sizeof(s_lastTag) - 1);
  s_lastTag[sizeof(s_lastTag) - 1] = '\0';
  logPrintln("lvl=INFO tag=OTA-GH msg=\"Najnowszy release\" tag=" + tag + " obecna=" + String(s_currentVer));

  // ── 2. porównanie semver (downgrade tylko z force) ──
  if (!force && otaPorownajWersje(tag, String(s_currentVer)) <= 0) {
    logPrintln("lvl=INFO tag=OTA-GH msg=\"Brak nowszej wersji - koncze bez flashowania\"");
    s_lastOk = true; s_lastFinishMs = millis();
    s_otaRunning = false; s_progressPct = -1;
    esp_task_wdt_delete(NULL);
    vTaskDelete(NULL);
    return;
  }

  // ── 3. wykonaj aktualizację (pobierz + flash) ──
  String errOut;
  if (!wykonajAktualizacjeOTA(tag, errOut)) {
    otaSetLastError(errOut.c_str());
    logPrintln("lvl=ERR tag=OTA-GH msg=\"Blad OTA\" err=" + errOut);
    otaCritLine(errOut.c_str());
    s_lastOk = false; s_lastFinishMs = millis();
    s_otaRunning = false; s_progressPct = -1;
    esp_task_wdt_delete(NULL);
    vTaskDelete(NULL);
    return;
  }

  // wykonajAktualizacjeOTA ustawia restartRequestedAt — loop() obsłuży restart
  esp_task_wdt_delete(NULL);
  vTaskDelete(NULL);
}

// ═════════════════════════════════════════════════════════════════════════════
// API MODUŁU
// ═════════════════════════════════════════════════════════════════════════════

bool otaGithubRequest(bool force, String &errOut) {
  if (s_otaRunning) {
    errOut = "OTA juz trwa";
    return false;
  }
  if (WiFi.status() != WL_CONNECTED) {
    errOut = "Brak polaczenia WiFi";
    return false;
  }
  s_otaRunning = true;

  // Stos 16KB w DRAM (MALLOC_CAP_INTERNAL) — wzór tgTaskFn: stos taska MUSI
  // być w DRAM, nigdy w PSRAM (flash-write wyłącza cache). TLS + HTTPUpdate
  // potrzebują głębszego stosu niż tgTask (12KB) -> 16KB z zapasem.
  static StaticTask_t otaTaskTCB;
  static uint8_t* otaStackBuf = nullptr;
  const uint32_t OTA_STACK = 16384;
  if (!otaStackBuf) {
    otaStackBuf = (uint8_t*)heap_caps_malloc(OTA_STACK, MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT);
  }
  if (otaStackBuf) {
    s_otaTaskHandle = xTaskCreateStaticPinnedToCore(
      otaGithubTaskFn, "otaGh", OTA_STACK, (void*)(force ? 1 : 0), 1,
      otaStackBuf, &otaTaskTCB, 0
    );
  } else {
    // Fallback — standardowy xTaskCreate (DRAM), jak fallback tgTask.
    xTaskCreatePinnedToCore(otaGithubTaskFn, "otaGh", OTA_STACK, (void*)(force ? 1 : 0),
                            1, &s_otaTaskHandle, 0);
  }
  if (s_otaTaskHandle == nullptr) {
    s_otaRunning = false;
    errOut = "Nie udalo sie stworzyc taska OTA (brak pamieci)";
    logPrintln("lvl=ERR tag=OTA-GH msg=\"Task OTA nie wystartowal - brak pamieci\"");
    otaCritLine("Task OTA nie wystartowal - brak pamieci");
    return false;
  }
  errOut = "";
  return true;
}

String otaGithubStatusJson() {
  String j = "{";
  j += "\\\"running\\\":"; j += s_otaRunning ? "true" : "false";
  j += ",\\\"progress\\\":"; j += String(s_progressPct);
  j += ",\\\"last_ok\\\":"; j += s_lastOk ? "true" : "false";
  j += ",\\\"last_finish_ms\\\":"; j += String((unsigned long)s_lastFinishMs);
  j += ",\\\"last_tag\\\":\\\""; j += s_lastTag; j += "\\\"";
  j += ",\\\"last_error\\\":\\\""; j += s_lastError; j += "\\\"";
  j += ",\\\"current\\\":\\\""; j += s_currentVer; j += "\\\"";
  j += "}";
  return j;
}

void otaGithubSetCurrentVersion(const char* version) {
  strncpy(s_currentVer, version ? version : "", sizeof(s_currentVer) - 1);
  s_currentVer[sizeof(s_currentVer) - 1] = '\0';
}

// ── walidacja czasowa nowej partycji (30 min, wzór Centrala Pieca) ──────────────────
// Po OTA partycja jest w stanie PENDING_VERIFY. Zapisujemy w NVS czas startu
// walidacji i tag. loop() (przez otaGithubCheckValidation()) co jakiś czas
// sprawdza czy minął OTA_VALIDATION_MS — jeśli tak, potwierdza partycję.
// Jeśli ESP się zrestartuje przed upływem czasu (WDT/panic), bootloader
// automatycznie cofa się na poprzednią partycję (stan wciąż PENDING_VERIFY).
static Preferences s_otaPrefs;  // NVS handle (otwarte raz, używane wielokrotnie)

static bool otaPrefsOpen(bool writeMode) {
  if (!s_otaPrefs.begin("ota_valid", writeMode)) {
    logPrintln("lvl=WARN tag=OTA-GH msg=\"Nie można otworzyć NVS ota_valid\"");
    return false;
  }
  return true;
}

void otaGithubStartValidation() {
  const esp_partition_t* running = esp_ota_get_running_partition();
  if (!running) return;
  esp_ota_img_states_t state = ESP_OTA_IMG_UNDEFINED;
  if (esp_ota_get_state_partition(running, &state) != ESP_OK) return;

  if (state == ESP_OTA_IMG_PENDING_VERIFY) {
    // Nowa partycja po OTA — rozpocznij walidację czasową.
    unsigned long startMs = millis();
    if (otaPrefsOpen(true)) {
      s_otaPrefs.putULong("start_ms", startMs);
      s_otaPrefs.putString("tag", s_lastTag[0] ? s_lastTag : "unknown");
      s_otaPrefs.end();
    }
    logPrintln("lvl=INFO tag=OTA-GH msg=\"Walidacja OTA rozpoczęta (PENDING_VERIFY)\" tag=\"" + String(s_lastTag) + "\" czas=" + String(startMs) + "ms valid_for=" + String(OTA_VALIDATION_MS / 1000UL) + "s");
  } else if (state == ESP_OTA_IMG_VALID) {
    // Partycja już potwierdzona — nic do roboty.
    logPrintln("lvl=INFO tag=OTA-GH msg=\"Partycja OTA już potwierdzona (VALID)\"");
  } else {
    logPrintln("lvl=INFO tag=OTA-GH msg=\"Partycja OTA w stanie nieoczekiwany\" state=\"" + String(state) + "\"");
  }
}

// loop(): sprawdza czy minął czas walidacji i jeśli tak — potwierdza partycję.
// Wołać regularnie w loop(). Bezpieczne do wywoływania co iterację (koszt
// to tylko odczyt NVS raz na OK_VALIDATION_CHECK_MS).
static unsigned long s_lastValidationCheckMs = 0;
#define OTA_VALIDATION_CHECK_MS 10000UL  // co 10 s sprawdzaj czas walidacji

void otaGithubCheckValidation() {
  unsigned long now = millis();
  if (now - s_lastValidationCheckMs < OTA_VALIDATION_CHECK_MS) return;
  s_lastValidationCheckMs = now;

  const esp_partition_t* running = esp_ota_get_running_partition();
  if (!running) return;
  esp_ota_img_states_t state = ESP_OTA_IMG_UNDEFINED;
  if (esp_ota_get_state_partition(running, &state) != ESP_OK) return;
  if (state != ESP_OTA_IMG_PENDING_VERIFY) return;  // nie ma czego walidować

  // Odczytaj czas startu walidacji z NVS.
  if (!otaPrefsOpen(false)) return;
  unsigned long startMs = s_otaPrefs.getULong("start_ms", 0);
  String tag = s_otaPrefs.getString("tag", "unknown");
  s_otaPrefs.end();

  if (startMs == 0) return;  // brak zapisanego startu — nic do roboty

  unsigned long elapsed = now - startMs;
  if (elapsed >= OTA_VALIDATION_MS) {
    // Czas walidacji minął — potwierdź partycję.
    if (esp_ota_mark_app_valid_cancel_rollback() == ESP_OK) {
      logPrintln("lvl=INFO tag=OTA-GH msg=\"Walidacja OTA zakończona pomyślnie — partcja potwierdzona (VALID)\" tag=\"" + tag + "\" czas=" + String(elapsed) + "ms");
      // Wyczyść flagę walidacji z NVS.
      if (otaPrefsOpen(true)) {
        s_otaPrefs.remove("start_ms");
        s_otaPrefs.remove("tag");
        s_otaPrefs.end();
      }
    } else {
      logPrintln("lvl=ERR tag=OTA-GH msg=\"esp_ota_mark_app_valid_cancel_rollback nie powiodl sie po walidacji\"");
      otaCritLine("esp_ota_mark_app_valid_cancel_rollback nie powiodl sie po walidacji OTA");
    }
  } else {
    unsigned long remaining = OTA_VALIDATION_MS - elapsed;
    logPrintf("lvl=INFO tag=OTA-GH msg=\"Walidacja OTA w toku\" tag=\"%s\" pozostalo_ms=\"%lu\"\n", tag.c_str(), remaining);
  }
}

// Ręczne potwierdzenie partycji (pomija pozostały czas walidacji).
void otaGithubConfirmNow() {
  const esp_partition_t* running = esp_ota_get_running_partition();
  if (!running) return;
  esp_ota_img_states_t state = ESP_OTA_IMG_UNDEFINED;
  if (esp_ota_get_state_partition(running, &state) != ESP_OK) return;
  if (state == ESP_OTA_IMG_PENDING_VERIFY) {
    if (esp_ota_mark_app_valid_cancel_rollback() == ESP_OK) {
      logPrintln("lvl=INFO tag=OTA-GH msg=\"Ręczne potwierdzenie partycji OTA (VALID)\"");
      if (otaPrefsOpen(true)) {
        s_otaPrefs.remove("start_ms");
        s_otaPrefs.remove("tag");
        s_otaPrefs.end();
      }
    } else {
      logPrintln("lvl=ERR tag=OTA-GH msg=\"Ręczne potwierdzenie OTA nie powiodl sie\"");
      otaCritLine("Ręczne potwierdzenie partycji OTA nie powiodl sie");
    }
  }
}

// JSON statusu walidacji OTA dla panelu/WS.
String otaGithubValidationStatusJson() {
  String j = "{\"validating\":false";
  const esp_partition_t* running = esp_ota_get_running_partition();
  if (running) {
    esp_ota_img_states_t state = ESP_OTA_IMG_UNDEFINED;
    if (esp_ota_get_state_partition(running, &state) == ESP_OK && state == ESP_OTA_IMG_PENDING_VERIFY) {
      if (otaPrefsOpen(false)) {
        unsigned long startMs = s_otaPrefs.getULong("start_ms", 0);
        String tag = s_otaPrefs.getString("tag", "unknown");
        s_otaPrefs.end();
        if (startMs > 0) {
          unsigned long elapsed = millis() - startMs;
          unsigned long remaining = (elapsed >= OTA_VALIDATION_MS) ? 0 : (OTA_VALIDATION_MS - elapsed);
          j = "{\"validating\":true,\"tag\":\"" + tag + "\",\"elapsed_ms\":" + String(elapsed) +
              ",\"remaining_ms\":" + String(remaining) + ",\"total_ms\":" + String(OTA_VALIDATION_MS) + "}";
        }
      }
    }
  }
  j += "}";
  return j;
}

// Czytelne info o wersji i OTA dla komendy Telegram /version (wzór Centrala Pieca).
// Pokazuje tylko wersję — sprawdzanie GitHub robi komenda /update.
String otaGithubVersionInfo() {
  String info = "📱 <b>Ryby LED</b>\n";
  info += "Wersja: <code>" + String(s_currentVer) + "</code>\n";
  return info;
}

void otaGithubConfirmPartition() {
  // Zachowywane dla wstecznej kompatybilności — teraz rozpoczyna walidację
  // czasową zamiast natychmiastowego potwierdzenia.
  otaGithubStartValidation();
}

void otaGithubRegisterEndpoints() {
  // GET /api/ota-status — stan OTA (panel WWW / WS / diagnostyka).
  webserialServer.on("/api/ota-status", HTTP_GET, [](AsyncWebServerRequest *request) {
    AsyncWebServerResponse *resp = request->beginResponse(200, "application/json", otaGithubStatusJson());
    resp->addHeader("Cache-Control", "no-store, max-age=0");
    lanAddReadCors(resp);
    request->send(resp);
  });

  // GET /api/ota-validation-status — status walidacji czasowej nowej partycji.
  webserialServer.on("/api/ota-validation-status", HTTP_GET, [](AsyncWebServerRequest *request) {
    AsyncWebServerResponse *resp = request->beginResponse(200, "application/json", otaGithubValidationStatusJson());
    resp->addHeader("Cache-Control", "no-store, max-age=0");
    lanAddReadCors(resp);
    request->send(resp);
  });

  // POST /api/ota-validation-confirm — ręczne potwierdzenie partycji (pomija pozostały czas).
  webserialServer.on("/api/ota-validation-confirm", HTTP_POST, [](AsyncWebServerRequest *request) {
    if (!httpCheckLocalAccess(request, /*requireTokenIfCrossOrigin=*/true)) {
      AsyncWebServerResponse *denied = request->beginResponse(
          403, "application/json", "{\"confirmed\":false,\"error\":\"Brak autoryzacji (wymagany Token komend)\"}");
      lanAddReadCors(denied);
      request->send(denied);
      return;
    }
    otaGithubConfirmNow();
    AsyncWebServerResponse *resp = request->beginResponse(200, "application/json", "{\"confirmed\":true}");
    lanAddReadCors(resp);
    request->send(resp);
  });

  // POST /api/ota-start[?force=1] — start aktualizacji (task na Core 0).
  // [4.7.4 S01.1] Ochrona przed cross-site triggerem OTA z obcej strony WWW:
  // żądanie spoza same-origin /terminal wymaga poprawnego nagłówka X-Cmd-Token.
  webserialServer.on("/api/ota-start", HTTP_POST, [](AsyncWebServerRequest *request) {
    if (!httpCheckLocalAccess(request, /*requireTokenIfCrossOrigin=*/true)) {
      AsyncWebServerResponse *denied = request->beginResponse(
          403, "application/json", "{\"started\":false,\"error\":\"Brak autoryzacji (wymagany Token komend)\"}");
      lanAddReadCors(denied);
      request->send(denied);
      return;
    }
    // [4.3.0] force z query (?force=1 — panel) albo z formularza POST (body).
    bool force = (request->hasParam("force") &&
                  request->getParam("force")->value() == "1") ||
                 (request->hasParam("force", true) &&
                  request->getParam("force", true)->value() == "1");
    String err;
    bool ok = otaGithubRequest(force, err);
    if (ok) {
      AsyncWebServerResponse *resp = request->beginResponse(
          202, "application/json",
          String("{\"started\":true,\"force\":") + (force ? "true" : "false") + "}");
      lanAddReadCors(resp);
      request->send(resp);
    } else {
      AsyncWebServerResponse *resp = request->beginResponse(
          409, "application/json",
          String("{\"started\":false,\"error\":\"") + err + "\"}");
      lanAddReadCors(resp);
      request->send(resp);
    }
  });
}
