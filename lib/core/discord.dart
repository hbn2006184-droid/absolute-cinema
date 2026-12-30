import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// The way to the Discord that runs on this computer. Nothing here ever waits.
abstract interface class Line {
  /// False when the other side is gone.
  bool write(Uint8List bytes);

  /// What arrived since the last time, or null when the other side is gone.
  Uint8List? read();
  void close();
}

/// Shows on Discord what plays here. Quiet when Discord is not there.
class Discord {
  Discord({Line? Function()? dial, this.pause = const Duration(seconds: 4), this.again = const Duration(seconds: 15)}) : _dial = dial ?? (Platform.isWindows ? WindowsLine.dial : () => null);

  /// The app's public number at Discord. It opens nothing.
  static const appId = '1587773380185030788';
  final Line? Function() _dial;

  /// Discord takes few changes in a short time, so the last one waits its turn. [again]: when to look for Discord once more.
  final Duration pause, again;

  Line? _line;
  bool _ready = false, _stale = false;
  Map<String, Object?>? _wanted;
  DateTime _sentAt = DateTime(0), _triedAt = DateTime(0), _openedAt = DateTime(0);
  Timer? _work;
  final _in = BytesBuilder();
  int _nonce = 0;

  /// Null takes away what was shown.
  void show(Map<String, Object?>? activity) {
    if (jsonEncode(activity) == jsonEncode(_wanted)) return;
    _wanted = activity;
    _stale = true;
    _work ??= Timer.periodic(const Duration(milliseconds: 250), (_) => _step());
  }

  void _step() {
    final now = DateTime.now();
    if (_line == null) {
      // Nothing is shown when the line is closed.
      if (_wanted == null) return _rest();
      if (now.difference(_triedAt) < again) return;
      _triedAt = now;
      final l = _line = _dial();
      if (l == null) return;
      _openedAt = now;
      _ready = false;
      _in.clear();
      if (!l.write(frame(0, {'v': 1, 'client_id': appId}))) return _drop();
    }
    if (!_listen()) return _drop();
    if (!_ready) {
      if (now.difference(_openedAt) > const Duration(seconds: 10)) _drop();
      return;
    }
    if (!_stale) {
      // Shown no longer and nothing new came: the line is not needed.
      if (_wanted == null && now.difference(_sentAt) > const Duration(seconds: 3)) {
        _drop();
        _triedAt = DateTime(0);
      }
      return;
    }
    if (now.difference(_sentAt) < pause) return;
    _stale = false;
    _sentAt = now;
    final ok = _line!.write(frame(1, {
      'cmd': 'SET_ACTIVITY',
      'args': {'pid': pid, 'activity': _wanted},
      'nonce': '${++_nonce}',
    }));
    if (!ok) return _drop();
  }

  bool _listen() {
    final came = _line!.read();
    if (came == null) return false;
    _in.add(came);
    var all = _in.takeBytes();
    while (all.length >= 8) {
      final head = ByteData.sublistView(all), op = head.getUint32(0, Endian.little), size = head.getUint32(4, Endian.little);
      if (size > 1 << 20) return false;
      if (all.length < 8 + size) break;
      final body = Uint8List.sublistView(all, 8, 8 + size);
      if (op == 2) return false;
      if (op == 3 && !_line!.write(_framed(4, body))) return false;
      if (op == 1) _ready = true;
      all = Uint8List.sublistView(all, 8 + size);
    }
    _in.add(all);
    return true;
  }

  void _drop() {
    _line?.close();
    _line = null;
    _ready = false;
    _stale = true;
  }

  void _rest() {
    _work?.cancel();
    _work = null;
  }

  void dispose() {
    _rest();
    _wanted = null;
    _drop();
  }

  static Uint8List frame(int op, Map<String, Object?> json) => _framed(op, utf8.encode(jsonEncode(json)));
  static Uint8List _framed(int op, Uint8List body) {
    final head = ByteData(8)
      ..setUint32(0, op, Endian.little)
      ..setUint32(4, body.length, Endian.little);
    return Uint8List.fromList([...head.buffer.asUint8List(), ...body]);
  }
}

/// Discord's named pipe on Windows, opened so that no call waits for the other side.
class WindowsLine implements Line {
  WindowsLine._(this._handle);
  final int _handle;

  static final _k = DynamicLibrary.open('kernel32.dll');
  static final _create = _k.lookupFunction<IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>, Uint32, Uint32, IntPtr),
      int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)>('CreateFileW');
  static final _state = _k.lookupFunction<Int32 Function(IntPtr, Pointer<Uint32>, Pointer<Void>, Pointer<Void>),
      int Function(int, Pointer<Uint32>, Pointer<Void>, Pointer<Void>)>('SetNamedPipeHandleState');
  static final _write = _k.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
      int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('WriteFile');
  static final _read = _k.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
      int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('ReadFile');
  static final _peek = _k.lookupFunction<Int32 Function(IntPtr, Pointer<Void>, Uint32, Pointer<Void>, Pointer<Uint32>, Pointer<Void>),
      int Function(int, Pointer<Void>, int, Pointer<Void>, Pointer<Uint32>, Pointer<Void>)>('PeekNamedPipe');
  static final _close = _k.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  static WindowsLine? dial() {
    try {
      for (var i = 0; i < 10; i++) {
        final name = '\\\\.\\pipe\\discord-ipc-$i'.toNativeUtf16();
        // Read and write, an existing one only.
        final h = _create(name, 0xC0000000, 0, nullptr, 3, 0, 0);
        calloc.free(name);
        if (h == -1 || h == 0) continue;
        final mode = calloc<Uint32>()..value = 1; // Never wait.
        _state(h, mode, nullptr, nullptr);
        calloc.free(mode);
        return WindowsLine._(h);
      }
    } catch (_) {
      // A computer without it shows nothing.
    }
    return null;
  }

  @override
  bool write(Uint8List bytes) {
    final data = calloc<Uint8>(bytes.length), n = calloc<Uint32>();
    data.asTypedList(bytes.length).setAll(0, bytes);
    final ok = _write(_handle, data, bytes.length, n, nullptr) != 0 && n.value == bytes.length;
    calloc
      ..free(data)
      ..free(n);
    return ok;
  }

  @override
  Uint8List? read() {
    final n = calloc<Uint32>();
    try {
      if (_peek(_handle, nullptr, 0, nullptr, n, nullptr) == 0) return null;
      final size = n.value;
      if (size == 0) return Uint8List(0);
      final data = calloc<Uint8>(size);
      try {
        if (_read(_handle, data, size, n, nullptr) == 0) return null;
        return Uint8List.fromList(data.asTypedList(n.value));
      } finally {
        calloc.free(data);
      }
    } finally {
      calloc.free(n);
    }
  }

  @override
  void close() => _close(_handle);
}
