# Zgemma H8.2H — brak obrazu, `Can't open device ca0 (errno=16)`

**Status: ROZWIĄZANE 30.11.2026** (openATV 8.0.0-beta build 20260513, oscam-emu 598756 B, kernel 4.4.176, HiSilicon)

## Objaw

Kanały kodowane: obraz czarny. W logu OSCama przy **każdym** ECM:

```
(dvbapi) ERROR: Can't open device /dev/dvb/adapter0/ca0 (errno=16 Device or resource busy)
(ecm) dvbapiau (P: 1884:000000:0C2C:0515:0000: #ECM_L:8F #CW=...
```

Klucze przychodzą poprawnie (połówki CW zmieniają się parami co 12 s), reader zalogowany,
TCP do serwera 0,2 s — a obrazu nie ma.

## Przyczyna

W Linux DVB API klucz (control word) wpisuje się ioctlem `CA_SET_DESCR` **na urządzeniu CA**
(`/dev/dvb/adapter0/ca0`), nie na demukserze. Na tym dekoderze `ca0` jest zablokowane po stronie
sterownika — **żaden proces go nie trzyma** (sprawdzone w `/proc/*/fd`), a otwarcie zwraca `EBUSY`.
`ca1` i `ca2` otwierają się normalnie, tylko `ca0` nie.

Efekt: OSCam pobiera ECM przez `demux0` (dlatego widać `found` i klucze), ale **nie ma gdzie
wpisać klucza** → obraz czarny.

## Rozwiązanie — SoftCSA

openATV ≥ 7.6 potrafi odszyfrowywać programowo (libdvbcsa). OSCam przekazuje wtedy klucz do
enigma2 przez socket (extended CW API) i **`ca0` nie jest w ogóle potrzebne**.

```ini
[dvbapi]
enabled        = 1
au             = 1
pmt_mode       = 6
extended_cw_api = 1
boxtype        = dreambox
user           = dvbapiau
request_mode   = 1
```

Po zmianie **zrestartować dekoder** (nie tylko sam softcam) — enigma2 musi połączyć się od nowa.

### Dowód, że działa

```
(dvbapi) Client connected: 'Enigma2' (protocol version = 3)
```

Dodatkowo: `blad ca0` w logu = **0** (przy `pmt_mode = 6` OSCam w ogóle nie dotyka urządzenia CA).

## Co NIE pomogło (nie powtarzać)

| Próba | Wynik |
|---|---|
| `extended_cw_api = 2` (przy `pmt_mode = 0`) | ECM 33→36, ca0 41→45 — brak poprawy |
| `boxtype = pc` | ca0 zniknął, ale to tryb dla PC z tunerem USB — OSCam przestaje używać sprzętu dekodera; obraz nie wrócił |
| `boxtype = dreambox` (sam, przy `pmt_mode = 0`) | ca0 wraca przy każdym ECM |
| odczyt listy `boxtype` z napisów binarki | niewiarygodny — binarka jest spakowana; `types` pokazywał raz `pc`, raz nic |

## Diagnostyka (skrypty w tym katalogu)

```sh
dvb_diag.sh all        # kto trzyma /dev/dvb, czy ca0/ca1/ca2 się otwierają, wersja image, [dvbapi]
dvb_diag.sh ca         # tylko test otwarcia urządzeń CA
oscam_cfg_test.sh show # boxtype / pmt_mode / extended_cw_api / liczniki ECM i ca0
oscam_cfg_test.sh combo pmt_mode=6 extended_cw_api=1   # zmiana kilku ustawień, kopia + auto-powrót
oscam_cfg_test.sh revert                               # powrót do najstarszej kopii
```

## Zasady na przyszłość

1. Zmiana `[dvbapi]` → **restart dekodera**, nie tylko softcamu.
2. `Can't open device ca0` przy `pmt_mode = 0` = klucz nie ma jak dojść do sprzętu; nie ignorować.
3. `Can't open device ca0` przy `pmt_mode = 6` + `protocol version = 3` = **nieistotne** (droga przez SoftCSA).
4. Każda zmiana konfiguracji: kopia `.bak.HHMMSS` przed, auto-powrót po.
