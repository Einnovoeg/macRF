# Changelog

All notable changes to macRF are recorded here. The project follows semantic
versioning for the application bundle.

## Unreleased

### Added

- **A receive path anyone can check.** `macRF --receive <hz>` tunes the first
  radio there on the Spectrum screen and starts it, and `macRF --calibrate <hz>`
  measures the clock against that carrier and stores the result, both through the
  same model calls the buttons use. While a stream runs, a `stats` line goes to
  the system log every two seconds with the frequency actually handed to the
  tuner, the sample rate, the total samples read from the radio, the peak level,
  pilot lock, and the frames and peak the audio output has played. The counters
  come from the streaming thread and the render callback, so a stalled stream
  shows as a number that stops rising.
- **A private SoapySDR runtime.** `scripts/bundle-soapy-runtime.sh` copies
  libSoapySDR and the RTL-SDR/HackRF modules into
  `~/Library/Application Support/dev.macrf.receiver/soapy`, rewrites their
  paths to `@rpath` and signs them. The app loads that copy first, so it no
  longer needs access to the Homebrew volume to see a radio. On this Mac the
  Homebrew prefix sits on a removable volume, and macOS asked for permission
  again after every rebuilt (ad-hoc signed) binary.
- **Launch no longer touches the Homebrew volume.** The rtl_433 helper check
  and executable discovery moved to the ISM screen, which is where the helper
  is actually needed. No permission dialog appears on the radio screen.
- **Near-field readers that read cards**, on the RFID screen. One transport
  layer (`NearFieldTransport`) drives all four families: USB CCID/smart-card
  readers through CryptoTokenKit (ATR and UID), a Proxmark3 client (`hf 14a
  info`, `hf 15 info`, `hf mf rdbl`, `hf mf info`), a Chameleon Ultra over its
  documented serial frames (HF14A_SCAN) and a Flipper Zero through its CLI
  (`nfc detect`, then `rfid read`). Each row shows what that connection can do
  and says so when an operation is not supported.
- **Tag toolbox**: UID history, a saved-card database with compare (UID, chip
  and memory bytes), a memory dump where the reader supports it, default
  MIFARE Classic key checks, a magic-card check, and a raw command monitor
  with a hex log. Card operations run off the main thread with a deadline, so
  a silent reader or a wedged client reports an error instead of freezing the
  screen.
- **New app icon**: a lowercase `mac` wordmark with an antenna rising from the
  top of the `m`. The Apple logo is not used: it is Apple's trademark and an app
  icon that carries it would suggest Apple made or endorsed this app. The icon
  is drawn by `scripts/make-icon.swift`, so it can be regenerated.

- **Clock calibration** in Radios. Measure a known carrier (NOAA weather, WWV,
  CHU or a frequency you enter) and store one correction in parts per million for
  that radio. The correction is applied where the frequency is given to the
  hardware, so the tuner, the native decoders, the second radio, burst replay and
  transmit all land on the requested frequency. The panel reports the measured
  offset, the signal-to-noise ratio and the resolution of that capture, and it
  refuses a weak, empty or edge-of-window peak instead of storing a guess.
- **Rules and alerts** in a new Alerts section. Four rule types: an aircraft by
  ICAO address or callsign, an EAS/SAME header by county code or event code, a
  pager keyword, and an ISM device not seen in the last 24 hours. Each rule has
  its own quiet period, so one aircraft or one repeated page does not flood the
  log. Alerts are kept in an in-app log of the last 100 entries and stored across
  launches. A macOS notification is optional, asked for once from a button, and
  never replaces the log entry.
- **Export** for the data the app already holds. Aircraft tracks as CSV, JSON or
  GeoJSON (positions only, longitude first); the decoded message feed as CSV or
  JSON with the decoder fields kept together; and the signal log as CSV or JSON.
  Available from the new Export menu and from the Aircraft screen. Times are UTC
  in ISO 8601, and CSV follows RFC 4180 quoting. An empty dataset writes a valid
  file with a header or an empty collection, never a broken one.

### Fixed

- **Clock calibration no longer reads the radio's own DC spike.** A tuning centre
  carries a DC offset, and that spike is usually the strongest bin in the
  capture: the measurement found it and reported a perfect zero-ppm clock. The
  calibration capture now tunes 40 kHz above the reference so the carrier sits
  away from the centre, the bins around centre are left out of both the peak
  search and the noise floor, and the reading is moved back to the reference.
  The capture also runs at the radio's top gain, because an 18 dB signal-to-noise
  gate needs the gain a listening session does not. `--receive` and `--calibrate`
  now wait for the first enumeration, since tuning and measuring both need the
  radio's published ranges.
- **Clock calibration measures every capture it can.** A capture that was not
  an exact power-of-two multiple of the FFT size was refused outright; it now
  uses the largest FFT the capture can fill, so a short read still gives a
  reading instead of "no carrier found".
- **The channel decimator mixed I and Q.** One FIR filter ran both components
  through a shared delay line, so every demodulated signal was corrupted. This
  was invisible in the unit tests because they feed the demodulators directly;
  it broke audio in every mode and made RDS undecodable. The decimator now keeps
  one filter per component.
- **Audio decoders only ever saw one block.** APRS, POCSAG and SAME were handed
  the samples of a single 6.8 ms block, far shorter than a frame, so they could
  never decode live audio. The pipeline now collects the demodulated audio and
  decodes it in windows of 0.5 s, with a 1 s overlap and a flush after a quiet
  gap so a short burst still decodes.

### Changed

- **Reproducible release zip.** `scripts/package-app.sh` packs
  `build/macRF.app` with one fixed timestamp, stripped extended attributes and
  `zip -X -D -y`, so the same source always gives the same SHA-256. The old
  `ditto -c -k` zip changed on every rebuild even when the binary was identical.
- **Settings opens on the About panel.** The GitHub profile link used to sit at
  the bottom of the scrolling page, below the fold of the 680 × 660 window. The
  About panel now comes first, with the version, the SoapySDR state, the GitHub
  profile link and the platform and licence note; the other panels follow.
- **Each radio card shows its stored clock correction.** A "Clock" figure on the
  card reads the ppm stored for that radio, or "not set" when none was measured,
  with the measurement date and reference carrier in its tooltip.
- **macRF now opens on the Radios screen.** A plain launch lands where the
  attached radio, its capabilities and the second-radio job picker are, instead
  of Overview. `--section <name>` still opens any other screen.
- **The Second radio panel sits under the radio cards and scrolls itself into
  view** when the Radios screen first lays out, so its job picker is on screen at
  launch next to the primary receiver instead of one scroll below the fold.
- **The second radio can run any native decoder**, not only ADS-B. Pick ADS-B,
  APRS, POCSAG, RDS, EAS/SAME or RF burst analysis in Radios → Second radio, and
  the main receiver keeps its own task. The choice is remembered, a running job
  restarts on the new decoder, and a radio that cannot do the job is refused with
  the reason instead of starting something that cannot decode.

### Notes

- A correction is keyed by the radio's SoapySDR identity (driver and serial). Two
  identical radios without a serial share one entry.
- Alerts work only while macRF is running. An EAS rule matches the county codes
  the operator types.

## 1.0.0 — 2026-12-10

First public macOS release.

### Added

- Native SwiftUI receiver with live spectrum, waterfall, drag-to-tune, AM/NFM/WFM
  stereo, USB/LSB/CW, squelch, gain and bandwidth control.
- ADS-B 1090 MHz with native Mode S demodulation, CRC-24, CPR positions, MapKit
  map, aircraft list and a second-radio ADS-B engine.
- APRS/AX.25, POCSAG, RDS, SAME/EAS and AIS payload decoding.
- rtl_433 ISM device table and native sub-GHz OOK/FSK burst analysis with EV1527
  and PT2262 readings.
- Wi-Fi survey with channel occupancy and selected-SDR coverage checks.
- Bluetooth LE discovery, advertisement decoding, GATT browsing, beacon parsing
  and classic inquiry.
- RFID/NFC observation bands with near-field/far-field guidance and range-gated
  Tune SDR. Receive-only; no tag decoding or reader field.
- Broadcast television, DAB, weather-satellite, GPS L1 and HF presets with explicit
  capture-only or external-decoder labels.
- SigMF IQ recording, offline recording analysis, scanner and signal log.
- SoapySDR discovery, independent IOKit USB detection, published device profiles,
  live capability replacement, ESP-SDR profile and simulated enumeration coverage.
- Task-first workflow grid, grouped sidebar, search palette, tooltips, app icon,
  Settings licensing note and Buy Me a Coffee link.
- MIT license, third-party notices and a detailed limitations/help-wanted section.

### Known limitations

- SoapySDR and device modules are not bundled.
- AIS and ISM require separately installed helper programs.
- Television, DAB, APT/LRPT, GNSS, ACARS, UAT 978, DSC and TETRA are capture-only.
- RFID/NFC is observation only.
- Wi-Fi is a survey, not monitor mode or frame capture.
- Bluetooth is host-side; raw BLE PHY capture is not implemented.
- The second radio is currently dedicated to ADS-B.
- The app is ad-hoc signed and not notarized.
- The public snapshot does not include the author's test corpus.

### Fixed

- ESP-SDR enumeration now presents a stable ESP-SDR (ESP32-S31) identity instead
  of a firmware-dependent board label.
- Workflow cards distinguish a missing frequency range from insufficient bandwidth.
- The Settings support link is now in a fixed bottom inset, so it remains visible
  and   clickable at the normal Settings window size. The link opens the support page
  that is also listed in the README.

### Verification update — 2026-12-12

The `v1.0.0` release was refreshed with the receive-path fix, the clock
calibration fix, the alerts and export work, the near-field readers, the About
links and the redrawn app icon. The verified `macRF-1.0-macOS.zip` artifact has
SHA-256:

`5716eb5fe1da38b67e51bebabd53cf737f4e0fec8cb6813b48051d04cb7a30e1`

`swift test` ran 278 tests (the `SDRKitTests` and `macRFTests` suites) with 0
failures. The release build, app bundling and strict codesign verification
passed. On this Mac the release bundle tuned an RTL2832U to 99.3 MHz and played
WFM audio; see `docs/ARCHITECTURE.md` for the receive path.
