# MCP IO CAN

CAN bus adapter for [`mcp_io`](https://pub.dev/packages/mcp_io). Classic CAN 2.0A/B frame codec (SocketCAN layout) plus pluggable transport.

```dart
import 'package:mcp_io_can/mcp_io_can.dart';

final adapter = CanIoAdapter(myCanTransport);
registry.register('can0', adapter);
```

## License

MIT — see [LICENSE](LICENSE).
