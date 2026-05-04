/// `dart:io` + `dart:ffi`-only additions for `mcp_io_can`.
///
/// Importing the main `mcp_io_can` library keeps the package web-safe
/// (the abstract `CanTransport` + `InMemoryCanTransport`). Importing
/// this `native` library opts in to platform-native transports that
/// rely on `dart:ffi`.
///
/// Today only Linux SocketCAN ships; PEAK PCAN-Basic (Windows) and
/// Vector XL (Windows / pro) are tracked as follow-up packages so they
/// can land per-vendor SDK without dragging the rest of the package
/// into the per-vendor licensing surface.
///
/// ```dart
/// import 'package:mcp_io_can/mcp_io_can.dart';
/// import 'package:mcp_io_can/native.dart';
///
/// final transport = SocketCanTransport(interfaceName: 'vcan0');
/// final adapter = CanAdapter(deviceId: 'bus', transport: transport);
/// await adapter.connect();
/// ```
library;

export 'src/native/socketcan_bindings.dart';
export 'src/native/socketcan_transport.dart';
export 'src/native/pcan_bindings.dart';
export 'src/native/pcan_transport.dart';
export 'src/native/vector_xl_bindings.dart';
export 'src/native/vector_xl_transport.dart';
