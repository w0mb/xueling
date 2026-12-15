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

Для Android-эмулятора в mobile-service выполните
`flutter run --dart-define=LISTING_API_URL=http://10.0.2.2:8731/api/v1`.
Для проверки двух ролей используйте разные устройства или эмуляторы.
Flutter и listing-service пока используют ключ устройства. Вход через Keycloak работает для auth-service и profile-service. Автоматического сопоставления прежних объявлений с учётными записями нет.

Стенд предназначен только для локальной разработки. В Compose используются тестовые пароли, MongoDB без аутентификации внутри сети Docker, HTTP на loopback и Keycloak start-dev со встроенной БД. Для сервера потребуются TLS, изоляция сетей и пользователей БД, секреты и постоянная внешняя БД провайдера.

## Язык приложения

Словари находятся в `mobile-service/assets/i18n/{ru,zh}.json`. Ключи и параметры вроде `{limit}` должны совпадать. Файл `legacy_plans.json` сопоставляет сохранённые ранее названия с ключами.

Кнопка языка позволяет выбрать русский, китайский или автоматический режим.
Ручной выбор сохраняется на устройстве. В автоматическом режиме приложение учитывает страну по IP, затем регион устройства (RU или CN), затем язык ОС. Резервный язык — русский.
При запросах к API приложение передаёт выбранный язык в `Accept-Language` и регион устройства в `X-Device-Region`. Регион может отличаться от фактического местоположения.

По умолчанию внешние запросы геолокации отключены. Для определения страны по IP передайте `--dart-define=GEO_COUNTRY_URL=https://geo.example.org/country` при запуске Flutter или `--build-arg GEO_COUNTRY_URL=...` при сборке Docker. Замените пример адресом доверенного сервиса, возвращающего JSON вида `{"country_code":"CN"}`. Сервис увидит IP и системную локаль, ключ устройства ему не передаётся. Запрос выполняется в фоне в автоматическом режиме с тайм-аутом 1,2 секунды.

## Структура backend

В `listing-service/src` слои domain, application, infrastructure и presentation разделяют правила, сценарии, хранение и HTTP. Внутри слоёв используются имена services и repositories из w0mb/API. DBManager предоставляет репозитории в одной транзакции.

В auth-service модули users и sessions размещены в `src/modules`, DBManager и модели PostgreSQL в `src/infrastructure`. В profile-service схемы, маршруты, сервис и репозиторий находятся в `src/api/profile`, обработчики RabbitMQ в `src/consumers`. Общие адаптеры OIDC, Redis и RabbitMQ лежат в `shared/`. Сборка обоих образов использует корень проекта как контекст.

## Вход и профиль

Относительно `/api/v1` доступны [схема auth](http://127.0.0.1:8731/api/v1/auth/openapi.json) и [схема профиля](http://127.0.0.1:8731/api/v1/profiles/openapi.json). Внешний API принимает access token в заголовке `Authorization: Bearer …`.

1. Для клиента `mobile-app` откройте системный браузер с Authorization Code, scope `openid` и PKCE S256. Генерируйте новые verifier, state и nonce для каждой попытки. Сверяйте state при возврате и nonce в проверенном ID token. В Keycloak разрешены `com.xueling.app:/oauth/callback` для приложения и `http://127.0.0.1:18733/callback` для локального теста. Клиентского секрета нет. Для эмулятора потребуется доступ к тому же issuer, например перенаправление порта через adb reverse.
2. После обмена кода вызовите `POST /auth/session`. Повторный вход с теми же issuer и subject возвращает прежний UUID. Оба API проверяют RS256 по JWKS, issuer, audience xueling-api, тип Bearer и время действия. Для приватных маршрутов profile-service дополнительно передаёт токен в `GET /internal/session` по внутренней сети. При недоступности auth-service запрос завершается с 503.
3. `GET /auth/me` возвращает UUID и роль. `DELETE /auth/session` отзывает локальную сессию по sid, включая последующие токены с тем же sid. Для полного выхода клиенту нужно также завершить SSO у провайдера и удалить локальные токены. Срок access token в тестовом realm — 300 секунд. Для блокировки администратор выполняет `docker compose exec auth-service python -m src.block <UUID>`. Операция отзывает все локальные сессии пользователя.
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

В listing-service на Python 3.13 в виртуальном окружении выполните
`python -m pip install -r requirements-test.txt`, затем `python -m unittest -v`.
В mobile-service выполните `flutter test`.

Для GitLab CI нужен Docker Runner без тега для API и отдельный Shell Runner
с тегом `flutter` и установленным Flutter 3.50.3 для мобильных тестов.
Для локальной сборки debug APK в контейнере выполните из корня
`docker build -t xueling-mobile ./mobile-service`. Путь внутри образа —
`/app/build/app/outputs/flutter-apk/app-debug.apk`.
