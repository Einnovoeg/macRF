# macRF

A wideband receiver for macOS. Most SDR software tunes a frequency and plays audio;
macRF treats the spectrum as a data source. Audio and a waterfall are there, but
the application is organised around what else is on the air: aircraft, ships, weather
satellites, pagers, sensors, remote controls, broadcast television and the raw shape of
a transmission.

Connect a HackRF One, an RTL-SDR, an Airspy, an SDRplay, a LimeSDR, a PlutoSDR,
an ESP-SDR (through SoapyESPSDR) or anything else SoapySDR can open. Use one, or use several at once: the primary radio
keeps its task while a second radio decodes ADS-B, and the UI understands what each
device can physically do.

The home screen is task-first. Start with aircraft, marine traffic, weather, sensors,
RF remotes, television or GNSS. Each card reports whether the selected radio can
reach the band, needs more bandwidth, needs an external helper, or is capture-only.
The rest of the app is grouped into Listen, Decode, Analyze, Transmit, Library and
Hardware in the sidebar.

## What it does

**Receiver**
- Live spectrum with drag-to-tune and a scrolling waterfall
- AM, NFM, WFM with stereo pilot and de-emphasis, USB, LSB, CW
- Squelch, gain, bandwidth and mode control per band plan
- Channel scanner with dwell and hold
- SigMF IQ recording (`.sigmf-data` + `.sigmf-meta`) with reveal-in-Finder and
  in-app analysis through the same spectrum, waterfall and decoder pipeline

**Data**
- **ADS-B** at 1090 MHz: native Mode S demodulation, CRC-24 validation, CPR position
  decoding, callsign/altitude/speed/track/squawk, MapKit map and aircraft list
- **APRS** at 144.390/144.800: AFSK1200, AX.25, position/weather/status parsing
- **POCSAG** paging: BCH correction, numeric and alphanumeric pages
- **RDS** at 87.5–108 MHz: programme identification, station name, RadioText,
  programme type, alternative frequencies and clock time, decoded from the 57 kHz
  subcarrier of the FM multiplex
- **SAME / EAS** at 162.4–162.55 MHz: NOAA Weather Radio headers decoded into
  originator, event, county codes, purge time and callsign
- **AIS**: AIVDM/AIVDO payload decoding for class A and B position reports, static
  and voyage data, base stations, aids to navigation and SAR aircraft, with
  multi-sentence payloads reassembled. Fed by AIS-catcher's stdout (macRF has no
  AIS physical-layer decoder of its own)
- **ISM / rtl_433**: a dedicated ISM devices section with 433.92/315/868.3/915 MHz
  band profiles, a live table (time, model, id, frequency, RSSI/SNR, modulation and
  decoded fields) fed by rtl_433's JSON, and honest empty/error states. The same
  frames also reach the unified feed
- **RF Remote Studio**: a native sub-GHz burst analyzer — adaptive noise floor with
  hysteresis, burst isolation, pulse/gap timing, OOK vs constant-envelope FSK
  classification, repeated-frame detection and bit reconstruction. EV1527/HS1527
  fixed codes decode to address, key, bits and hex; PT2262 trinary words also report
  their trit address/data when the pulses form legal trits. Anything else is labelled
  "OOK, unrecognised protocol" with its timing histogram instead of guessed bits.
  The studio asks `RadioPlanner` for a radio covering 300–950 MHz at ~2 MHz, so a
  second sub-GHz radio can hunt while the primary receiver keeps running. Captured
  patterns replay at the frequency they were measured on, on the radio that captured
  them, when that radio has a transmit path
- **NOAA APT** and **Meteor LRPT** presets with the honest requirement of an external
  image decoder
- **Broadcast television**: ATSC, DVB-T/T2, ISDB-T and DAB ensemble presets with the
  bandwidth explanation. macRF tunes and records IQ; no transport-stream demuxer is
  bundled, so viewing needs an external player fed from the SIGMF capture
- **UAT 978**, **DAB+**, **GPS L1**, **HF utility**, **SSTV** presets, and a channel
  library that says which entries are region-specific

**Export**
- Aircraft tracks: CSV, JSON and GeoJSON. GeoJSON writes one point per aircraft
  that has a decoded position, longitude first, so it opens in any map or GIS tool
- Decoded messages: CSV and JSON, with the decoder fields kept together
- Signal log: CSV and JSON, one row per channel heard
- Times are UTC in ISO 8601, numbers use a dot, and CSV follows RFC 4180 quoting.
  In the menu bar choose Export, or use the Export button on the Aircraft screen

**Rules and alerts**
- Watch for an aircraft by ICAO address or callsign, an EAS/SAME header for your
  counties or event codes, a pager keyword, or an ISM device not seen in the last
  24 hours
- Every match goes to the in-app alert log, which keeps the last 100 entries and
  survives a relaunch. A macOS notification is optional and is asked for once,
  from a button
- A rule repeats only after its quiet period: ten minutes for an aircraft, thirty
  for an EAS header, five for a page, a day for a device
- Rules read what the decoders produced, so the matching decoder must be running

**Wi-Fi survey**
- CoreWLAN access-point survey of 2.4, 5 and 6 GHz: SSID/BSSID when Location
  access permits it, RSSI, channel, channel width and security
- Channel-occupancy view on the standard 20 MHz grid, with per-band filtering
- Selected-SDR coverage check for each band. The SDR button appears only when the
  radio's published tuning range reaches that channel; an RTL-SDR is not presented
  as a 2.4/5 GHz receiver. Tuning shows RF energy, not decoded 802.11 traffic
- No monitor mode, frame injection or handshake capture

**RFID / NFC observation**
- LF 125/134.2 kHz, HF/NFC 13.56 MHz, UHF 865–868 and 902–928 MHz, active 433 MHz and 2.4 GHz, and microwave 5.8 GHz observation targets
- Explicit near-field vs far-field guidance: LF/HF need a loop or probe; UHF/microwave can be observed with an ordinary antenna when the selected radio covers the band
- Per-family **Tune SDR** gate from the selected radio's published range. macRF records/tunes IQ only; it does not energize a reader, emulate a tag, or decode tag memory. No RFID/NFC decoder is bundled
- **Near-field readers that read cards** through one transport layer: USB smart-card/NFC readers (ATR and UID over PC/SC), a Proxmark3 client (identify, block dump, default-key check, magic-card check), a Chameleon Ultra (documented serial frames, ISO 14443-A identify) and a Flipper Zero (CLI identify). Each row shows the operations that connection supports
- **Tag toolbox**: UID history, saved card database with compare, memory dump, MIFARE default-key check, magic-card check and a raw hex monitor

**Bluetooth**
- BLE discovery through CoreBluetooth with live RSSI history, rolling median/peak/floor
  and a proximity estimate
- Full advertisement decode: AD structures, flags, TX power, appearance, service data,
  manufacturer data, iBeacon/AltBeacon/Eddystone/Exposure Notification beacons
- Explicit GATT browsing, characteristic reads and notification subscriptions, with
  decoding for common battery, environmental and heart-rate characteristics
- Classic Bluetooth inquiry, paired-device list, connection open/close
- Tools: 40-channel LE map with SDR tune buttons, raw AD/PDU hex decoder, address
  classifier and path-loss range estimator

**Transmit (capable radios only)**
- CW, FM tone, AM tone, two-tone, chirp, noise
- Blocking checks are physical only: tuning range, TX coverage, sample rate
- Regulatory notes live once in Settings, not over the interface
- Burst replay from the Remote Studio, at the measured frequency and never at the tuner position

**Radios**
- SoapySDR discovery through a runtime bridge (no build-time dependency); install the
  module for your radio (`brew install soapyrtlsdr`, `soapyhackrf`, `soapyairspy`,
  `soapysdrplay3`, …)
- USB hardware is read from IOKit independently of SoapySDR, so a plugged-in dongle
  with a missing driver is reported by name with the exact formula to install instead
  of "no radio connected"
- `macRF --probe [--open]` prints SoapySDR enumeration, the USB match, and (with
  `--open`) a short live capture, for support and diagnostics
- Per-device capability model: tuning ranges, sample-rate ranges, ADC bits, channels,
  duplex, bias tee, antennas
- **Clock calibration**: measure a known carrier (NOAA weather, a time signal, or
your own choice) and store one correction in parts per million for that radio.
The tuner, every decoder and transmit use it. The panel reports the offset it
measured and the resolution that capture can support; a weak or missing carrier
produces no reading instead of a guess.
- Live capability merge the moment a radio opens
- Two radios at once: the primary keeps its task while the second radio runs any
  native decoder you choose (ADS-B, APRS, POCSAG, RDS, EAS/SAME or RF bursts)
- Hardware only: no virtual radio and no synthetic feed — if nothing is attached, the app says so

## Build

Requirements: macOS 14 or later, Xcode 15+ (Swift 6 toolchain), and optionally
SoapySDR for hardware.

```bash
swift build -c release
./scripts/build-app.sh
./scripts/package-app.sh   # optional: build the reproducible release zip
open build/macRF.app
```

`package-app.sh` writes `dist/macRF-1.0-macOS.zip` with fixed timestamps and no
extended attributes, so the same source produces the same SHA-256 as the
published asset. Plain `ditto` zips change on every rebuild.

SoapySDR is what opens a radio, so it is required for any reception. Install it plus
the module for your hardware:

```bash
brew install soapysdr soapyhackrf
# RTL-SDR: soapyrtlsdr · Airspy: soapyairspy · SDRplay: soapysdrplay3
```

macRF loads `libSoapySDR.dylib` at runtime, so no build-time dependency is needed.
If the library is missing, or no device enumerates, the Radios section says exactly
that and nothing else runs. There is no virtual receiver: every sample comes from
an attached radio, and **Radios → Test stream** opens the selected device and reports
the measured sample rate and level so you can confirm the hardware is streaming.

## Live data requires a radio

Every live decode, aircraft, waterfall row and audio sample in macRF comes from an
opened SoapySDR device. There is no signal simulator: with no radio attached, the UI
shows an empty state with the SoapySDR error and the install command rather than
generating anything.

The one offline path is **Recordings → Analyze**. It streams a SigMF capture in bounded
chunks through the same receiver pipeline, so its spectrum, waterfall and decoder
messages come only from the samples in that file. Nothing is invented when a capture
contains no valid frames.

For the optional helper decoders (real subprocesses, not built-in emulation):

```bash
brew install rtl_433 aiscatcher
```

Their paths are set in Settings → External decoders. Each helper takes exclusive
control of the radio while it runs: macRF stops its own stream, launches the tool
with the selected device's args, parses its stdout, and shows its stderr verbatim.
If a tool is missing, macRF finds it on PATH/Homebrew prefixes and otherwise reports
the path and the `brew install` command instead of substituting output. RTL-SDRs
are addressed the way rtl_433 expects (by index, not USB serial). Homebrew's
`rtl_433` has RTL-SDR, file and rtl_tcp inputs only, so it can only drive an
RTL-SDR; a HackRF or other radio needs an `rtl_433` build with SoapySDR enabled,
and macRF checks the installed binary's banner and says so instead of starting
something that cannot work.

## Tests

The author's test corpus is not part of this public app snapshot. The full local
tree contains `SDRKitTests` and `macRFTests`; the package manifest detects that
directory and only then adds the test targets. In the public snapshot, build the app
with `swift build -c release` and run `./scripts/build-app.sh`.

When the test corpus is present, it covers FFT/window/FIR/NCO correctness,
demodulators, ADS-B encode/decode and CPR, AX.25/APRS, POCSAG, AIS report types and
multipart assembly, RDS block coding and group decoding, SAME/EAS AFSK headers, OOK
timing, capability gating, scanning, transmit safety, the receiver pipeline, and
Bluetooth advertisement/beacon parsing, addresses, RSSI statistics, channel selection,
PDU framing and GATT value decoding. End-to-end tests push a real PPM-encoded Mode S
capture through the production `ReceiverPipeline`; negative cases assert that empty,
all-zero, noise-only, truncated and corrupted IQ produce zero decodes.

## What does not work yet

These are real limits, not hidden fallbacks:

- **macOS driver coverage.** SoapySDR is loaded at runtime and is not bundled. A
  plugged-in radio without its matching module cannot be opened. ESP-SDR needs a
  macOS-compatible SoapyESPSDR build; the upstream project currently documents Linux.
- **No AIS or ISM physical layer in-process.** AIS uses AIS-catcher and ISM uses
  rtl_433. Homebrew's rtl_433 accepts RTL-SDR, file and rtl_tcp inputs only, so a
  HackRF needs a SoapySDR-enabled rtl_433 build.
- **No television demuxer.** ATSC, DVB-T/T2, ISDB-T and DAB tune and record IQ, but
  the app does not render a transport stream. An external player or decoder is needed.
- **No GNSS correlator.** GPS L1 is a capture preset. It does not produce a fix.
- **Capture-only services.** NOAA APT, Meteor LRPT, GOES HRIT, SSTV, ACARS, UAT 978,
  DSC, NAVTEX and TETRA are not decoded in the app. The UI labels them honestly.
- **RFID/NFC is observation only.** LF/HF need a loop or probe. No reader field is
  transmitted, no card is emulated and no tag memory is decoded.
- **Wi-Fi is a survey.** CoreWLAN shows nearby access points and channel occupancy;
  it does not enter monitor mode, capture 802.11 frames or inject packets. SSID/BSSID
  visibility depends on macOS Location permission.
- **Bluetooth is host-side.** CoreBluetooth gives advertisements and GATT traffic,
  not raw BLE PHY frames. The SDR can show 2.4 GHz energy only.
- **Export writes what is in memory.** Aircraft, messages and the signal log
  live in the session (the signal log also persists); a long session keeps only
  its most recent entries, and nothing is exported automatically.
- **Alerts run only while macRF is running.** There is no background listener
  when the app is closed. An EAS rule matches the county codes you type; macRF
  does not look your county up from the receiver location.
- **Clock calibration needs a reference you can hear.** The correction is
  measured against a carrier that is on the air: without a steady one there is
  nothing to measure. A narrow carrier measures better than a wide FM station,
  and two identical radios that publish no serial share one stored correction.
- **Two radios, two native decoders.** Each physical radio has one owner, and the
  second radio can run any decoder that lives inside SDRKit. It cannot run audio
  (the speaker belongs to the primary receiver) or the rtl_433 helper, which takes
  the radio for itself. A capture-only service such as TV or GNSS still has no
  decoder to run on either radio.
- **Transmit is physically gated, not legally gated.** The app does not block a
  licensed or unlicensed operator, and it cannot measure radiated power or verify
  your licence. You are responsible for the law where you operate.
- **Local build only.** The app is ad-hoc signed and not notarized. Gatekeeper may
  require a right-click Open on another Mac.
- **No test corpus in this snapshot.** See the test note above.

### Help wanted

If you find a bug, please open an issue with the radio model, macOS version,
SoapySDR version, exact steps, and the `macRF --probe` output. Captures or recordings
that reproduce a bad decode are especially useful. Pull requests are welcome for
decoders, device profiles, macOS packaging, accessibility and documentation. Please
keep claims honest: a feature is not done until it is tested against real samples or
hardware, and the UI must say when a decoder is external or capture-only. A good
place to start is the [hardware validation checklist](#hardware-validation-checklist).

## Hardware validation checklist

Most decoders are proven only against synthesised signals in the test corpus, not
against a real transmission. One receive path is proven on a radio: live WFM
receive with spectrum, waterfall, pilot lock and audio on a Generic RTL2832U OEM
(Rafael Micro R828D tuner). That radio has no transmit path.

A row counts as proven only after a person runs it with the hardware in the
"Needs" column and sees the expected result. If you run one, please open an issue
with the row name, the radio, the helper version and what you saw. Earlier
hardware notes are in [docs/VERIFICATION.md](docs/VERIFICATION.md).

### Receive decoders (not yet proven on the air)

- [ ] **ADS-B at 1090 MHz.** Needs a radio that tunes 1090 MHz at 1.8 MS/s or
  more (an RTL-SDR at 2.4 MS/s is enough) and an antenna with a view of the sky
  near real aircraft. Pass: aircraft appear on the map and their positions move.
- [ ] **APRS at 144.390 / 144.800 MHz.** Needs a radio covering 2 m VHF at
  240 kS/s or more (RTL-SDR is enough) and real packet traffic in range. Pass: an
  AX.25 frame decodes to a position or status.
- [ ] **POCSAG paging.** Needs a radio covering the paging band (for example
  153 MHz or 433/466 MHz) at 240 kS/s or more and a real pager signal. Pass: a
  numeric or alphanumeric page appears in the feed.
- [ ] **RDS on FM broadcast.** Needs a radio with WFM at 1 MS/s or more
  (RTL-SDR is enough) and an FM station that sends RDS. Pass: station name,
  RadioText or programme type appears.
- [ ] **SAME / EAS at 162.4–162.55 MHz.** Needs a radio covering 162 MHz at
  240 kS/s or more and a NOAA Weather Radio station that sends a SAME header (a
  weekly test is enough). Pass: originator, event, county codes, purge time and
  callsign appear.
- [ ] **ISM sensors through rtl_433.** Needs the `rtl_433` helper, an RTL-SDR
  (Homebrew build) or a SoapySDR-enabled `rtl_433` build for any other radio,
  and a real 315/433/868/915 MHz sensor, weather station or remote in range.
  Pass: table rows come from the helper's JSON with model, id and fields.
- [ ] **AIS through AIS-catcher.** Needs the `aiscatcher` helper, a radio the
  helper can open (RTL-SDR or a SoapySDR build of AIS-catcher), and real vessel
  traffic in range. Pass: vessel position, MMSI and static data appear, with
  multi-sentence AIVDM messages reassembled.
- [ ] **Sub-GHz RF burst analysis (Remote Studio).** Needs a radio covering
  300–950 MHz at about 2 MS/s or more and a real EV1527/PT2262 remote; FSK
  classification also needs a real FSK remote. Pass: the burst is isolated,
  timings match the remote, and the address and key match the known code.
- [ ] **Clock calibration.** Needs a radio and a steady carrier you can hear
  (NOAA weather radio, WWV, CHU or a known station), ideally narrow. Pass: the
  panel reports a ppm value with its resolution and the stored correction moves
  the tuner onto the carrier.
- [ ] **SigMF record and Analyze.** Needs a radio and a short recording; Analyze
  itself needs no radio. Pass: the file reloads after relaunch, and Analyze shows
  the same spectrum, waterfall and messages from the file alone.
- [ ] **Alerts and notifications.** Needs live decoder output from the rows
  above plus the macOS notification prompt. Pass: a matching rule writes to the
  alert log, repeats only after its quiet period, and a granted notification
  arrives alongside the log entry.
- [ ] **Two radios at once.** Needs two physical radios (for example RTL-SDR plus
  HackRF). Pass: the primary keeps its task while the second radio runs a native
  decoder, and stopping one releases only its own claim.
- [ ] **Other SDR families.** Needs the actual radio and its SoapySDR module:
  HackRF (`soapyhackrf`), Airspy (`soapyairspy`), SDRplay (`soapysdrplay3`),
  LimeSDR, PlutoSDR, USRP or ESP-SDR. Pass: discovery by name, open, Test stream
  and live receive work, and the capability panel shows measured ranges.

### Transmit paths (none proven on hardware)

Every transmit row needs a radio with a real transmit path (HackRF One, LimeSDR,
PlutoSDR, USRP or another TX-capable SoapySDR device), a valid licence or a
licence-free band for the chosen frequency, and a second receiver or a spectrum
analyzer to see the signal. An RTL-SDR, Airspy or SDRplay cannot transmit.

- [ ] **Transmit gate.** Needs a TX-capable radio. Pass: after the Settings
  acknowledgement, transmit becomes available only when the radio reports TX and
  the frequency is inside its published range; a non-TX radio stays blocked.
- [ ] **CW, FM tone, AM tone, two-tone, chirp and noise.** Needs a TX radio and a
  second receiver or analyzer on a dummy load or short antenna. Pass: each
  waveform appears at the set frequency, and deviation, bandwidth and shape match
  the chosen waveform and power.
- [ ] **Burst replay from Remote Studio.** Needs a TX-capable radio covering the
  captured band and a saved burst; use a device you own or are allowed to test.
  Pass: the replayed pulses match the captured pattern on a second receiver and
  the replay lands at the measured frequency.
- [ ] **Clock calibration on transmit.** Needs a TX radio with a stored
  correction and a second receiver or analyzer. Pass: the measured offset at the
  second receiver matches the corrected frequency.

### Capture-only presets (need a radio plus an external decoder)

These have no in-app decoder. Pass means the tune, bandwidth and SigMF capture
work with the right radio, and an external tool can play or decode the file.

- [ ] **Broadcast TV (ATSC, DVB-T/T2, ISDB-T).** Needs a radio that sustains
  6, 7 or 8 MHz of bandwidth (HackRF, PlutoSDR or LimeSDR; an RTL-SDR at
  3.2 MS/s is too narrow), an antenna and an external player.
- [ ] **DAB / DAB+.** Needs a radio at about 1.6–2 MS/s or more in Band III
  (174–240 MHz) and an external decoder.
- [ ] **NOAA APT and Meteor LRPT.** Needs a radio covering 137 MHz with a
  suitable satellite antenna (LRPT needs a wider span, about 140 kHz or more)
  and an external image decoder.
- [ ] **GPS L1.** Needs a radio covering 1.57542 GHz at 2 MS/s or more and an
  antenna with sky view. Capture only: macRF does not produce a fix.
- [ ] **HF utility, NAVTEX and SSTV.** Needs an HF-capable radio covering
  0.1–30 MHz (HackRF starts at 1 MHz, so lower bands need an HF radio or
  upconverter) and an external decoder.
- [ ] **GOES HRIT.** Needs a dish or L-band antenna, a radio covering about
  1.69 GHz and an external decoder.
- [ ] **UAT 978, ACARS, DSC and TETRA.** Needs a radio covering the band
  (978 MHz, 131.725 MHz, channel 70 at 156.525 MHz, 380–470 MHz) and an external
  decoder.

### Host-side and near-field hardware (not SDR)

- [ ] **Near-field readers.** Needs a USB PC/SC smart-card or NFC reader, a
  Proxmark3, a Chameleon Ultra or a Flipper Zero, and a real card or tag. Pass:
  UID/ATR or identify output appears, and unsupported operations are reported.
- [ ] **RFID / NFC observation.** LF and HF need a loop or probe and a radio
  covering the band (125 kHz usually needs LF coverage or an upconverter; a
  HackRF starts at 1 MHz but covers 13.56 MHz); UHF 865–928 MHz works with an
  RTL-SDR; 2.4/5.8 GHz needs a high-band radio. Pass: IQ records at the target
  frequency and no field is transmitted.
- [ ] **Wi-Fi survey and high-band tuning.** Needs macOS Location permission for
  names and BSSIDs, and a 2.4/5/6 GHz-capable radio (HackRF, PlutoSDR or
  LimeSDR) for the SDR tune button. Pass: nearby access points appear, and an
  RTL-SDR shows no SDR tune button for those bands.
- [ ] **Bluetooth.** Needs the Mac's Bluetooth controller and nearby devices;
  the 2.4 GHz SDR energy view needs a high-band radio. Pass: advertisements,
  RSSI history and GATT reads show real devices only.

## Layout

```
Sources/SDRKit        platform-independent DSP, decoders, devices, engine
Sources/macRF         SwiftUI application (macOS 14+)
Sources/CSoapyBridge  dlopen bridge to SoapySDR
Resources/            Info.plist and app icon
scripts/              release app bundler
docs/                 architecture, decoder catalogue, legal notes
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
[docs/DECODERS.md](docs/DECODERS.md), [docs/BLUETOOTH.md](docs/BLUETOOTH.md),
[docs/WIFI.md](docs/WIFI.md), [docs/RFID.md](docs/RFID.md) and [docs/LEGAL.md](docs/LEGAL.md).

## Release 1.0

- Release: [v1.0.0](../../releases/tag/v1.0.0)
- Asset: `macRF-1.0-macOS.zip`
- SHA-256: `5716eb5fe1da38b67e51bebabd53cf737f4e0fec8cb6813b48051d04cb7a30e1`

The asset is an ad-hoc signed app bundle. Download it, unzip it, and read
[What does not work yet](#what-does-not-work-yet) before you connect a radio.

## Support

If macRF is useful to you, you can buy me a coffee:

<https://buymeacoffee.com/einnovoeg>

## License

macRF is released under the MIT License. See [LICENSE](LICENSE). External helper
tools are installed separately and keep their own licenses; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Legal

Reception is broadly lawful; transmitting requires the appropriate licence or a
licence-free allocation, and intercepted communications must not be disclosed.
macRF does not police that for you and does not hide capabilities behind warnings.
One acknowledgement in Settings enables transmit; the region note is there for reference.
This is not legal advice.
