# xueling

Flutter-клиент и локальный API бронирования. [Целевая архитектура и этапы](BOOKING_PROMPT.md).

## Локальный запуск

Из корня проекта выполните `docker compose build`, затем `docker compose up -d --no-build --wait`.
Первый запуск Keycloak может занять несколько минут. Проверьте [OIDC discovery](http://localhost:18732/realms/xueling/.well-known/openid-configuration) перед входом.
Проверка готовности — http://127.0.0.1:8731/api/v1/health/ready.
Документация — http://127.0.0.1:8731/docs. Nginx принимает также старые пути без /api/v1.
Порт меняется через API_PORT в .env по образцу .env.example.
Команда `docker compose down` остановит сервисы и сохранит том SQLite.
Контейнер создаёт собственную базу через Alembic. Локальный файл listing-service/listings.db остаётся отдельно.

### Android по домашней сети

Для локального тестирования на этом компьютере включите три параметра LAN из `.env.example` в `.env`. Проверьте, что адрес Ethernet по-прежнему `192.168.115.240`. При смене адреса обновите также список разрешённых адресов в `mobile-service/lib/session.dart` и `mobile-service/android/app/src/debug/res/xml/debug_network.xml`. При смене issuer потребуется повторный вход. Учётная запись в API определяется парой issuer и subject.

Из корня репозитория в PowerShell выполните

```powershell
docker compose up -d --build --wait
cd mobile-service
flutter build apk --debug --dart-define=LISTING_API_URL=http://192.168.115.240:8731/api/v1 --dart-define=OIDC_ISSUER=http://192.168.115.240:18732/realms/xueling
```

Подключите телефон к тому же роутеру, откройте [проверку API](http://192.168.115.240:8731/api/v1/health/ready) и [скачайте APK](http://192.168.115.240:18732/xueling.apk). По этому адресу доступна текущая debug-сборка из папки Flutter. Для доступа с телефона Windows должна разрешать входящие TCP-подключения к портам 8731 и 18732 с домашней подсети. В режиме LAN используется HTTP, поэтому используйте тестовые данные в доверенной сети. Чтобы вернуться к USB, отключите три параметра LAN в `.env` и выполните `docker compose up -d` из корня.

### Вход с Android через USB

Подключите телефон с USB-отладкой или запустите эмулятор. После запуска Compose выполните из корня репозитория:

```powershell
adb reverse tcp:8731 tcp:8731
adb reverse tcp:18732 tcp:18732
cd mobile-service
flutter run
```

Нажмите «Войти или зарегистрироваться». Для смены аккаунта вернитесь на главный экран и нажмите «Выйти». Личный план остаётся локальным для устройства. Объявления и заявки привязаны к UUID аккаунта. Записи со старыми ключами устройств сохранены в SQLite и скрыты до подтверждения владельца.

По умолчанию debug-клиент обращается к `http://127.0.0.1:8731/api/v1` и `http://localhost:18732/realms/xueling`. Пробросите заново оба порта после переподключения USB. Для другого стенда передайте `--dart-define=LISTING_API_URL=https://api.example.org/api/v1 --dart-define=OIDC_ISSUER=https://id.example.org/realms/xueling`. Issuer должен совпадать с настройкой всех API и адресом в discovery. Для release требуются HTTPS-адреса. Для возврата из Keycloak зарегистрируйте `com.xueling.app:/oauth/callback` также как разрешённый post-logout redirect URI (в Keycloak значение `+` наследует допустимые URI входа).

Стенд предназначен только для локальной разработки. В Compose используются тестовые пароли, MongoDB без аутентификации внутри сети Docker, HTTP на loopback и Keycloak start-dev со встроенной БД. Для сервера потребуются TLS, изоляция сетей и пользователей БД, секреты и постоянная внешняя БД провайдера.

## Язык приложения

Словари находятся в `mobile-service/assets/i18n/{ru,zh}.json`. Ключи и параметры вроде `{limit}` должны совпадать. Файл `legacy_plans.json` сопоставляет сохранённые ранее названия с ключами.

Кнопка языка позволяет выбрать русский, китайский или автоматический режим.
Ручной выбор сохраняется на устройстве. В автоматическом режиме приложение учитывает страну по IP, затем регион устройства (RU или CN), затем язык ОС. Резервный язык — русский.
При запросах к API приложение передаёт выбранный язык в `Accept-Language` и регион устройства в `X-Device-Region`. Регион может отличаться от фактического местоположения.

По умолчанию внешние запросы геолокации отключены. Для определения страны по IP передайте `--dart-define=GEO_COUNTRY_URL=https://geo.example.org/country` при запуске Flutter или `--build-arg GEO_COUNTRY_URL=...` при сборке Docker. Замените пример адресом доверенного сервиса, возвращающего JSON вида `{"country_code":"CN"}`. Сервис увидит IP и системную локаль, токен доступа ему не передаётся. Запрос выполняется в фоне в автоматическом режиме с тайм-аутом 1,2 секунды.

## Структура backend

В `listing-service/src` слои domain, application, infrastructure и presentation разделяют правила, сценарии, хранение и HTTP. Внутри слоёв используются имена services и repositories из w0mb/API. DBManager предоставляет репозитории в одной транзакции.

В auth-service модули users и sessions размещены в `src/modules`, DBManager и модели PostgreSQL в `src/infrastructure`. В profile-service схемы, маршруты, сервис и репозиторий находятся в `src/api/profile`, обработчики RabbitMQ в `src/consumers`. Общие адаптеры OIDC, Redis и RabbitMQ лежат в `shared/`. Сборка обоих образов использует корень проекта как контекст.

## Вход и профиль

Форма Flutter отправляет email и пароль (8–128 символов) на `POST /api/v1/auth/register` или `POST /api/v1/auth/login`. Для тестов по HTTP используйте отдельный тестовый пароль. Пароли хранятся в PostgreSQL как scrypt-хеши с индивидуальными солями. Ключ подписи находится в томе `auth-keys`. Сохраняйте его при переносе стенда. API проверяют подпись по внутреннему JWKS. Access token действует пять минут, refresh token — 30 дней. Обновление через `POST /api/v1/auth/refresh` проверяет блокировку и отзыв сессии. Выход через `DELETE /api/v1/auth/session` отзывает оба токена этой сессии.

### Google на Android

1. В [Google Auth Platform](https://console.cloud.google.com/auth/clients) настройте аудиторию, добавьте тестовых пользователей при необходимости и создайте два OAuth-клиента в одном проекте. Для Android укажите пакет `com.example.xueling` и SHA-1 сертификата, которым подписан APK. Для текущей локальной debug-сборки это `54:9B:EE:0E:CB:41:E1:80:D0:3A:EC:F5:5E:99:87:94:E7:75:F0:D1`. Для другого ключа проверьте SHA-1 через `.\gradlew.bat signingReport` из папки Android.
2. В корневом `.env` задайте `GOOGLE_CLIENT_ID` равным идентификатору клиента типа Web application. Выполните `docker compose up -d --no-deps auth-service` и `docker compose exec nginx nginx -s reload`. Flutter получает публичный идентификатор из `GET /api/v1/auth/config`. Секрет Google не требуется.
3. «Продолжить с Google» открывает системный выбор аккаунта. Клиент отправляет ID token на `POST /api/v1/auth/google`. Сервер проверяет подпись Google, issuer, audience и срок действия. Первый вход создаёт аккаунт, повторный находит его по Google sub. Вход по паролю, Google и прежний Keycloak создают отдельные идентичности даже при совпадении почты.

Проверка на отдельном тестовом стенде в PowerShell создаёт временные аккаунты и использует тестовый ключ Google только внутри процесса проверки.

```powershell
Get-Content tests/native_auth.py -Raw | docker compose exec -T auth-service python -
```

### Вход через Keycloak для существующих аккаунтов

Относительно `/api/v1` доступны [схема auth](http://127.0.0.1:8731/api/v1/auth/openapi.json) и [схема профиля](http://127.0.0.1:8731/api/v1/profiles/openapi.json). Внешний API принимает access token в заголовке `Authorization: Bearer …`.

1. Для клиента `mobile-app` откройте системный браузер с Authorization Code, scope `openid` и PKCE S256. Flutter AppAuth открывает браузер, создаёт verifier и state и проверяет ответ. Клиент передаёт новый случайный nonce для проверки ID token через AppAuth. В Keycloak разрешены `com.xueling.app:/oauth/callback` для приложения и `http://127.0.0.1:18733/callback` для локального теста. Клиентского секрета нет. Для эмулятора потребуется доступ к тому же issuer, например перенаправление порта через adb reverse.
2. После обмена кода вызовите `POST /auth/session`. Повторный вход с теми же issuer и subject возвращает прежний UUID. Все три API проверяют RS256 по JWKS, issuer, audience xueling-api, тип Bearer и время действия. Для защищённых маршрутов profile-service и app-service каждый сервис дополнительно передаёт токен в `GET /internal/session` по внутренней сети. При недоступности auth-service запрос завершается с 503.
3. `GET /auth/me` возвращает UUID и роль. `DELETE /auth/session` отзывает локальную сессию по sid, включая последующие токены с тем же sid. Приложение завершает SSO через AppAuth и очищает защищённое хранилище. При сетевой ошибке оно предупреждает о неполном выходе. Перед истечением access token клиент обновляет его через refresh token при следующем запросе. Срок access token в тестовом realm — 300 секунд. Для блокировки администратор выполняет `docker compose exec auth-service python -m src.block <UUID>`. Операция отзывает все локальные сессии пользователя.
4. `GET /profiles/me` и `PATCH /profiles/me` работают с текущим пользователем. Допустимые поля — name, bio, avatar (HTTPS или null), language, theme. Публичный `GET /profiles/{id}` исключает настройки. Redis хранит публичные данные 180 секунд. Проверки блокировки и отзыва сессии обращаются к PostgreSQL.
5. `GET /profiles/me/bookings` и `GET /profiles/{id}/reviews` принимают offset и limit (по умолчанию 0 и 20). Для `POST /reviews` передайте booking_id, rating от 1 до 5 и необязательный text. Участник завершённой брони может оставить один отзыв другой стороне.

## События и восстановление

В транзакции регистрации или блокировки auth-service записывает событие в outbox. Worker публикует его в topic exchange xueling с подтверждением. При недоступности брокера запись остаётся в PostgreSQL. Profile-worker применяет только более новые версии и подтверждает доставку после записи в MongoDB. После трёх повторов через profile.retry сообщение попадает в profile.dead. После устранения причины выполните `docker compose exec profile-worker python -m src.consumers.users --replay`.

Оболочка содержит event_id, event_type, aggregate_id, version, occurred_at, correlation_id и payload. Для user.registered.v1 и user.blocked.v1 идентификатор агрегата равен UUID пользователя. Для booking.status_changed.v1 он равен booking_id. Снимок содержит booking_id, listing_id, guest_id, host_id, check_in, check_out и status. Пока этот контракт проверяется тестовым отправителем. Публикация из listing-service ещё не подключена.

## Тесты

В отдельном Python 3.13 venv из корня установите `python -m pip install -r shared/requirements.txt -r auth-service/requirements.txt -r profile-service/requirements.txt`. Пакет jwt несовместим с PyJWT в одном окружении. Для проверки токенов выполните `python -m unittest discover -s tests -p "test_*.py" -v`.

Для сквозных тестов в PowerShell используйте отдельный проект. Порт 18732 должен быть свободен перед запуском. Если он занят другим стендом, задайте другой OIDC_PORT до первого запуска. Тесты создают локальные аккаунты и брони, блокируют один тестовый аккаунт и временно останавливают отдельные зависимости.

```powershell
$env:COMPOSE_PROJECT_NAME = 'xuelingidentity'
$env:API_PORT = '18734'
docker compose build
docker compose up -d --no-build --wait
docker compose exec auth-service alembic check
python tests/identity_flow.py
python tests/identity_recovery.py
```

Для остановки используйте `docker compose down` в той же консоли. Тома сохраняются. Импорт realm выполняется при первом создании, изменения файла не перезаписывают существующий realm.

В PowerShell из корня задайте `$env:PYTHONPATH = "$PWD"`, затем перейдите в listing-service. На Python 3.13 в виртуальном окружении выполните
`python -m pip install -r requirements-test.txt`, затем `python -m unittest -v`.
В mobile-service выполните `flutter test`.

Для GitLab CI нужен Docker Runner без тега для API и отдельный Shell Runner
с тегом `flutter` и установленным Flutter 3.50.3 для мобильных тестов.
Для локальной сборки debug APK в контейнере выполните из корня
`docker build -t xueling-mobile ./mobile-service`. Путь внутри образа —
`/app/build/app/outputs/flutter-apk/app-debug.apk`.
