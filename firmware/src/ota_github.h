#pragma once
// ════════════════════════════════════════════════════════════════════════════════════════
// ota_github.h — [4.1.0 OTA-GITHUB] Etap 1 planu upgrade (docs/02_PLAN_UPGRADE)
// ═════════════════════════════════════════════════════════════════════════════════════════
// OTA przez GitHub Releases — port 1:1 sprawdzonego mechanizmu z Centrali
// Pieca (main_centrala.cpp: sprawdzNajnowszaWersjeGithub / porownajWersje /
// wykonajAktualizacjeOTA), zaadaptowany do architektury Ryb:
//\
//   - cały ruch sieciowy OTA żyje we WŁASNYM tasku na Core 0 (reguła projektu:
//     sieć tylko na Core 0), stos w DRAM (flash-write wyłącza cache -> stos
//     w PSRAM byłby błędem, patrz komentarz przy tgTaskFn),
//   - wyzwalacze: POST /api/ota-start (panel), komenda /update (Telegram),
//     komenda "update" (Firebase /aquarium/commands) — wszystkie prowadzą do
//     otaGithubRequest(), które tylko startuje task (nie blokuje wywołującego),
//   - anty-rollback z WALIDACJĄ CZASOWĄ (wzór Centrala Pieca):
//     po OTA partycja jest w stanie PENDING_VERIFY. Urządzenie musi poprawnie
//     pracować przez OTA_VALIDATION_MS (domyślnie 30 min) bez błędu krytycznego,
//     dopiero wtedy partycja jest potwierdzona (mark_app_valid_cancel_rollback).
//     Jeśli ESP się zrestartuje przed upływem czasu (WDT, panic), bootloader
//     automatycznie cofa się na poprzednią partycję.
//   - semver: porównanie MAJOR.MINOR.PATCH, nie leksykograficzne (port
//     FIX-OTA-DOWNGRADE z Centrali); downgrade tylko z force=1.
//
// Moduł celowo SAMODZIELNY: jedyny styk z Ryby_LED_fi_S3.cpp to 1 include,
// wywołania w setup()/loop() i po jednej gałęzi w parserach Telegram/Firebase/WS.
// ════════════════════════════════════════════════════════════════════════════════════════
#include <Arduino.h>

// Czas walidacji nowej partycji przed potwierdzeniem anty-rollback (ms).
// Domyślnie 30 minut — w tym czasie ESP musi pracować bez błędu krytycznego.
// Po upływie tego czasu otaGithubCheckValidation() potwierdza partycję.
#ifndef OTA_VALIDATION_MS
#define OTA_VALIDATION_MS (30UL * 60UL * 1000UL)  // 30 minut
#endif

// setup(): jeśli poprzedni boot zakonczyl sie aktualizacja OTA, sprawdź czy
// należy potwierdzić partycję (wzór Centrala Pieca: potwierdzPartycjeJesliCzeka()).
// Jeśli otaSelfTrwa == true w NVS i partycja w stanie PENDING_VERIFY -> potwierdź natychmiast.
void potwierdzPartycjeJesliCzeka();

// setup(): jeśli poprzedni boot zakonczyl sie aktualizacja OTA, rozpocznij
// walidację czasową zamiast natychmiastowego potwierdzenia. Partycja zostaje
// w stanie PENDING_VERIFY przez OTA_VALIDATION_MS. Wołać WCZEŚNIE w setup().
void otaGithubStartValidation();

// [kompatybilność wsteczna] Rozpoczyna walidację czasową (zastępuje stare
// otaGithubConfirmPartition(), które natychmiast potwierdzało partycję).
void otaGithubConfirmPartition();

// loop(): sprawdza czy minął czas walidacji i jeśli tak — potwierdza partycję
// (esp_ota_mark_app_valid_cancel_rollback). Wołać regularnie w loop().
void otaGithubCheckValidation();

// Ręczne potwierdzenie partycji (np. przez endpoint API /api/ota-validation-confirm).
// Pomija pozostały czas walidacji i od razu oznacza partycję jako ważną.
void otaGithubConfirmNow();

// JSON statusu walidacji dla panelu/WS: czy trwa, ile zostało ms, tag.
String otaGithubValidationStatusJson();

// Czytelne info o wersji i OTA dla komendy Telegram /version (wzór Centrala Pieca).
String otaGithubVersionInfo();

// setup(): podaj wersję bieżącą (FW_VERSION) do porównań semver.
void otaGithubSetCurrentVersion(const char* version);

// URL do GitHub API (releases/latest).
const char* otaGithubApiUrl();

// URL do pobrania firmware.bin dla danego tagu.
const char* otaGithubDownloadUrl(const String &tag);

// Ustawia opis ostatniego błędu OTA.
void otaSetLastError(const char* msg);

// setup(): zarejestruj endpointy GET/POST /api/ota-* na webserialServer
// (po wszystkich innych .on(), przed begin()).
void otaGithubRegisterEndpoints();

// Sprawdź najnowszy tag na GitHub (bez pobierania binarki). Zwraca tag w tagOut.
bool otaSprawdzNajnowszyTag(String &tagOut, String &bladOut);

// Porównanie wersji semver (MAJOR.MINOR.PATCH). Zwraca >0 gdy a NOWSZA niz b,
// 0 gdy identyczne, <0 gdy a STARSZA niz b.
int otaPorownajWersje(const String &a, const String &b);

// Żądanie startu OTA (nieblokujące). force=true -> flash nawet gdy tag nie
// jest nowszy (downgrade/reinstall). Zwraca false gdy OTA już trwa albo
// nie udało się stworzyć taska (szczegóły w errOut).
bool otaGithubRequest(bool force, String &errOut);

// Wykonaj aktualizację OTA (pobierz + flash) dla podanego tagu.
// Nie sprawdza wersji — to robi wywołujący. Zwraca true przy sukcesie.
bool wykonajAktualizacjeOTA(const String &tag, String &errOut);

// Zapisz tag do NVS przed flashowaniem (odpowiednik otaSelfTag w Centrali).
void otaSelfSetTag(const String &tag);

// Wyczyść tag z NVS po nieudanym OTA.
void otaSelfClearTag();

// JSON statusu OTA dla panelu/WS: stan taska, postęp, ostatni tag/wynik/błąd.
String otaGithubStatusJson();
