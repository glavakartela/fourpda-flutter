// Печатает клиентские кадры, собранные Dart, для проверки Python-кодеком:
//   dart run tool/emit_frames.dart | python3 ../../tools/check_interop.py frames -
import 'dart:convert';
import 'dart:typed_data';

import 'package:fourpda_protocol/fourpda_protocol.dart';

String hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final msgs = <List<Object>>[
    [1, 'ah', '1.9.43', '', 'com.android.shell', 0, 11960796],
    [2, 'fs', 5, 0, 30],
    [
      3,
      'qt',
      [
        1,
        [2],
      ],
      'Привет, мир — «тест» 😀',
    ],
    [
      4,
      'x',
      [for (var i = 0; i < 500; i++) 'строка $i'],
    ],
  ];
  for (final m in msgs) {
    print('u\t${hex(buildFrame(encodeU(m)))}\t${jsonEncode(m)}');
  }
  print(
    'raw\t${hex(buildFrame(Uint8List.fromList(List.filled(70000, 65))))}\t70000',
  );
}
