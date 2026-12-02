## [0.2.2] - 2026-12-02

### Changed
- `mcp_bundle` floor raised to `^0.4.16` (expression integer literals are integers).
- README rewritten against the published API, with links to samples, lessons and the magazine.

## [0.2.1] - 2026-05-23 - mcp_bundle 0.4.0 cascade

### Changed (cascade)
- `mcp_bundle` caret bumped from `^0.3.0` to `^0.4.0`.
- `mcp_io` caret bumped from `^0.2.0` to `^0.2.1`.

mcp_io_can does not touch `UiSection.pages` directly — caret-only cascade. Consumers should bump to `^0.2.1`.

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
