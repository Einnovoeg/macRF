# RFID and NFC observation

macRF has an **RFID / NFC** section. It is an observation view, not a card
reader: it tunes the selected SDR, shows the RF, and records IQ. It never
energizes a reader field, emulates a tag or reads tag memory.

## Families

| Family | Centre | Coupling | What a normal SDR can do |
|---|---:|---|---|
| LF RFID | 125 kHz | Magnetic near field | Only with LF coverage and a coil/probe; most RTL/HackRF-class radios cannot tune it |
| LF RFID / animal tags | 134.2 kHz | Magnetic near field | Same; a dedicated LF reader is the practical tool |
| HF RFID / NFC | 13.56 MHz | Magnetic near field | Needs HF coverage (direct sampling or an HF receiver) and a shielded loop/probe. Phones, Proxmark and NFC readers are the practical protocol tools |
| UHF RFID (EU) | 866.5 MHz | Far field | RTL-SDR/HackRF can observe reader/tag bursts; EPC Gen2 is **not** decoded |
| UHF RFID (US) | 915 MHz | Far field | Same; 902–928 MHz allocation |
| Active RFID | 433.92 MHz | Far field | RF Remote Studio can fingerprint a burst; identity is not decoded |
| Active RFID / RTLS | 2.44 GHz | Far field | Requires 2.4 GHz coverage; observation only |
| Microwave RFID | 5.8 GHz | Far field | Requires 5.8 GHz coverage; observation only |

## Capability gate

The **Tune SDR** button appears only when the selected radio's published tuning
range reaches that family. Covering the frequency is necessary but not
sufficient for LF/HF: those channels use magnetic induction, so a whip antenna
usually hears nothing. The screen labels near-field and far-field separately
rather than implying that a dongle can read every card.

## Decoding

macRF's RFID screen can also read a card with an attached reader. Every reader
family goes through one transport layer, so the screen behaves the same way for
all of them.

| Reader | Connection | Identify | Dump | Keys | Magic | Raw |
| --- | --- | --- | --- | --- | --- | --- |
| USB smart-card / NFC (CCID) | PC/SC through CryptoTokenKit | ATR and UID | — | — | — | APDU |
| Proxmark3 | installed client, `-c "<command>"` | `hf 14a info`, then `hf 15 info` | `hf mf rdbl` per block | `hf mf rdbl -k <key>` | `hf mf info` | — |
| Chameleon Ultra | USB serial, documented frames | `HF14A_SCAN` (2000) | — | — | — | command frames |
| Flipper Zero | USB serial CLI | `nfc detect`, then `rfid read` | — | — | — | line bytes |

Each row in the app shows exactly the operations in this table for the reader
that was found. An operation that the connection cannot do is disabled, with the
reason on hover. A silent reader, a bad frame or a client that does not answer
inside its time budget becomes an error line, not a fake card.

The tag toolbox on the same screen keeps a UID history, a saved-card database
with comparison (UID, chip, memory bytes), a memory dump view, a MIFARE Classic
default-key check, a magic-card check and a raw hex monitor.

No RFID/NFC protocol decoder is bundled. For tag protocols, use a dedicated
reader appropriate to the standard (for example ISO 14443/15693/NFC, EPC Gen2)
or a tool such as a Proxmark. macRF can supply the RF recording for analysis,
but it does not claim to recover credentials, keys or tag memory.

## ESP-SDR

ESP-SDR is an ESP32 raw-IQ receiver. macRF's device catalogue recognizes the
SoapyESPSDR driver as **ESP-SDR (ESP32-S31)**: receive-only, 2.15–2.8 GHz, and
4.8–6.0 GHz on ESP32-C5, with 20 MSa/s over USB and 40 MSa/s over Ethernet.
SoapyESPSDR currently documents Linux; macOS needs a compatible driver build.
The driver is not bundled, and macRF does not claim to have tested it on macOS
hardware.
