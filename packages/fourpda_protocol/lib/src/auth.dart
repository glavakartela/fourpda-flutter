import 'client.dart';
import 'transport.dart';

/// Пароль нельзя отправлять по каналу без TLS (обычный TCP на 993).
/// Официальный клиент так делает; наш по умолчанию отказывается.
class InsecureTransportException implements Exception {
  InsecureTransportException(this.endpoint);
  final Endpoint endpoint;
  @override
  String toString() =>
      'InsecureTransportException: пароль нельзя отправлять по '
      'незащищённому каналу (${endpoint.label}); передай allowPlaintext: true, '
      'если ты осознанно соглашаешься';
}

/// Итог входа по паролю (`ml`). Логика статусов восстановлена по коду
/// приложения (Page_Login): 0 успех, 4 нужна капча, остальное отказ.
sealed class LoginOutcome {
  const LoginOutcome();
}

final class LoginSuccess extends LoginOutcome {
  const LoginSuccess(this.memberId, this.loginKey, this.rest);
  final int memberId;

  /// Тот самый хэш для `ma` (в приложении хранится как `login_key`).
  final String loginKey;
  final List<Object> rest;
}

final class LoginCaptchaRequired extends LoginOutcome {
  const LoginCaptchaRequired(this.challenge);

  /// body[0] ответа: приложение показывает его как картинку капчи.
  /// Точный формат (URL, путь, данные) уточняется по трассе.
  final String challenge;
}

final class LoginRejected extends LoginOutcome {
  const LoginRejected(this.status);
  final int status;
}

/// Вход по логину и паролю: `ml [логин, пароль, скрытый, код_капчи]`.
/// Если пришёл [LoginCaptchaRequired], вызови заново с тем же логином и
/// паролем и числом с картинки в [captcha] (так делает приложение).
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
