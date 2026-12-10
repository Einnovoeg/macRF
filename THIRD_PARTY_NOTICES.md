# Third-party notices

macRF's own source is licensed under the MIT License in [LICENSE](LICENSE).
The following projects are not copied into this repository. They are either
loaded at runtime or installed separately by the user. Their licenses remain in
force, and their authors retain all rights.

## SoapySDR

- Project: https://github.com/pothosware/SoapySDR
- License: Boost Software License 1.0 (BSL-1.0)
- Use: macRF loads `libSoapySDR.dylib` at runtime. SoapySDR is not bundled.
- Credit: Copyright the SoapySDR contributors.

## SoapySDR device modules

These modules are installed separately with Homebrew or the vendor's installer.
Each module keeps its own license.

| Module | License | Project |
|---|---|---|
| SoapyRTLSDR | MIT | https://github.com/pothosware/SoapyRTLSDR |
| SoapyHackRF | MIT | https://github.com/pothosware/SoapyHackRF |
| SoapyAirspy | MIT | https://github.com/pothosware/SoapyAirspy |
| SoapySDRPlay3 | MIT | https://github.com/pothosware/SoapySDRPlay3 |
| SoapyESPSDR | See upstream | https://github.com/ESPARGOS/SoapyESPSDR |

## rtl_433

- Project: https://github.com/merbanan/rtl_433
- License: GPL-2.0
- Use: optional external helper. macRF runs the user's installed binary and reads
  its JSON stdout. No rtl_433 source is included.
- Credit: Copyright the rtl_433 contributors.

## AIS-catcher

- Project: https://github.com/jvde-github/AIS-catcher
- License: GPL-3.0
- Use: optional external helper. macRF runs the user's installed binary and reads
  AIVDM/AIVDO output. No AIS-catcher source is included.
- Credit: Copyright (C) 2021–2026 jvde.github.

## Mayhem Mobile and PortaPack Mayhem

- Mayhem Mobile: https://github.com/RocketGod-git/mayhem-mobile (GPL-3.0)
- PortaPack Mayhem: https://github.com/portapack-mayhem/mayhem-firmware (GPL-3.0)
- Use: **design inspiration only.** This project is not a port, does not include
  their source, and does not copy their UI, artwork or decoder implementations.
  The task-first home screen is an original macOS design informed by the public
  feature list. Credit to RocketGod and the PortaPack Mayhem contributors for the
  public work that inspired the direction.

## Apple frameworks and symbols

macRF uses Apple's SwiftUI, AppKit, MapKit, CoreWLAN, CoreBluetooth, IOBluetooth,
AVFoundation and SF Symbols through the macOS SDK. Those frameworks and symbols are
provided by Apple under their own terms and are not redistributed as standalone
assets.

## Legal note

This notice is a good-faith summary, not legal advice. If you redistribute a build
with an external helper or a SoapySDR module, check that program's license yourself
and comply with its source, notice and copyleft requirements.
