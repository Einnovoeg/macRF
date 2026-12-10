# Wi-Fi survey

macRF's Wi-Fi section is a **CoreWLAN access-point survey**, not a monitor-mode packet tool.

## What it does

- Uses `CoreWLAN` to ask the Mac's own Wi-Fi interface for nearby access points.
- Groups results by 2.4, 5 and 6 GHz and shows the channel, width, RSSI, security
  mode and BSSID/SSID when macOS makes them available.
- Draws channel occupancy on the standard 20 MHz channel grid.
- Checks the selected SDR's published tuning range for each band. A high-band
  radio can be tuned to an access point's channel for an RF energy view.
- Leaves the Mac's Wi-Fi connection alone. It does not enable monitor mode,
  change the interface channel, inject frames or capture handshakes. macOS may
  perform its normal active scan; macRF only asks CoreWLAN for the survey result.

## Location permission

Since macOS Mojave, CoreWLAN gates SSID, BSSID and country-code values behind
Location Services. `Resources/Info.plist` includes both
`NSLocationUsageDescription` and `NSLocationWhenInUseUsageDescription`.

macRF does not request location updates and does not store or transmit a
location. If access is denied, the scan still returns channel and signal
information where CoreWLAN provides it, and the UI says that names and BSSIDs
are unavailable instead of calling every network hidden.

## SDR boundary

The Mac's Wi-Fi adapter and an SDR are different receivers:

- The Wi-Fi survey works without an SDR and reports what macOS can hear.
- An SDR view is limited by the selected radio's tuning range and sample rate.
  A HackRF One can tune 2.4 and 5 GHz, but a 20 Msps stream is still only a
  slice of the band. An RTL-SDR tops out below 2 GHz and gets no SDR button.
- Tuning an SDR to a Wi-Fi channel produces a spectrum/waterfall energy view.
  It does **not** demodulate 802.11, recover frames or capture credentials.

The code keeps these claims separate: the survey comes from `WiFiModel` and
CoreWLAN, while `AppModel.canTuneWiFi` gates the SDR action on
`DeviceCapabilities.canTune` and caps the requested width at the radio's sample
rate.

## Files

- `Sources/macRF/WiFiModel.swift` — CoreWLAN scan, permission state, pure channel
  arithmetic (`WiFiChannelPlan`) and the data model.
- `Sources/macRF/WiFiView.swift` — survey dashboard, occupancy chart and
  capability-gated tuning buttons.
- `Tests/macRFTests/WiFiSurveyTests.swift` — channel frequencies, 20 MHz grid
  counts and SDR-range gating.
