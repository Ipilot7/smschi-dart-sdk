# smschi_sdk

[![pub.dev](https://img.shields.io/pub/v/smschi_sdk)](https://pub.dev/packages/smschi_sdk)

**SDK SMSchi:** [JavaScript / TypeScript · npm](https://www.npmjs.com/package/@smschi/sdk) · [Python · PyPI](https://pypi.org/project/smschi-sdk/) · [Dart · pub.dev](https://pub.dev/packages/smschi_sdk)

Dart SDK SMSchi **0.1.1**, MIT. Для доверенного сервера / Dart VM, Dart **≥3.4.0 <4.0.0**. Runtime-зависимостей нет: используется `dart:io HttpClient`, Flutter SDK dependency отсутствует. Это **не browser/web SDK**. Возможность использования во Flutter mobile/desktop не означает сертифицированную совместимость с устройствами: такие платформы здесь не проверены.

**Не встраивайте общий платформенный API-ключ в распространяемое приложение.** Для мобильного/desktop-клиента используйте свой доверенный backend proxy. Не храните ключ в исходниках, URL, репозитории или логах.

## Проверка подключения в версии 0.1.1

Вызов `await client.healthCheck()` выполняет `GET /api/v1/sims` и возвращает `true` даже при пустом списке SIM. Ошибка запроса вызывает исключение. Проверка расходует лимит ключа и не гарантирует готовность телефона к отправке. Для этого проверьте поле `available` у SIM.

Можно передать `https://smschi.uz` или `https://smschi.uz/api/v1`. При HTTP 401 проверьте полный ключ `smk_…`. Код `CLOUDFLARE_1010` означает, что Cloudflare отклонил HTTP-клиент. SDK передаёт свой User-Agent.

`sms.wait()` по умолчанию проверяет статус каждые 3 секунды. При HTTP 429 учитывайте `Retry-After` и увеличьте интервал при параллельных ожиданиях. Если отправка завершилась тайм-аутом, проверьте историю перед повторной отправкой.

## Установка из pub.dev

Пакет **[smschi_sdk на pub.dev](https://pub.dev/packages/smschi_sdk)**. Исходники доступны в [GitHub](https://github.com/Ipilot7/smschi-dart-sdk).

Из каталога вашего Dart-проекта:

```sh
dart pub add smschi_sdk
```

Или добавьте зависимость в `pubspec.yaml` и выполните `dart pub get`:

```yaml
dependencies:
  smschi_sdk: ^0.1.1
```

## Локальная установка для разработки

Для работы с исходниками клонируйте репозиторий или распакуйте исходный архив рядом со своим Dart-проектом (каталог SDK должен называться `smschi-dart-sdk`). В `pubspec.yaml` приложения:

```yaml
dependencies:
  smschi_sdk:
    path: ../smschi-dart-sdk
```

Из каталога приложения:

```sh
PUB_CACHE="$PWD/.pub-cache" dart pub get
```

Относительный путь отсчитывается от `pubspec.yaml` приложения; при другом расположении укажите реальный локальный путь. Архив не устанавливается напрямую командой `dart pub add`. Lock-файл SDK фиксирует dev-инструменты проверенного окружения; на старом Dart для разработки может потребоваться разрешение совместимых dev-версий. Минимальная версия библиотеки определяется синтаксисом; фактическая проверка выполнена на Dart 3.13.7 / Linux x64, не на матрице всех версий.

```dart
import 'package:smschi_sdk/smschi_sdk.dart';

final client = SmschiClient(
  apiKey: privateKey, // Получите из защищённого окружения своего backend.
  baseUrl: 'https://smschi.uz',
  timeout: const Duration(seconds: 15),
  maxRetries: 0,
  retryDelay: const Duration(milliseconds: 250),
);
try {
  final sims = await client.sims.list();
  // Используйте выбранный SIM локально; не логируйте весь DTO.
} finally {
  client.close();
}
```

`close()` — синхронный `void`, идемпотентный, освобождает собственный транспорт и прерывает активную локальную работу. Даже переданный пользовательский транспорт закрывается клиентом. Ошибки очистки подавляются, чтобы не раскрыть диагностику и не затереть первичную ошибку. Закрытие клиента **не отменяет SMS, уже принятую сервером**. Новый запрос после `close()` завершается безопасной `SmschiNetworkError`.

## Конфигурация и время

- `apiKey`: вся строка должна начинаться с `smk_`, затем ≥1 печатного ASCII-символа U+0021–U+007E; whitespace, любые control-символы и завершающий перевод строки запрещены. Только `X-API-Key`, не JWT/Bearer.
- `baseUrl`: origin и необязательный deployment prefix с необязательным окончанием `/api/v1`. HTTPS обязателен, HTTP допустим только для `localhost`, `127.0.0.1`, `::1`. Userinfo (даже пустой), query, fragment, control-символы и backslash запрещены. Префикс сохраняется; ID сообщения кодируется как один сегмент, пустой ID, `.` и `..` отклоняются.
- Все времена — **`Duration`, а не числа секунд или миллисекунд**. `Duration(seconds: 15)` = 15 секунд; `Duration(milliseconds: 250)` = четверть секунды. `timeout` по умолчанию 15 секунд, положительный, максимум 2147483647 миллисекунд. Поддерживается микросекундная точность `Duration`, но таймеры/планировщик не обещают такую точность пробуждения.
- `maxRetries`: целое 0–3, по умолчанию 0. Только GET.
- `retryDelay`: 0–60 секунд, по умолчанию 250 мс, экспоненциальный backoff. Запрещён отрицательный `Duration`.
- `transport`: необязательная реализация `SmschiTransport`; для автономных детерминированных проверок. Стандартный транспорт — `NativeSmschiTransport`.
- `send`, `sendBatch`, `get` и все `list` принимают необязательный named `timeout: Duration(...)` для одного запроса (включая GET-повторы).

Дедлайн монотонный (`Stopwatch`) и включает отправку, чтение, JSON/DTO-проверку и GET-backoff. Он проверяется перед каждой попыткой и перед принятием успешного результата. Синхронная блокировка event loop задерживает таймер, но просроченный результат не становится успехом. Нативный транспорт по тайм-ауту вызывает `HttpClientRequest.abort()` и отменяет чтение потока; если соединение ещё устанавливается, перед поздней записью повторно проверяется отмена. Пользовательский транспорт обязан соблюдать `request.cancellation` и никогда не выполнять отложенный POST после отмены. Произвольный сторонний транспорт принудительно остановить невозможно. Публичного `AbortSignal`/cancellation API и обещания произвольной отмены Future нет.

## Методы

| Метод | Реальный HTTP | Future-результат |
|---|---|---|
| `sms.send(to: ..., body: ..., simId: ..., deviceId: ..., fromNumber: ...)` | POST `/api/v1/sms` | `SendSmsResponse` |
| `sms.sendBatch(List<SendSmsInput>)` | один POST `/api/v1/sms`, `{messages: [...]}` | `SendSmsResponse` |
| `sms.get(id)` | GET `/api/v1/sms/:id` | `SmsMessage` |
| `sms.wait(id, until: 'sent', pollInterval: Duration(seconds: 3), timeout: Duration(seconds: 60))` | повторные GET | `SmsMessage` |
| `sims.list()` | GET `/api/v1/sims` | `List<Sim>` (серверный array) |
| `devices.list()` | GET `/api/v1/devices` | `List<Device>` (серверный array) |
| `tariffs.list()` | GET `/api/v1/tariffs` | `TariffListResponse`, поле `items` |

Тарифы публичные: ключ не отправляется на `/tariffs`, хотя конструктор требует ключ. Login/JWT, платежей, wallet, webhook-регистрации, подписок и dashboard-методов нет.

### Отправка и пакет

```dart
// Это альтернативы, а не два шага для одной SMS. Каждый вызов создаёт новую SMS.
final result = await client.sms.send(
  to: allowedPhone,
  body: smsText,
  simId: null,
  deviceId: null,
  fromNumber: null,
);
final accepted = result.messages.single;
// При необходимости проверяйте accepted.id через sms.get / sms.wait.

// Альтернативная пакетная отправка:
// await client.sms.sendBatch([
//   SendSmsInput(to: allowedPhone, body: smsText),
// ]);
```

`SendSmsInput`: обязательные `String to`, `String body`; nullable `String? simId`, `deviceId`, `fromNumber`. Ненулевые route IDs должны быть непустыми. `fromNumber` сериализуется как серверное поле **`from`**. Неуказанные/null необязательные поля опускаются. `to` и ненулевой `fromNumber` проверяются на 7–15 ASCII-цифр с необязательным ведущим `+`, после удаления whitespace, дефисов, точек и скобок; **оригинальная строка передаётся без нормализации**. `body` — 1–1600 **UTF-16 code units** (`String.length`), а не Unicode code points: 800 emoji из surrogate pairs уже занимают 1600 единиц. Это не лимит SMS-сегментов.

Пакет — 1–1000 сообщений, ровно один POST, без chunking/частичных повторов. Допустимый по количеству пакет всё равно может превышать серверный JSON-size limit. Никаких гарантий throughput, тарификации одним сегментом или доставки SDK не даёт.

### Очередь, отправка и доставка

HTTP 202 / статус `queued` означает только приём в очередь. `queued != sent != delivered`. Реальные статусы: `queued`, `dispatched`, `sent`, `delivered`, `failed`.

`wait` принимает строку `until: 'sent'` (default) либо `'delivered'`. Для `'sent'` возврат происходит на `sent`, `delivered`, `failed`; для `'delivered'` — на `delivered`, `failed`. **`failed` возвращается как терминальный DTO, не исключение.** Общий `timeout` включает все GET и паузы; каждый GET дополнительно ограничен клиентским timeout. HTTP-ошибки не скрываются. Polling расходует rate limit, доставочный отчёт может не поступить. Тайм-аут/закрытие не меняет статус на сервере.

## Полные типизированные DTO

У всех response-моделей есть `rawJson` с неизвестными JSON-полями. Верхний map неизменяемый; вложенный JSON не является deep-immutable. Данные могут быть чувствительными: **не логируйте весь DTO/rawJson**. Все обязательные поля проверяются; отсутствие даже nullable-поля в полном DTO — `SmschiProtocolError`. Неизвестные enum-значения также отклоняются. Все timestamps остаются строками, автоматической конвертации часового пояса нет.

- `AcceptedMessage`: `String id, to, status`; `String? simId, deviceId`.
- `SendSmsResponse`: `List<AcceptedMessage> messages`; проверяются ожидаемое количество и уникальность ID.
- `SmsMessage extends AcceptedMessage`: `String body, source, createdAt`; `String? simPhoneNumber, requestedSimId, requestedDeviceId, requestedFrom, apiKeyId, error, lastError, dispatchedAt, sentAt, deliveredAt, failedAt`; `int attempts`; `int? parts`. `source`: `dashboard | api | autoreply`.
- `Sim`: `String id, carrier, deviceId, deviceName`; `String? phoneNumber, label`; `bool online, enabled, available`; `int hourlyLimit, dailyLimit`; `SimUsage usage` с `int hour, day`.
- `Device`: `String id, name, status` (`online | offline`); `int? battery` (0–100); `List<Sim> sims`.
- `LocalizedText`: `String uz, ru`.
- `Tariff`: `String id, code`; `LocalizedText name, description`; `int price, durationDays, includedSegments, maxPhones, overageRate, sortOrder`; `bool isTrial, isPayg`. `maxPhones >= 1`; только `sortOrder` может быть отрицательным.
- `TariffListResponse`: `List<Tariff> items`.

Декодеры `.fromJson(Object?)` доступны публично. Числовые DTO-поля требуют конечные безопасные целые в пределах ±9007199254740991, где семантика поля допускает знак. JSON `1.0` нормализуется в Dart `int 1`; boolean, дробь, NaN/infinity и overflow недопустимы. Отрицательные counts недопустимы. Обязательные поля не подменяются default-значениями.

## Ошибки и неизвестный исход

`SmschiError` — общий `Exception`, содержит безопасные `message`, `code`. Наследники:

- `SmschiApiError`: `int status`, `String code`, `Object? details`, `Duration? retryAfter`, `RateLimit rateLimit` (`int? limit, remaining`). Сырое upstream message не копируется. `details` **может содержать чувствительные данные**, не логируйте его. Небезопасный upstream code заменяется на `HTTP_<status>`.
- `SmschiNetworkError`, код `NETWORK_ERROR`.
- `SmschiTimeoutError`, код `TIMEOUT`.
- `SmschiProtocolError`, код `INVALID_RESPONSE`.

Локальные input-ошибки — безопасные `ArgumentError` (входные значения не включаются). Не логируйте номера/текст/ключ/заголовки и whole exception/details. Встроенные сообщения не включают сырой exception/cause транспорта. Пример безопасной обработки:

```dart
try {
  await client.sms.get(messageId);
} on SmschiApiError catch (error) {
  // Передавайте в свои метрики только status/code, не details.
  recordFailure(error.status, error.code);
} on SmschiTimeoutError {
  // Прекращение локального ожидания; не разрешение на повторную SMS.
}
```

**POST никогда автоматически не повторяется**, включая 429, 5xx, потерю acknowledgement и timeout — даже с `maxRetries: 3`. Серверный idempotency key этим API не предусмотрен. Ошибка сети/тайм-аут/некорректный ответ после POST означает **возможный неизвестный результат**. Не делайте blind resend: если ID известен — `get`/`wait`; если нет — сверка через кабинет/оператора.

Только opt-in GET-повторы: network либо 429/500/502/503/504, максимум 3. Backoff экспоненциальный, учитывает `Retry-After` (секунды, в том числе дробные, либо HTTP-date). Если задержка больше 60 секунд или оставшегося дедлайна, возвращается текущая ошибка **без раннего повтора**. Огромная digit-string не превращается в null: `retryAfter` насыщается на 9007199254740991 микросекунд — это защитная верхняя граница представления, не точное исходное значение. Отсутствующий/некорректный заголовок даёт null.

Ответ ограничен **1 МиБ** (native transport ограничивает поток до JSON parsing). Redirect запрещён; ключ не пересылается на redirect target. Сетевые проблемы не доказывают, что сервер отказал в приёме SMS.

Native transport использует отдельное соединение для каждого HTTP-запроса, без общего keep-alive пула: это позволяет закрыть TCP даже во время незавершённого TLS handshake по дедлайну или `close()`, не затрагивая параллельные запросы. Проверка TLS-сертификата и имени сервера остаётся стандартной и строгой; URI host используется для TLS/SNI. Дробные паузы округляются вверх до разрешения таймера и проверяются монотонными часами после пробуждения (задержка может быть длиннее, но не короче минимума).

## Безопасный пример

`example/send.dart` не читает `.env` автоматически и требует одновременно явный `--send`, `SMSCHI_API_KEY`, `SMSCHI_TO`, `SMSCHI_BODY`. Placeholder-значения отклоняются. Передавайте реальные значения только через защищённое окружение, не командную строку и не чат.

```sh
dart run example/send.dart          # откажется без отправки
dart run example/send.dart --send   # РЕАЛЬНАЯ отправка только с валидным окружением
```

Не используйте пример как health-check. Каждый разрешённый запуск — новая SMS.

## Разработка

Из корня SDK, с project-local cache:

```sh
PUB_CACHE="$PWD/.pub-cache" dart pub get
dart format --output=none --set-exit-if-changed lib test example
PUB_CACHE="$PWD/.pub-cache" dart analyze
PUB_CACHE="$PWD/.pub-cache" dart test --reporter expanded
```

Единственная прямая dev-зависимость — `test`; её транзитивные зависимости разрешает pub. Тесты используют только синтетические данные и loopback HTTP, не реальные ключи/номера/production. Они проверяют DTO, валидацию, unknown-outcome, повторы GET, отсутствие POST-retry, дедлайны, redirect, лимит ответа, остановку native socket и close. Не доказывают реальную отправку/доставку, доступность провайдера и совместимость с будущими API.
