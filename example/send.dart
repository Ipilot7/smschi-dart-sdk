import 'dart:io';
import 'package:smschi_sdk/smschi_sdk.dart';

bool _placeholder(String value) {
  final lower = value.toLowerCase();
  return [
    'placeholder',
    'your_',
    'example',
    'change_me',
    'smk_test',
    'smk_synthetic'
  ].any(lower.contains);
}

Future<void> main(List<String> args) async {
  final env = Platform.environment;
  final key = env['SMSCHI_API_KEY'];
  final to = env['SMSCHI_TO'];
  final body = env['SMSCHI_BODY'];
  if (args.length != 1 ||
      args.single != '--send' ||
      key == null ||
      to == null ||
      body == null ||
      [key, to, body].any((v) => v.isEmpty || _placeholder(v))) {
    stderr.writeln(
        'Отправка запрещена: нужны --send и непустые SMSCHI_API_KEY, SMSCHI_TO, SMSCHI_BODY без placeholders.');
    exitCode = 64;
    return;
  }
  SmschiClient? client;
  try {
    // Validate locally before any HTTP request. No automatic environment file.
    final input = SendSmsInput(to: to, body: body);
    client = SmschiClient(apiKey: key);
    final response = await client.sms.send(to: input.to, body: input.body);
    stdout.writeln(
        'Принято в очередь сообщений: ${response.messages.length}. Это не подтверждение доставки.');
  } on SmschiApiError catch (e) {
    stderr.writeln(
        'Ошибка API: HTTP ${e.status}, ${e.code}. Не отправляйте SMS повторно без сверки.');
    exitCode = 1;
  } on SmschiError {
    stderr.writeln(
        'Запрос не завершён; результат отправки может быть неизвестен. Не повторяйте отправку вслепую.');
    exitCode = 1;
  } catch (_) {
    stderr.writeln(
        'Ошибка локальной конфигурации или выполнения. Проверьте входные данные без записи секретов в логи.');
    exitCode = 1;
  } finally {
    client?.close();
  }
}
