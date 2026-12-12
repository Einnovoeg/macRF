# Decoder catalogue

Status is deliberately explicit. "Native" means SDRKit demodulates and decodes the
signal; "sidecar" means a helper process supplies the physical layer and macRF
parses or presents the payload; "capture" means macRF tunes and records while an
external application renders the result.

Every row below requires samples from an opened SoapySDR device. Nothing is decoded
from a recording or a simulated signal in the running app; the committed test
captures in `Tests/SDRKitTests/Fixtures` are reachable only from the test bundle.

## Helper tools (invoked as real subprocesses)

macRF releases the radio, launches these with the selected device's Soapy arguments,
parses their stdout and shows their stderr. A missing tool reports its install command;
nothing is substituted for its output.

| Tool | Install | Used for |
|---|---|---|
| rtl_433 | `brew install rtl_433` | ISM sensors, weather stations, remotes. Homebrew's build has RTL-SDR/file/rtl_tcp inputs only; non-RTL radios need a SoapySDR-enabled build, and macRF checks the binary before launching it |
| AIS-catcher | `brew install aiscatcher` | AIS physical layer, fed into the native AIVDM decoder |

## Implemented and tested

| Service | Where | Method | Bandwidth | Status |
|---|---|---|---|---|
| ADS-B 1090 MHz | 1085–1095 MHz | 2 µs PPM, CRC-24, CPR | ≥ 1.8 MHz | Native (encode + decode tests) |
| APRS | 144.390 NA / 144.800 EU | AFSK1200 → AX.25 → UI frames | 12.5 kHz | Native |
| POCSAG | VHF/UHF paging | FSK, BCH(31,21), numeric/alphanumeric | 12.5 kHz | Native |
| AIS | 161.975 / 162.025 MHz | AIVDM/AIVDO payload → position, static/voyage data, base stations, aids to navigation; multipart reassembly | 25 kHz | Payload native; PHY via AIS-catcher |
| RDS | 87.5–108 MHz | 57 kHz subcarrier: biphase, differential, CRC blocks, 0A/2A/4A groups | 200 kHz (WFM) | Native |
| SAME / EAS | 162.4–162.55 MHz | AFSK 520.83 baud, UART framing, ZCZC header | 12.5 kHz | Native |
| ISM sensors | 315/433/868/915 MHz | OOK/FSK devices via rtl_433 JSON, one table row per device | ~1 MHz | Sidecar (ISM devices screen) |
| Sub-GHz remotes and sensors | 300–950 MHz | Envelope burst isolation with hysteresis, pulse/gap timing, OOK vs FSK classification, repeat detection. EV1527/HS1527 (address + key) and PT2262 trinary (address/data) decode to bits and hex; unmatched OOK bursts report their timing histogram as unrecognised | ~2 MHz | Native |
| Weather satellite APT | 137.1–137.9 MHz | FM capture; image decoding external | 40 kHz | Capture |
| Broadcast TV | 470–700 MHz, 54–216 MHz | 6/7/8 MHz channel capture | ≥ 6 MHz | Capture |
| DAB / DAB+ | Band III 174–240 MHz | 1.54 MHz ensemble capture | ~1.6 MHz | Capture |
| GPS L1 | 1575.42 MHz | Spread spectrum capture | 2 MHz | Capture |
| HF utility | 0.1–30 MHz | AM/SSB/CW audio | 3 kHz | Audio only; RTTY/NAVTEX need an external decoder |
| SSTV | HF and 2 m | Audio capture; image decoding external | 3 kHz | Capture |
| RFID/NFC observation | LF 125/134.2 kHz, HF 13.56 MHz, UHF 865–868/902–928 MHz, 2.4/5.8 GHz | Tune and record IQ; near-field loop/probe for LF/HF. Card protocols come from an attached reader (PC/SC, Proxmark3, Chameleon Ultra, Flipper Zero) | See [RFID.md](RFID.md) | Observation plus reader-driven card reads |

Rows marked **Capture** or **Sidecar** have no in-app decoder, so the Decoders list
labels them "Capture only" or "External" and does not offer a checkbox. Enabling such
a feature cannot put anything in the feed: the feed only receives messages from the
native decoders above or from a helper process's parsed stdout. A missing or failing
helper is reported with its install command, its own stderr and its exit status.

### Sub-GHz burst decoding limits

The native burst analyzer needs raw IQ from a radio whose tuning range covers the
band and can deliver at least ~1 MHz; the planner picks such a radio or refuses with
the device-specific reason. EV1527 and PT2262 transmit the same 24 short/long pulse
pairs, so the air interface alone cannot prove which encoder produced a word. macRF
reports the EV1527 address/key reading, and adds the PT2262 trinary address/data
reading whenever the pulse pairs form legal trits. FSK bursts are detected by their
constant envelope and frequency shift, but their payload is not decoded. A burst that
matches no family is shown as "OOK, unrecognised protocol" or "FSK, unrecognised
encoding" with the measured pulse histogram. The low period that runs into the silence
after a press cannot be measured, so it is reported as unmeasured instead of being
given a typical width: macRF never pads a frame to make an unknown device look decoded.

## Bluetooth (host controller)

Bluetooth does not use the SDR. These rows are decoded from the Mac's own Bluetooth
controller and are documented here because they produce the same kind of structured
data as the radio decoders.

| Service | Where | Method | Status |
|---|---|---|---|
| BLE advertisements and beacons | 2.4 GHz, LE channels 37–39 | CoreBluetooth scan; native AD/iBeacon/AltBeacon/Eddystone parsing | Native (host) |
| BLE GATT | LE data channels | CoreBluetooth connect/read/notify; common values decoded | Native (host) |
| Classic Bluetooth | 2.4 GHz, BR/EDR | IOBluetooth inquiry and paired-device list | Native (host) |
| BLE channel occupancy | 2402–2480 MHz | SDR tunes an LE channel for energy/interference | Observation only |

Raw BLE packet capture is not claimed: the host controller delivers advertisements
and GATT traffic, not PHY frames. The raw AD/PDU tool decodes hex obtained elsewhere.

## Presets that are wired but have no dedicated decoder

These tune correctly and are labelled honestly in the interface:

- **UAT 978 MHz** — US ADS-B uplink; needs a UAT demodulator, not Mode S
- **ACARS** — 131.725 MHz AM; not decoded by macRF, record IQ and decode elsewhere
- **DSC** — marine channel 70; FSK, not voice
- **TETRA** — trunked and normally encrypted; control-channel observation only
- **LRPT** — Meteor digital images need an LRPT decoder
- **GOES HRIT** — needs a dish and an HRIT decoder
- **NAVTEX** — 518 kHz FSK; not decoded by macRF, record IQ and decode elsewhere

## Where macRF expands next

Ordered by usefulness per unit of work, and by what the hardware can actually support:

1. **DSC** on marine channel 70 — FSK with a well-documented message format, and a
   natural companion to AIS.
2. **ADS-B UAT** — a second US aeronautical link; needs its own PHY.
3. **Mode S Comm-B / DF20** — more aircraft state beyond extended squitter.
4. **POCSAG flex and FLEX** — the other large paging family.
5. **DMR / dPMR / NXDN** — land-mobile digital voice; defers to licensing and to the
   fact that much of it is encrypted.
6. **FT8 / FT4 / WSPR** — 15-second weak-signal modes; a decoder is a substantial but
   self-contained project.
7. **SSTV (Martin/Scottie)** — image decoding from demodulated audio.
8. **LRPT / HRIT** — weather imagery at higher resolution than APT.
9. **DVB-T transport stream** — requires a real demuxer; capture plus an external
   player is the honest interim.
10. **GNSS correlator** — satellite acquisition and navigation-message decoding.
11. **Encrypted services** — not attempted. Reception may be lawful; decryption of
    communications not intended for you generally is not, and the tools do not pretend
    otherwise.

## Adding a decoder

1. Implement the physical layer in `Sources/SDRKit/Decode`, returning `DecodedMessage`
   (and `AircraftTrack` if it is positional).
2. Add a `ReceiverFeature` case with its bandwidth and frequency requirement in
   `CapabilityEngine`.
3. Register the decoder in `ReceiverPipeline` so it runs only when selected and only
   when the radio can support it.
4. Add a deterministic test with a synthesised signal (or a captured vector) to
   `Tests/SDRKitTests`.
5. Add a preset to `ChannelLibrary` and a row to the table above.
