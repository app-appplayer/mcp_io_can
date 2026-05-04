## [0.2.0] - 2026-05-04

- CAN-FD frame codec (BRS / ESI / FDF).
- Native production transports — Linux SocketCAN (classic + FD),
  Windows PEAK PCAN-Basic, Windows Vector XL Driver Library.
- CANopen (CiA 301) + J1939 PGN dictionaries.
- Filter expressions for `subscribe`.

## [0.1.0] - 2026-04-28 - Initial Release

### Added
- Classic CAN 2.0A/B frame codec (SocketCAN layout) for mcp_io.
- Pluggable transport.
- CAN adapter implementing the mcp_io 4-Primitive Contract.
