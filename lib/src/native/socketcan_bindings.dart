/// Minimal `dart:ffi` bindings for Linux SocketCAN, sourced directly from
/// libc.
///
/// SocketCAN exposes the CAN bus via the BSD socket API:
///   - `socket(PF_CAN, SOCK_RAW, CAN_RAW)` — create a raw CAN socket.
///   - `ioctl(fd, SIOCGIFINDEX, &ifreq)` — translate `vcan0` / `can0`
///     into an integer interface index.
///   - `bind(fd, sockaddr_can{can_family=AF_CAN, can_ifindex=...}, len)`.
///   - `read(fd, &can_frame, 16)` / `write(fd, &can_frame, 16)`.
///   - `close(fd)`.
///
/// The wire layout of `struct can_frame` is fixed at 16 bytes by the
/// kernel ABI (Linux/include/uapi/linux/can.h), so it is portable
/// across glibc / musl / Bionic on supported architectures.
///
/// All functions resolve from the system's libc (no extra runtime
/// dependency). Non-Linux platforms cannot load this module — guard
/// with `Platform.isLinux` before constructing.
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

// === Constants (linux/can.h, linux/socket.h, linux/sockios.h) ===

/// Address family for CAN — `AF_CAN`.
const int kAfCan = 29;

/// Protocol family for CAN — `PF_CAN`. Same value as [kAfCan].
const int kPfCan = 29;

/// `SOCK_RAW`.
const int kSockRaw = 3;

/// `CAN_RAW` — the raw CAN protocol.
const int kCanRaw = 1;

/// `SIOCGIFINDEX` — translate interface name → index. (Linux x86/x86_64)
const int kSiocgIfIndex = 0x8933;

/// `IFNAMSIZ` — maximum length of an interface name (incl. NUL).
const int kIfNameSize = 16;

/// Effective ABI size of `struct ifreq` (most Linux archs).
const int kIfReqSize = 40;

/// Size of `struct sockaddr_can` on Linux x86_64.
///
/// Layout:
///   sa_family_t   can_family;     // 2 bytes
///   int           can_ifindex;    // 4 bytes
///   union        can_addr (16);   // tp / mcgcp / j1939 — kernel uses
///                                 // the largest variant size.
/// Total = 24 bytes (with padding).
const int kSockAddrCanSize = 16;

/// Size of `struct can_frame`.
const int kCanFrameSize = 16;

/// Size of `struct canfd_frame` (CAN-FD frame layout).
const int kCanFdFrameSize = 72;

/// `SOL_CAN_RAW` — option level for `setsockopt(fd, SOL_CAN_RAW, ...)`.
const int kSolCanRaw = 101;

/// `CAN_RAW_FD_FRAMES` — option name. When set to non-zero, the
/// kernel allows reading and writing 72-byte `struct canfd_frame`
/// via the same socket. When zero (default), only 16-byte
/// `struct can_frame` is exchanged.
const int kCanRawFdFrames = 5;

// === FFI signatures ===

typedef SocketNative = Int32 Function(
    Int32 domain, Int32 type, Int32 protocol);
typedef SocketDart = int Function(int domain, int type, int protocol);

typedef CloseNative = Int32 Function(Int32 fd);
typedef CloseDart = int Function(int fd);

typedef IoctlNative = Int32 Function(
    Int32 fd, UnsignedLong request, Pointer<Void> arg);
typedef IoctlDart = int Function(int fd, int request, Pointer<Void> arg);

typedef BindNative = Int32 Function(
    Int32 fd, Pointer<Void> addr, Uint32 addrLen);
typedef BindDart = int Function(int fd, Pointer<Void> addr, int addrLen);

typedef ReadWriteNative = IntPtr Function(
    Int32 fd, Pointer<Uint8> buf, IntPtr count);
typedef ReadWriteDart = int Function(int fd, Pointer<Uint8> buf, int count);

typedef SetsockoptNative = Int32 Function(
    Int32 fd, Int32 level, Int32 optname,
    Pointer<Void> optval, Uint32 optlen);
typedef SetsockoptDart = int Function(
    int fd, int level, int optname,
    Pointer<Void> optval, int optlen);

class SocketCanBindings {
  SocketCanBindings(DynamicLibrary libc)
      : socket = libc.lookupFunction<SocketNative, SocketDart>('socket'),
        closeFd = libc.lookupFunction<CloseNative, CloseDart>('close'),
        ioctl = libc.lookupFunction<IoctlNative, IoctlDart>('ioctl'),
        bind = libc.lookupFunction<BindNative, BindDart>('bind'),
        read = libc.lookupFunction<ReadWriteNative, ReadWriteDart>('read'),
        write = libc.lookupFunction<ReadWriteNative, ReadWriteDart>('write'),
        setsockopt = libc.lookupFunction<SetsockoptNative, SetsockoptDart>(
            'setsockopt');

  /// Open libc — on Linux glibc/musl this is the process's already-loaded
  /// libc, so [DynamicLibrary.process] is the canonical handle. Override
  /// only for tests / sandbox environments.
  factory SocketCanBindings.fromProcess() =>
      SocketCanBindings(DynamicLibrary.process());

  final SocketDart socket;
  final CloseDart closeFd;
  final IoctlDart ioctl;
  final BindDart bind;
  final ReadWriteDart read;
  final ReadWriteDart write;
  final SetsockoptDart setsockopt;
}

/// Allocate a properly-sized `struct ifreq` and copy [name] into the
/// `ifr_name` field. Caller frees with [calloc.free].
Pointer<Uint8> allocIfReq(String name) {
  if (name.length >= kIfNameSize) {
    throw ArgumentError.value(
      name, 'name', 'interface name exceeds IFNAMSIZ-1 (${kIfNameSize - 1})',
    );
  }
  final buf = calloc<Uint8>(kIfReqSize);
  final bytes = name.codeUnits;
  for (var i = 0; i < bytes.length; i++) {
    buf[i] = bytes[i] & 0xFF;
  }
  // ifr_name is NUL-terminated by virtue of calloc's zero fill.
  return buf;
}

/// Read the `ifr_ifindex` field from an [ifreq] populated by
/// `ioctl(SIOCGIFINDEX)`. The field sits at byte offset 16 (immediately
/// after `ifr_name[16]`), little-endian on Linux/x86 + arm64.
int readIfReqIfIndex(Pointer<Uint8> ifreq) {
  final view = ifreq.asTypedList(kIfReqSize);
  return (view[16]) |
      (view[17] << 8) |
      (view[18] << 16) |
      (view[19] << 24);
}

/// Allocate and populate a `struct sockaddr_can` for AF_CAN with the
/// supplied interface index.
Pointer<Uint8> allocSockaddrCan(int ifIndex) {
  final buf = calloc<Uint8>(kSockAddrCanSize);
  // can_family (sa_family_t = 2 bytes) at offset 0.
  buf[0] = kAfCan & 0xFF;
  buf[1] = (kAfCan >> 8) & 0xFF;
  // 2 bytes of padding to align can_ifindex on a 4-byte boundary.
  // can_ifindex (int) at offset 4.
  buf[4] = ifIndex & 0xFF;
  buf[5] = (ifIndex >> 8) & 0xFF;
  buf[6] = (ifIndex >> 16) & 0xFF;
  buf[7] = (ifIndex >> 24) & 0xFF;
  // The remaining 8 bytes hold the can_addr union — left as zero.
  return buf;
}
