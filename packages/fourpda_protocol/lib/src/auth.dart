import 'client.dart';
import 'transport.dart';

/// Thrown when attempting password login over a non-TLS transport by default.
class InsecureTransportException implements Exception {
  InsecureTransportException(this.endpoint);
  final Endpoint endpoint;
  @override
  String toString() =>
      'InsecureTransportException: пароль нельзя отправлять по '
      'незащищённому каналу (${endpoint.label}); передай allowPlaintext: true, '
      'если ты осознанно соглашаешься';
}

/// Result of password login (`ml`): 0 = success, 4 = captcha required, else rejected.
sealed class LoginOutcome {
  const LoginOutcome();
}

final class LoginSuccess extends LoginOutcome {
  const LoginSuccess(this.memberId, this.loginKey, this.rest);
  final int memberId;

  /// Session hash for `ma` (`login_key`).
  final String loginKey;
  final List<Object> rest;
}

final class LoginCaptchaRequired extends LoginOutcome {
  const LoginCaptchaRequired(this.challenge);

  /// Response `body[0]` captcha challenge image URL/payload.
  final String challenge;
}

final class LoginRejected extends LoginOutcome {
  const LoginRejected(this.status);
  final int status;
}

/// Logs in with username/password via `ml [login, password, hidden, captcha]`.
/// On [LoginCaptchaRequired], retry with the solved value in [captcha].
Future<LoginOutcome> loginWithPassword(
  Session session, {
  required String login,
  required String password,
  bool hidden = false,
  int captcha = 0,
  bool allowPlaintext = false,
}) async {
  final isTls =
      session.endpoint.kind == TransportKind.tlsWebSocket ||
      session.endpoint.kind == TransportKind.httpsWeb;
  if (!allowPlaintext && !isTls) {
    throw InsecureTransportException(session.endpoint);
  }
  final r = await session.client.call('ml', [
    login,
    password,
    hidden ? 1 : 0,
    captcha,
  ]);
  switch (r.status) {
    case 0:
      final b = r.body;
      if (b.length < 2 || b[0] is! int || b[1] is! String) {
        throw ProtocolException('неожиданный ответ входа: ${b.length} полей');
      }
      session.authenticated = true;
      session.memberId = b[0] as int;
      session.loginKey = b[1] as String;
      return LoginSuccess(b[0] as int, b[1] as String, b.sublist(2));
    case 4:
      final c =
          r.body.isNotEmpty && r.body[0] is String ? r.body[0] as String : '';
      return LoginCaptchaRequired(c);
    default:
      return LoginRejected(r.status);
  }
}
