# Changelog

All notable changes to macRF are recorded here. The project follows semantic
versioning for the application bundle.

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
  and clickable at the normal Settings window size. Clicking it opens
  <https://buymeacoffee.com/einnovoeg>.

### Verification update — 2026-12-10

The `v1.0.0` release was refreshed after the Settings layout fix. The verified
`macRF-1.0-macOS.zip` artifact has SHA-256:

`cf2c5f168f074347604d8374b31ed864bc40fadb6cdb7f8a41c3e738a3e52e8c`

Core tests: 185 passed. App tests: 30 passed. Release build and strict codesign
verification passed.
