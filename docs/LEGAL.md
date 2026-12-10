# Receiving, transmitting and the law

macRF shows one acknowledgement before transmit is enabled and one regional note
in Settings. That is intentional: the application is a tool, not a guardian, and the
people who use it are adults who are expected to know their own licence conditions.

This page is orientation, not legal advice. Rules differ by country and change.

## Reception

- Receiving over-the-air signals is broadly lawful in the US, Canada, the UK, the EU,
  Japan and Australia. Most regulators permit listening and studying the spectrum.
- Practically every jurisdiction restricts **disclosure** of the contents of
  communications you receive, even where receiving them is allowed. The UK's Wireless
  Telegraphy Act, Canada's privacy legislation and similar statutes elsewhere attach to
  what you do with the content, not only to the act of receiving it.
- Some categories are treated differently: cellular and other subscription services,
  scrambled or encrypted services, and certain government or safety communications.
  macRF does not implement cellular or encrypted decoding.
- Aviation, marine, weather, amateur, broadcast and satellite downlinks are routinely
  monitored and are the main focus here.
- Recording is a form of copying. Treat an IQ capture with the same care as the
  communication itself.

## Transmission

Transmission is where licences matter.

- **Licence-free allocations** exist nearly everywhere: ISM bands, CB in some
  countries, FRS/PMR446, Wi-Fi, and low-power unlicensed devices. Power, antenna gain,
  bandwidth and duty cycle are all limited, and the limits are not suggestions.
- **Amateur licences** permit far more, within band plans and power limits, and forbid
  commercial use and transmitting on frequencies you are not authorised for.
- **Broadcast, land-mobile, marine and aviation** transmission requires the appropriate
  service licence. Holding a receiver does not grant it.
- **Encrypted or private communications** must not be retransmitted, and intercepting
  them for a third party is generally unlawful.

macRF blocks only what the hardware cannot physically do. It will happily let a
licensed operator transmit inside their allocation, and it will also let an unlicensed
operator make a mistake — the same way a soldering iron does not check whether you are
qualified to use it.

## Power reality

A HackRF One transmits roughly −10 to +15 dBm depending on frequency and gain. With a
decent antenna that is a bench-range or room-range signal. It is not a broadcast
transmitter and cannot reach a tower. The practical risk of interference is low, but
the obligation to stay inside an allocation is unchanged.

## Region notes in the app

`Region` carries a short, plain-language note for the US, Canada, UK, CEPT Europe,
Japan, Australia and a worldwide default. It appears once in Settings → Licensing, next
to the single transmit acknowledgement. No warning is repeated over the main interface.

## Practical checklist

1. Know which band you are transmitting in and what it is allocated to.
2. Prefer a dummy load or shielded setup for bench tests.
3. Use the minimum power and the narrowest bandwidth that works.
4. Do not retransmit captured remotes, pagers or other people's traffic without
   authorisation or consent.
5. If you hold a licence, operate inside it; if you do not, stay in licence-free bands.
