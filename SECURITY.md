# Security policy

macRF is a local macOS application. It has no account system, no telemetry and no
remote service controlled by the project. It loads SoapySDR at runtime and may run
external helper programs that the user installs.

## Reporting a vulnerability

Please use GitHub's **Security → Report a vulnerability** flow for this repository.
Do not include live credentials, private keys, personal recordings or other people's
communications in a public issue.

## Scope

Useful reports include:

- unsafe handling of a user-supplied helper path or recording path
- a crash or memory-safety issue in the C SoapySDR bridge
- accidental disclosure of location, SSID/BSSID, Bluetooth identifiers or recordings
- a way to transmit without the physical capability gate
- a misleading capability claim that could cause an unsafe transmit

## Not in scope

- the legal status of receiving or transmitting in your country
- third-party helper programs; report those to their maintainers
- inability to open a radio whose SoapySDR module is not installed
- capture-only features that do not decode

## Safe defaults

- The app never bundles a virtual radio or a simulated sample source.
- RFID/NFC is receive-only and does not transmit a reader field. An attached
  reader energizes its own field only when you press Read card, and macRF talks
  to it through the system smart-card service.
- Transmit requires a physically capable radio, TX coverage and an in-app
  acknowledgement. It does not attempt to enforce licensing.
- Location is optional and is used only for map centring and range/bearing.
- External helpers are launched as direct processes, not through a shell.
