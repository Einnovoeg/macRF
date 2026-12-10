# Architecture

macRF is split so that everything testable runs without a Mac or a radio.

```
┌──────────────────────────────────────────────────────────────┐
│  macRF.app (SwiftUI, macOS 14+)                              │
│  sidebar · tuner · spectrum · map · decoders · studio · TX   │
└───────────────┬──────────────────────────────────────────────┘
                │ AppModel (@MainActor)
┌───────────────▼──────────────────────────────────────────────┐
│  RadioEngine (one per radio, own Thread)                     │
│   ├─ tap ──────────────► RecordingSink → IQRecorder (SigMF)  │
│   └─ ReceiverPipeline                                        │
│        channelise → demodulate → decode → publish update     │
└───────────────┬──────────────────────────────────────────────┘
                │ IQSource protocol
┌───────────────▼──────────────────────────────────────────────┐
│  SoapyIQSource ──► CSoapyBridge (dlopen) ──► SoapySDR        │
│  (no virtual radio: IQ only ever comes from hardware)        │
└──────────────────────────────────────────────────────────────┘
```

## SDRKit

`SDRKit` has no AppKit, no SoapySDR and no I/O assumptions beyond Foundation.

- `Core` — `IQSample`, signal math, ring buffers
- `DSP` — FFT, windows, FIR, NCO, frequency discriminator, spectrum and waterfall
- `Demod` — AM/NFM/WFM stereo/SSB/CW, de-emphasis, stereo pilot recovery
- `Decode` — ADS-B, APRS/AX.25, POCSAG, AIS, OOK analyzer, unified messages
- `Bluetooth` — AD/beacon parser, identifier tables, GATT value decoder, address
  classification, RSSI history, 40-channel plan and CSA#1
- `Devices` — capability catalogue, SoapySDR-independent device descriptors
- `Radio` — band plan, channel library, scanner
- `TX` — waveform plans, physical validation, synthesis
- `IO` — SigMF recorder
- `Engine` — `ReceiverPipeline` (channelise → demod → decode) and `RadioEngine`

## Pipelines and threads

`RadioEngine` owns one `Thread`. It reads blocking IQ blocks from its source, offers
each block to the optional tap, processes it, writes audio into a ring buffer and
delivers a throttled `EngineUpdate` (~20 Hz) on the main queue. Decoders see every
block; the UI sees a summary. Failures arrive through `onFailure` rather than being
swallowed.

`ReceiverPipeline` channelises to the demodulator's intermediate rate, runs the
selected decoder set, and returns decoded messages, aircraft snapshots and OOK bursts
together with the spectrum frame and signal level. RDS is decoded from the composite
`multiplex` the WFM demodulator returns, because the 57 kHz subcarrier is not in the
L/R audio; SAME/EAS is decoded from the NFM audio stream. Both run only while their
decoder is enabled.

## Device capabilities

`DeviceCatalog` carries published specifications for common radios. That is enough to
explain a device before it is opened and to gate UI features. When a SoapySDR device
opens, `SoapyIQSource` queries live frequency and sample-rate ranges and merges them
over the catalogue values. `CapabilityEngine` answers "can this radio do X" with
`available`, `limited(reason)` or `unavailable(reason)`, so the UI can disable a
decoder and say exactly why rather than failing later.

Transmit gating uses the same model: `TransmitSafety` blocks only what the hardware
cannot do (no TX channel, frequency outside TX coverage, sample rate unsupported) and
returns advisories for licensing and power.

## Two radios

Each `RadioEngine` owns an independent source and thread. The primary engine follows
the tuner. The secondary engine runs a task placed by `RadioPlanner`, which evaluates
each free radio's published tuning range, bandwidth and converter against the task and
refuses with the specific failing reason when nothing qualifies. An explicit
assignment is honoured only if that radio can do the job. A radio whose identity has
no published profile stays eligible, labelled "capabilities unknown until SoapySDR
opens it" rather than being given invented ranges. Audio is taken from the primary
only. Both feeds merge into the same message and aircraft stores, which is why the
second radio's aircraft appear on the map without stealing the main display. Merging
is per source: a new snapshot replaces only that radio's aircraft, every item keeps
the radio that heard it, and stopping one engine removes only that engine's traffic.

A physical SDR is owned by one engine at a time. The primary, secondary and Remote
Studio each claim their device; a claim on a device another slot holds is refused
with that slot's name, and selecting a radio stops any second engine using it, so the
same dongle is never opened twice.

Because the SDR is a single-owner resource, external helpers (rtl_433, AIS-catcher)
stop the primary stream before launching. This is stated in the UI rather than silently
producing an empty feed. Their stdout is parsed into the unified message feed and their
stderr is shown verbatim in the Decoders section; a missing executable produces the
path plus its install command, never substitute packets.

## Honest state

Live spectrum, audio, messages, aircraft and bursts come from `EngineUpdate`s produced
by a `RadioEngine` reading an opened `SoapyIQSource`. The receiver location starts
unset; it is entered by the operator in Settings and is used only for range/bearing and
for map centring, so no coordinates are assumed on the operator's behalf.

There is one deliberate offline path: **Recordings → Analyze** streams a SigMF capture
through the same `ReceiverPipeline` and labels the result as recording analysis, not
live reception. It cannot invent packets; decoder output still comes only from frames
in the file.

The committed IQ capture used by `RealCaptureTests` and its offline reader live in
`Tests/SDRKitTests` only. They are compiled into the test bundle, not the app.

## Bluetooth

Bluetooth is independent of the SDR. `Sources/macRF/BluetoothModel.swift` owns a
`CBCentralManager` for LE discovery and GATT, and an `IOBluetoothDeviceInquiry` for
classic discovery. Both are created lazily when the Bluetooth section opens, so
launch does not request permission. Parsing and analysis live in
`Sources/SDRKit/Bluetooth`, which has no Apple framework imports and is tested on
Linux; the app layer only supplies observations and performs user-initiated GATT
operations.

CoreBluetooth exposes decoded advertisements and GATT traffic, not raw over-the-air
packets. The SDR can show energy on a 2.4 GHz channel, but an actual BLE PHY sniffer
is a different tool with different firmware. macRF states that boundary rather
than implying packet capture it cannot do. See [BLUETOOTH.md](BLUETOOTH.md).

## Wi-Fi survey

Wi-Fi is independent of the SDR. `Sources/macRF/WiFiModel.swift` uses CoreWLAN to ask
the Mac's own interface for nearby access points, and maps their channels with the pure
`WiFiChannelPlan` helper. SSID/BSSID visibility is controlled by macOS Location
Services; the app shows that limitation rather than inventing names. CoreWLAN is never
put into monitor mode and no frames are captured.

The survey and the SDR are kept separate. `AppModel.canTuneWiFi` checks the selected
radio's published receive range, and `tuneWiFi` caps the requested channel width at its
sample rate. Tuning a high-band SDR to a Wi-Fi channel is an RF energy view, not 802.11
decoding. See [WIFI.md](WIFI.md).

## Transmit path

`TransmitPlan` describes frequency, waveform, deviation, tone, amplitude, duration and
an optional measured pulse train. Every route — the Broadcast panel and a replayed
burst — builds a plan and authorises it through `TransmitGate`, which checks the
acknowledgement and `TransmitSafety` against the capabilities of the radio that will
actually key up. `WaveformGenerator` is the only generator: `SoapyIQSource.transmit(plan:)`
writes its blocks as interleaved CF32, so what goes on air is what the tests render. A
replayed burst carries the frequency it was measured on, so it never follows the tuner.
Transmit is offered only when the opened radio reports a TX channel and TX coverage for
the frequency; there is no virtual radio to transmit from.

## Recording

The engine's raw IQ tap feeds a lock-protected `RecordingSink` into `IQRecorder`,
which writes SigMF data and metadata. The lock matters: the tap runs on the receiver
thread while start/stop happens on the main actor.

## What is not here

- macOS audio output is AVFoundation (`AVAudioSourceNode`) and cannot be built on Linux
- SoapySDR is resolved with `dlopen`; no headers or link step are required to build
- Broadcast TV is capture plus an external player: no transport-stream demuxer is
  bundled, because that is a different project and a bandwidth-gated one
- AIS physical layers are delegated to AIS-catcher while the payload decoding stays
  native; GPS L1 is capture only, because no correlator is bundled
- There is no signal simulator. Without SoapySDR and an attached device the app
  reports the missing runtime or the empty enumeration instead of generating IQ
- Bluetooth uses the Mac's own controller through CoreBluetooth/IOBluetooth; no
  private framework, kext or over-the-air BLE packet capture is included
