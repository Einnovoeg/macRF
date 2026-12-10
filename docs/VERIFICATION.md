# Hardware verification checklist

Everything in macRF is built from what the radio reports: no device, capability,
frame or decoded value is invented. The items below exercise the paths that need
a real radio and, where relevant, a licence. They are **untested-on-hardware**
unless the line says otherwise. Keep this list current when a path is checked.

## Untested on hardware

- [ ] **Two radios at once** — open a primary receiver and a second ADS-B radio
      from the Radios panel, then a second radio for the Studio. Confirm both
      decode independently and that stopping one releases only its own claim.
- [ ] **Live ADS-B frames** — tune the Aircraft section to 1090 MHz and confirm
      real aircraft appear on the map with real positions. The app must not fill
      the map without frames.
- [ ] **Soapy capability merge and transmit gate** — attach two different radios
      (for example HackRF and Airspy), open each, and confirm the published
      capabilities are replaced by measured ranges. Transmit must stay disabled
      unless the radio reports TX, the region/acknowledgement gate passes, and
      the capability is measured.
- [ ] **rtl_433 child output** — run a real ISM decode and confirm rows come
      only from the child's JSON, with install/unsupported-radio errors visible
      when the helper is missing or cannot open the radio.
- [ ] **AIS-catcher sessions** — run a real AIS-catcher and confirm
      multi-sentence AIVDM messages are reassembled, child stderr is shown
      verbatim, and stop/exit releases the helper.
- [ ] **Wi-Fi survey** — open Wi-Fi, grant Location access, press Scan, and
      confirm 2.4/5/6 GHz access points appear with the channel, width and RSSI
      macOS reports. Deny Location access and confirm the UI says names and
      BSSIDs are unavailable rather than inventing them.
- [ ] **High-band SDR tuning** — with a HackRF or another 2.4/5/6 GHz-capable
      radio, use Tune SDR on a 5 GHz access point and confirm the spectrum view
      reaches that channel. Select an RTL-SDR and confirm no SDR button appears
      for 2.4/5 GHz.
- [ ] **Bluetooth, scanner and Remote studio** — scan real BLE/classic devices,
      run a real scan list, and run the sub-GHz burst hunt on a second radio.
- [ ] **Transmit compliance flow** — with a licensed, TX-capable radio, confirm
      the acknowledgement gate, band/power checks and minimal disclaimer behave
      as tested in unit tests. No over-the-air transmission is performed by the
      automated checks.
- [ ] **Other SDR families** — repeat the capability merge, receive and record
      checks with Airspy, HackRF, SDRplay, LimeSDR/Pi, Pluto and USRP. The
      automated checks only had an RTL-SDR attached.

## Checked with an RTL-SDR (2026-12-02)

- [x] **Normal launch** — launch `build/macRF.app`, accept the first-run
      removable-volume permission, confirm the window becomes ready with
      "1 radio ready", then Quit from the macRF menu.
- [x] **Live IQ recording** — start the receiver, record for ~12 s, stop, and
      confirm `~/Documents/macRF Recordings/macRF-*.sigmf-{data,meta}` appears
      in the Recordings panel; quit and relaunch and confirm it reloads.
