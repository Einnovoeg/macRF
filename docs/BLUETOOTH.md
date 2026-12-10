# Bluetooth

macRF treats Bluetooth as a second receiver that already lives inside the Mac.
The SDR is not required for Bluetooth work: macOS exposes BLE through CoreBluetooth
and classic Bluetooth through IOBluetooth. Both are used directly, with no helper
process and no private framework.

## What it does

### Bluetooth LE

- **Discovery** — `CBCentralManager` scans for peripherals with duplicate reports
  enabled, so the RSSI history updates at advertisement rate instead of once per
  device.
- **Advertisement decoding** — every AD structure is parsed: flags, local name, TX
  power, appearance, 16/32/128-bit service UUIDs, solicited services, service data,
  manufacturer data, class of device and LE role.
- **Beacons** — iBeacon, AltBeacon, Eddystone-UID, Eddystone-URL, Eddystone-TLM,
  Eddystone-EID and Exposure Notification frames are recognised and their fields
  shown.
- **Signal** — rolling RSSI history with median, peak, floor and least-squares trend;
  a log-distance proximity estimate when the advertisement carries a reference power.
- **GATT** — explicit connect, service and characteristic discovery, read, and
  notification subscribe/unsubscribe. Values are decoded for common characteristics
  (battery, temperature, humidity, pressure, heart rate, strings) and shown as hex and
  printable ASCII alongside.
- **Classic** — IOBluetooth device inquiry for headsets, keyboards, speakers and
  hands-free units, plus the paired-device list, open and close connection.

### Tools

- **Channel map** — all 40 LE channels with their real frequencies. Advertising
  channels 37/38/39 are 2402/2426/2480 MHz; data channels skip those frequencies, so
  channel 11 is 2428 MHz. Any channel can be sent to the SDR tuner to look at
  occupancy and interference.
- **Raw decoder** — paste advertising data or a de-whitened link-layer PDU as hex.
  The PDU parser accepts an optional access address and CRC, and handles ADV_IND,
  ADV_DIRECT_IND, ADV_NONCONN_IND, SCAN_REQ, SCAN_RSP, CONNECT_IND, ADV_SCAN_IND and
  ADV_EXT_IND framing.
- **Address analyser** — normalises a 48-bit address and classifies public, random
  static, resolvable private, non-resolvable private or reserved from the top bits.
- **Range estimator** — log-distance path loss with adjustable TX power and path-loss
  exponent, plus the same zone labels used by the live device list.

## Architecture

```
Sources/SDRKit/Bluetooth        platform-independent, unit tested on Linux
  BLEAdvertisement.swift        AD parser, beacons, hex helpers
  BLEIdentifiers.swift          company/service/characteristic tables, GATT values
  BLEAddress.swift              address kinds, distance, RSSIHistory
  BLEChannelPlan.swift          40-channel map, CSA#1
  BLEAdvertisingPDU.swift       link-layer PDU parser

Sources/macRF
  BluetoothModel.swift          CoreBluetooth + IOBluetooth state and delegates
  BluetoothView.swift           dashboard, device detail, GATT browser, log
  BluetoothToolsView.swift      channel map, decoder, address, range tools
```

The parser and analysis layers have no CoreBluetooth or IOBluetooth imports, so
`swift test` exercises them on Linux. The app layer is macOS-only and activates
CoreBluetooth lazily when the Bluetooth section is first opened, which keeps the
permission prompt out of launch.

## Permissions

`Resources/Info.plist` includes `NSBluetoothAlwaysUsageDescription` and
`NSBluetoothPeripheralUsageDescription`. If access was denied, the Bluetooth screen
links directly to System Settings → Privacy & Security → Bluetooth. Classic inquiry
uses the same authorisation.

## Limits, stated honestly

- macOS hides the peer's BLE address from CoreBluetooth; the app receives a per-host
  `UUID` instead. The address analyser and raw PDU decoder are for addresses obtained
  elsewhere (a sniffer, a paste, or a classic inquiry).
- The Mac's controller receives **advertisements and GATT traffic**, not raw BLE
  packets. macRF does not claim an over-the-air BLE PHY sniffer. Tuning the SDR
  to an LE channel shows energy and interference; decoding the packets needs a
  dedicated sniffer and firmware that exposes them.
- Classic inquiry is a general discovery and can briefly compete with audio on the
  same controller. The UI says so before starting it.
- RSSI is a coarse measurement. The distance estimate is useful for "immediate /
  near / far", not for a tape measure. Random private addresses rotate by design and
  cannot be linked across rotations without the peer's identity resolving key.
- Connecting and reading characteristics is user-initiated. macRF never
  auto-connects to a discovered device.

## Tests

`Tests/SDRKitTests/BluetoothTests.swift` covers AD structure boundaries, iBeacon and
Eddystone frames, address classification, RSSI statistics, channel frequencies,
CSA#1 remapping, PDU framing (including little-endian addresses), GATT value decoding
and hex parsing. The SwiftUI/CoreBluetooth/IOBluetooth layer requires a Mac to compile
and a Bluetooth controller to exercise.
