/// CAN bus adapter for mcp_io (abstract + InMemory).
library;

export 'src/can_frame.dart';
export 'src/can_transport.dart';
export 'src/can_adapter.dart';

// Filters.
export 'src/filter/filter.dart';

// CANopen + J1939 vendor catalogs.
export 'src/profiles/canopen_dictionary.dart';
export 'src/profiles/j1939_pgn_dictionary.dart';
