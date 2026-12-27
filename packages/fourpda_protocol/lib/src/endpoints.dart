import 'dart:async';

import 'transport.dart';

class ConnectException implements Exception {
  ConnectException(this.errors);
  final List<String> errors;
  @override
  String toString() =>
      'ConnectException: не удалось подключиться:\n  ${errors.join('\n  ')}';
}

class ConnectResult<T> {
  ConnectResult(this.endpoint, this.value, this.elapsed);
  final Endpoint endpoint;
  final T value;
  final Duration elapsed;
}

/// Выбор рабочего пути при запуске. Идея та же, что у официального
/// клиента (несколько адресов, при неудаче следующий), но «со ступенькой»:
/// следующий кандидат стартует, если предыдущий не ответил за [stagger]
/// или упал; побеждает первый успешный, остальные закрываются.
/// [preferred] (последний удачный путь) пробуется первым.
Future<ConnectResult<T>> connectBest<T>(
  List<Endpoint> candidates,
  Future<T> Function(Endpoint e, Duration timeout) open, {
  Endpoint? preferred,
  Duration perAttempt = const Duration(seconds: 6),
  Duration stagger = const Duration(milliseconds: 400),
  Future<void> Function(T value)? discard,
}) {
  final order = <Endpoint>[
    if (preferred != null && candidates.contains(preferred)) preferred,
    ...candidates.where((c) => c != preferred),
  ];
  final completer = Completer<ConnectResult<T>>();
  final errors = <String>[];
  final clock = Stopwatch()..start();
  var next = 0, failed = 0;
  Timer? timer;

  void startNext() {
    if (completer.isCompleted || next >= order.length) return;
    final e = order[next++];
    timer?.cancel();
    if (next < order.length) timer = Timer(stagger, startNext);
    open(e, perAttempt).then(
      (v) {
        if (completer.isCompleted) {
          discard?.call(v);
        } else {
          timer?.cancel();
          completer.complete(ConnectResult(e, v, clock.elapsed));
        }
      },
      onError: (Object err) {
        errors.add('${e.label}: $err');
        failed++;
        if (completer.isCompleted) return;
        if (failed == order.length) {
          timer?.cancel();
          completer.completeError(ConnectException(errors));
        } else {
          startNext();
        }
      },
    );
  }

  if (order.isEmpty) {
    completer.completeError(ConnectException(['нет кандидатов']));
  } else {
    startNext();
  }
  return completer.future;
}
