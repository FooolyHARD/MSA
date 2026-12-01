# Каталог микросервисов и API

Вариант **1114**: **5 млн пользователей, 5 000 RPS**, три команды. Восемь бизнес-сервисов; команда A — Customer, Rental, Notification; B — Fleet, Discovery, Geo; C — Pricing, Billing. У каждого сервиса приватные данные и независимый deployment. Проектный стек: backend Java 21 / Spring Boot, приложение Flutter/Dart, панель React/TypeScript, Gateway Envoy; это выбранные технологии, а не готовая реализация.

## Правила контрактов

Ниже приведён полный реестр HTTP-операций для согласованного объёма лабы: клиентские сценарии, поддержка, администрирование, интеграции и восстановление проекций. Это не выборка по 3–4 ручки. Новые возможности за рамками задания (подписки, промокоды, маршрутизация по улицам) не заявляются.

Все HTTP API имеют префикс `/api/v1` (опущен в таблицах; `/.well-known/jwks.json` и webhooks публикуются по отдельным стабильным маршрутам). Клиентские API доступны через Gateway. `/internal` — service identity/mTLS, закрыты от клиента; `/admin` — RBAC, отдельные scopes и аудит. Чужой ресурс не доступен по знанию ID. Выбор userId в пользовательском запросе не заменяет субъект токена.

Для всех создающих бизнес-операций/повторов требуется `Idempotency-Key` в пределах субъекта и маршрута; тот же ключ с другим телом → `409`. Операции изменения версий используют `If-Match`/expectedVersion. Списки — cursor/limit, геозапросы — предел bbox/radius/числа точек. Ошибки: `400` валидация, `401/403` доступ, `404` ресурс, `409` конфликт состояния, `422` бизнес-запрет, `429` лимит, `503` обязательная зависимость. Длительные процессы отвечают `202` и ID статуса. Создание ресурса — `201`, чтение — `200`, удаление/идемпотентное подтверждение — `204` либо ресурс результата.

Служебные `GET /health/live`, `GET /health/ready`, `GET /metrics` есть у каждого развёртываемого backend, доступны только платформе и не расширяют бизнес-API. Saga-команды передаются через Kafka и перечислены отдельно: нет публичного HTTP `unlock`, обходящего аренду, или клиентского `capture`, обходящего Billing.

## 1. Customer Service

**Bounded context:** Customer. **Команда-владелец:** A.

**Responsibility:** Профили, аутентификация по одноразовому коду, сессии, согласия и право аренды. Выдаёт JWT; не отправляет сообщения самостоятельно.

**Owned Data:** User, RentalEligibility, Session, VerificationChallenge (хеш кода, TTL и число попыток), Consent, AuditRecord

**Dependencies:** Notification через Kafka; готовая JWT/OTP-библиотека внутри сервиса.

**Communication:** REST + Kafka. RentalEligibilityChanged, UserProfileChanged, NotificationRequested (OTP с ограниченным сроком).

**Scalability и отказ:** Stateless API, индексы userId/контакта, rate limit на OTP и отдельный пул аутентификации. При отказе провайдера сообщений работают действующие сессии, поиск и завершение поездки.

**API:**

| Метод и путь | Доступ | Назначение |
|---|---|---|
| `POST /users` | Публичный | Зарегистрировать профиль после подтверждения контакта |
| `GET /users/me` | Пользователь | Получить профиль |
| `PATCH /users/me` | Пользователь | Изменить профиль |
| `DELETE /users/me` | Пользователь | Запросить удаление/обезличивание с учётом обязательств хранения |
| `POST /auth/challenges` | Публичный | Создать OTP challenge по телефону/email; одинаковый ответ для защиты контактов |
| `POST /auth/challenges/{id}/verify` | Публичный | Проверить код и выдать сессию либо verificationToken |
| `POST /auth/token/refresh` | Сессия | Обновить токены |
| `POST /auth/logout` | Сессия | Отозвать текущую сессию |
| `GET /auth/sessions` | Пользователь | Перечислить свои сессии |
| `DELETE /auth/sessions/{id}` | Пользователь | Отозвать собственную сессию |
| `GET /.well-known/jwks.json` | Публичный | Опубликованные ключи проверки JWT |
| `POST /users/me/contact-changes` | Пользователь | Запросить смену контакта с OTP |
| `POST /users/me/contact-changes/{id}/confirm` | Пользователь | Подтвердить новый контакт |
| `GET /users/me/consents` | Пользователь | Посмотреть согласия |
| `PUT /users/me/consents/{type}` | Пользователь | Установить/отозвать согласие с версией условий |
| `GET /internal/users/{id}/rental-eligibility` | Service | Актуальный допуск, версия и observedAt |
| `GET /internal/users/{id}/notification-contact` | Service | Минимальный контакт по разрешённому назначению |
| `GET /admin/users` | Оператор | Поиск пользователей с пагинацией и аудитом доступа |
| `GET /admin/users/{id}` | Оператор | Профиль для поддержки |
| `PUT /admin/users/{id}/restriction` | Оператор | Установить/снять ограничение с причиной |
| `GET /admin/users/{id}/audit` | Оператор | История административных действий |

## 2. Fleet Service

**Bounded context:** Fleet. **Команда-владелец:** B.

**Responsibility:** Парк, техническая доступность, резерв с lease/fencing token, связь с устройством и телеметрия. Единственный владелец физического состояния самоката.

**Owned Data:** Scooter, Location (сырая телеметрия), Reservation, DeviceCommand, MaintenanceTask, AuditRecord

**Dependencies:** Устройства по MQTT/TLS; Kafka.

**Communication:** REST + Kafka. Вход: UnlockScooter, LockScooter, ReleaseReservation, QuarantineScooter. Выход: ScooterStateChanged, LocationUpdated, ScooterUnlocked, ScooterLocked, DeviceCommandFailed.

**Scalability и отказ:** Раздельные workers команд и телеметрии, партиции scooterId, атомарное резервирование. Не освобождает самокат с неизвестным замком при истечении lease.

**API:**

| Метод и путь | Доступ | Назначение |
|---|---|---|
| `GET /scooters/{id}` | Пользователь | Текущее публичное состояние конкретного самоката |
| `GET /admin/scooters` | Оператор | Парк по городу/статусу, пагинация |
| `POST /admin/scooters` | Оператор | Зарегистрировать устройство и самокат |
| `GET /admin/scooters/{id}` | Оператор | Техническая карточка |
| `PATCH /admin/scooters/{id}` | Оператор | Изменить технические атрибуты |
| `PATCH /admin/scooters/{id}/maintenance` | Оператор | Назначить/завершить обслуживание |
| `POST /admin/scooters/{id}/retire` | Оператор | Вывести из эксплуатации, без удаления истории |
| `GET /admin/scooters/{id}/telemetry` | Оператор | Ограниченный временной диапазон телеметрии |
| `GET /admin/scooters/{id}/commands` | Оператор | История команд устройства |
| `POST /admin/scooters/{id}/reconcile` | Оператор | Сверить замок и установить безопасное состояние |
| `POST /admin/scooters/{id}/quarantine` | Оператор | Карантин с причиной |
| `POST /internal/reservations` | Service | Атомарный резерв по scooterId/tripId/operationId |
| `GET /internal/reservations/{id}` | Service | Состояние резерва и fencing token |
| `POST /internal/reservations/{id}/renew` | Service | Продлить живой lease |
| `POST /internal/reservations/{id}/release` | Service | Идемпотентно освободить, если состояние устройства позволяет |
| `GET /internal/device-commands/{id}` | Service | Сверить результат исходной команды |
| `GET /internal/scooters/{id}/state` | Service | Авторитетное состояние замка/резерва для сверки |
| `POST /internal/exports` | Service | Создать согласованный снимок парка с watermark |
| `GET /internal/exports/{id}` | Service | Статус и страничные данные снимка |

## 3. Discovery Service

**Bounded context:** Discovery. **Команда-владелец:** B.

**Responsibility:** Поисковый продукт: геопоиск, фильтрация, ранжирование, карточки доступности, кластеры карты и поиск подходящих парковок. Только чтение проекций в пользовательском пути; не резервирует самокат.

**Owned Data:** SearchProjection, ParkingProjection, TariffSummaryProjection, GeoIndex, ProjectionCheckpoint, RebuildJob. Источники истины — Fleet/Geo/Pricing; индекс принадлежит Discovery.

**Dependencies:** События Fleet, Geo и Pricing; их снимки для восстановления. Нет синхронного обхода соседей на каждый поиск.

**Communication:** REST + Kafka. Потребляет ScooterStateChanged, LocationUpdated, GeofencePublished, TariffPublished; восстанавливает проекции по snapshot + replay.

**Scalability и отказ:** Горизонтальные read-реплики, геопартиции/тайлы, кэш, лимиты bbox/radius. Отдельно масштабируются projection workers. Версионированное переключение индекса без смешения снимков.

**API:**

| Метод и путь | Доступ | Назначение |
|---|---|---|
| `GET /scooters/nearby` | Пользователь | lat/lon/radius, заряд, модель, лимит и сортировка |
| `POST /scooters/search` | Пользователь | Составной поиск по bbox/полигону и фильтрам с курсором |
| `GET /scooters/{id}/discovery-card` | Пользователь | Проекция карточки: заряд, расстояние, свежесть, тарифная справка |
| `GET /map/clusters` | Пользователь | Кластеры количества доступных самокатов по bbox/zoom |
| `GET /map/tiles/{z}/{x}/{y}` | Пользователь | Ограниченный тайл объектов карты с ETag |
| `GET /map/zones` | Пользователь | Проекция зон по bbox и типу |
| `GET /parking/nearby` | Пользователь | Подходящие парковки рядом по радиусу |
| `GET /parking/{id}/discovery-card` | Пользователь | Справочная карточка парковки и правила |
| `GET /search/filters` | Пользователь | Доступные фильтры, модели и диапазоны по городу |
| `GET /search/coverage` | Пользователь | Поддерживаемые города и покрытие поиска |
| `GET /admin/discovery/projections` | Оператор | Лаг, версии источников и watermark проекций |
| `POST /admin/discovery/rebuilds` | Оператор | Запустить восстановление индекса из снимков и событий |
| `GET /admin/discovery/rebuilds/{id}` | Оператор | Прогресс, ошибки, версия нового индекса |
| `POST /admin/discovery/rebuilds/{id}/cancel` | Оператор | Остановить ещё не переключённую сборку |
| `POST /admin/discovery/cache-invalidations` | Оператор | Точечно сбросить тайлы/город после исправления данных |

Выделение обосновано поисковым языком, индексом, ранжированием и профилем нагрузки (гипотеза: 70% клиентских RPS), а не количеством endpoints. Парковки и тарифные справки — проекции для выбора; окончательное разрешение парковки даёт Geo, резерв — Fleet, цену фиксирует Pricing/Rental. Добавление ручек не меняет владельцев исходных данных.

## 4. Rental Service

**Bounded context:** Rental. **Команда-владелец:** A.

**Responsibility:** Жизненный цикл поездки, saga, стоимость по снимку тарифа, нарушения/штрафы, фото парковки и административное завершение.

**Owned Data:** Trip, Fine, RentalProcess, TripPhoto (метаданные), FinishEvidence, AdminAction, IdempotencyRecord, снимки тарифов/геоправил и проекция допуска. Бинарные фото — в приватном bucket S3, под управлением Rental.

**Dependencies:** Fleet, Customer, Pricing, Geo; Billing и Notification через Kafka; внешнее S3-совместимое хранилище.

**Communication:** REST + Kafka. Вход: подтверждения Fleet/Billing, допуски и версии правил. Выход: AuthorizePayment, UnlockScooter, LockScooter, ReleaseReservation, QuarantineScooter, TripChargeRequested, FineAssessed, ChargeAdjusted, TripCompleted, NotificationRequested.

**Scalability и отказ:** Stateless API и отдельные workers saga/photo/outbox; optimistic locking, уникальная незавершённая поездка пользователя. Фото идут напрямую в S3, не через API-процесс.

**API:**

| Метод и путь | Доступ | Назначение |
|---|---|---|
| `POST /trips` | Пользователь | Запустить saga старта, вернуть 202 и tripId |
| `GET /trips/{id}` | Владелец | Статус поездки и процесса |
| `GET /users/me/trips` | Пользователь | История поездок с курсором |
| `GET /users/me/trips/active` | Пользователь | Текущая незавершённая поездка |
| `POST /trips/{id}/cancel-start` | Владелец | Отменить ещё не активированную поездку; saga сверяет физический результат |
| `POST /trips/{id}/finish-check` | Владелец | Предварительно проверить парковку, координаты и необходимость фото |
| `POST /trips/{id}/finish` | Владелец | Завершить: координаты, точность, photoIds; вернуть 202 |
| `GET /trips/{id}/route` | Владелец | Маршрут поездки с ограничением диапазона |
| `GET /trips/{id}/cost` | Владелец | Предварительная/итоговая стоимость по снимку тарифа |
| `POST /trips/{id}/photos/upload-intents` | Владелец | photoId и короткоживущий presigned PUT URL для фиксированного объекта |
| `POST /trips/{id}/photos/{photoId}/confirm` | Владелец | Проверить загруженный объект и связать с поездкой |
| `GET /trips/{id}/photos` | Владелец | Метаданные и статусы проверки фото |
| `DELETE /trips/{id}/photos/{photoId}` | Владелец | Удалить неподанное доказательство; подтверждённое хранится по политике |
| `GET /trips/{id}/fines` | Владелец | Штрафы и основания |
| `GET /fines/{id}` | Владелец | Детали штрафа |
| `POST /fines/{id}/appeals` | Владелец | Зарегистрировать оспаривание с доказательствами |
| `GET /admin/trips` | Оператор | Поиск поездок по пользователю/самокату/состоянию |
| `GET /admin/trips/{id}` | Оператор | Поездка, saga и доступные доказательства |
| `POST /admin/trips/{id}/finish` | Оператор с rental:force-finish | Самостоятельно завершить аренду с reason, evidence и effectiveEndedAt |
| `POST /admin/trips/{id}/reconcile` | Оператор | Сверить зависшую saga без создания новой операции |
| `GET /admin/trips/{id}/audit` | Оператор | Переходы, ручные действия и корректировки |
| `GET /admin/trips/{id}/photos/{photoId}/download-url` | Оператор | Выдать временную ссылку чтения с аудитом |
| `POST /admin/trips/{id}/photos/{photoId}/review` | Оператор | Проверить фото/исключение по доказательствам |
| `POST /admin/trips/{id}/charges/adjustments` | Оператор | Корректировка начисления с основанием, без изменения тарифа задним числом |
| `POST /admin/trips/{id}/fines` | Оператор | Начислить обоснованный штраф с версией правила |
| `POST /admin/fines/{id}/cancel` | Оператор | Отмена и денежная корректировка/возврат |
| `POST /admin/fines/{id}/appeals/{appealId}/resolve` | Оператор | Решение по оспариванию |

**Принудительное завершение:** `POST /admin/trips/{id}/finish` принимает `reason`, `evidence`, `effectiveEndedAt`, `settlementPolicy` и expectedVersion. Актор берётся из токена, не из тела. Если замок подтверждён — обычное завершение. Если связи нет, администратор может остановить аренду/тарификацию по доказательствам: `completionMode=ADMIN_OVERRIDE`, аудит и `QuarantineScooter`, без утверждения о закрытом замке. Самокат нельзя выдать снова до подтверждённой сверки. Компенсация/возврат идут через ChargeAdjusted, а не ручное изменение Payment. Подробности — [ADR-002](ADR-002.md).

## 5. Pricing Service

**Bounded context:** Pricing. **Команда-владелец:** C.

**Responsibility:** Тарифные планы, версии и котировки. Публикация новых правил не изменяет условия начавшейся поездки.

**Owned Data:** Tariff, TariffVersion, Quote, AuditRecord; денежные значения в минимальных единицах валюты, явные правила округления.

**Dependencies:** Kafka; нет зависимости от Billing или Fleet.

**Communication:** REST + Kafka. TariffPublished с версией, периодом действия и параметрами формулы для Rental/Discovery.

**Scalability и отказ:** Read-реплики и кэш неизменяемых версий; независимый выпуск тарифов. При отказе Rental продолжает расчёт по снимку и допускает новые старты только по действующим условиям.

**API:**

| Метод и путь | Доступ | Назначение |
|---|---|---|
| `GET /tariffs` | Пользователь | Предложения по городу и продукту |
| `GET /tariffs/{id}` | Пользователь | Опубликованный тариф |
| `GET /tariffs/{id}/versions/{version}` | Пользователь | Неизменяемые условия версии |
| `POST /quotes` | Пользователь / Service | Котировка по городу, продукту и времени; сумма, валюта и TTL |
| `GET /quotes/{id}` | Владелец / Service | Проверить принятую котировку |
| `GET /admin/tariffs` | Оператор | Тарифы и черновики с пагинацией |
| `POST /admin/tariffs` | Оператор | Создать тарифный план |
| `POST /admin/tariffs/{id}/versions` | Оператор | Создать черновую версию |
| `PATCH /admin/tariffs/{id}/versions/{version}` | Оператор | Редактировать только черновик |
| `POST /admin/tariffs/{id}/publish` | Оператор | Опубликовать версию с периодом действия |
| `POST /admin/tariffs/{id}/archive` | Оператор | Прекратить новые продажи, сохранив историю |
| `POST /admin/tariffs/{id}/preview` | Оператор | Проверить расчёт на примере времени/длительности |
| `GET /admin/tariffs/{id}/audit` | Оператор | История публикаций |
| `POST /internal/exports` | Service | Снимок опубликованных версий с watermark |
| `GET /internal/exports/{id}` | Service | Статус и данные снимка |

## 6. Billing Service

**Bounded context:** Billing. **Команда-владелец:** C.

**Responsibility:** Денежные обязательства, авторизация, списание, отмена, возврат, долг и сверка. ACL интеграции с ЮKassa API v3.

**Owned Data:** Payment, PaymentAttempt, Authorization, Refund, Charge, LedgerEntry, Debt, PaymentMethodToken, AuditRecord. Без PAN/CVV.

**Dependencies:** ЮKassa (HTTPS API v3 и входящие уведомления), Kafka. Суммы задаёт Rental, без чтения его БД.

**Communication:** REST + Kafka. Вход: AuthorizePayment, TripChargeRequested, VoidAuthorization, FineAssessed, ChargeAdjusted. Выход: PaymentAuthorized, PaymentDeclined, PaymentCaptured, PaymentFailed, NotificationRequested.

**Scalability и отказ:** Workers по очереди платежей, лимиты ЮKassa, последовательность по paymentId, уникальный chargeId и Idempotence-Key. Долг проверяется локально перед авторизацией.

**API:**

| Метод и путь | Доступ | Назначение |
|---|---|---|
| `GET /users/me/payment-methods` | Пользователь | Сохранённые разрешённые методы, без реквизитов карты |
| `POST /users/me/payment-method-setup-sessions` | Пользователь | Сессия сохранения метода через ЮKassa с согласием |
| `DELETE /users/me/payment-methods/{id}` | Владелец | Убрать метод из дальнейшего использования |
| `PUT /users/me/default-payment-method` | Пользователь | Выбрать метод по умолчанию |
| `GET /users/me/payments` | Пользователь | История платежей |
| `GET /payments/{id}` | Владелец | Статус платежа |
| `GET /payments/{id}/refunds` | Владелец | Возвраты платежа |
| `GET /users/me/debt` | Пользователь | Подтверждённая задолженность |
| `POST /users/me/debt-payment-sessions` | Пользователь | Погасить долг через платёжное подтверждение ЮKassa |
| `GET /internal/users/{id}/payment-eligibility` | Service | Авторитетная проверка долга/возможности авторизации |
| `GET /internal/payments/by-operation/{operationId}` | Service | Сверка исходной операции saga |
| `POST /webhooks/yookassa` | ЮKassa ingress | Сохранить уведомление и подтвердить статус через API ЮKassa |
| `GET /admin/payments` | Оператор | Поиск по userId/tripId/chargeId/состоянию |
| `GET /admin/payments/{id}` | Оператор | Журнал платежа без секретов |
| `POST /admin/payments/{id}/refunds` | Оператор | Идемпотентный полный/частичный возврат в пределах списанного |
| `POST /admin/payments/{id}/reconcile` | Оператор | Сверить по сохранённому providerPaymentId |
| `POST /admin/payments/{id}/retry` | Оператор | Продолжить допустимую попытку после сверки, не дублировать списание |
| `GET /admin/payments/{id}/audit` | Оператор | Попытки, ключи операций и аудит без секретов |
| `GET /admin/refunds/{id}` | Оператор | Статус возврата |
| `GET /admin/debts` | Оператор | Реестр долгов с пагинацией |

**ЮKassa:** внутренний авторизованный платёж соответствует подтверждённому `waiting_for_capture`; списание — `succeeded`, отмена — `canceled`. Billing хранит providerPaymentId и устойчивый `Idempotence-Key`. Обработчик webhook не предполагает универсальной подписи ЮKassa: применяет ограничения ingress по документации и проверяет объект авторизованным GET к API до денежного перехода. Схема двухстадийной оплаты, сроки capture, автоплатёж и метод оплаты проверяются по договору/возможностям ЮKassa. Превышение суммы авторизации не маскируется capture: отдельное обязательство/согласованный платёж остатка. См. [интеграции](integrations.md).

## 7. Geo Service

**Bounded context:** Geo Policy. **Команда-владелец:** B.

**Responsibility:** Эксплуатационные зоны, парковки, ограничения движения и их версии. Определяет разрешение/запрет, не начисляет штраф.

**Owned Data:** Geofence, ParkingArea, ZonePolicyVersion, CityPolicy, AuditRecord.

**Dependencies:** Kafka; координаты и точность получает через контракт.

**Communication:** REST + Kafka. GeofencePublished с версией и снимком/ссылкой на него для Rental и Discovery.

**Scalability и отказ:** PostGIS, пространственные индексы, кэш версий, независимые реплики проверок. Ограничение количества точек в пакетной проверке.

**API:**

| Метод и путь | Доступ | Назначение |
|---|---|---|
| `GET /geofences` | Пользователь / Service | Зоны по городу, типу и опубликованной версии |
| `GET /geofences/{id}` | Пользователь / Service | Конкретная зона |
| `GET /geofences/{id}/versions/{version}` | Service | Неизменяемая версия геометрии и правил |
| `POST /zone-checks` | Пользователь / Service | Точка, точность, время и действие: старт/движение/парковка |
| `POST /zone-checks/batch` | Service | Пакетная проверка ограниченного числа точек |
| `GET /parking-areas/{id}` | Пользователь / Service | Авторитетное правило парковки |
| `GET /admin/geofences` | Оператор | Зоны/черновики с фильтрами |
| `POST /admin/geofences` | Оператор | Создать зону |
| `POST /admin/geofences/{id}/versions` | Оператор | Создать версию |
| `PATCH /admin/geofences/{id}/versions/{version}` | Оператор | Изменить черновик |
| `POST /admin/geofences/{id}/validate` | Оператор | Валидность полигона и пересечения |
| `POST /admin/geofences/{id}/publish` | Оператор | Опубликовать новую версию |
| `POST /admin/geofences/{id}/archive` | Оператор | Прекратить действие с сохранением истории |
| `GET /admin/geofences/{id}/audit` | Оператор | История изменения зон |
| `POST /internal/exports` | Service | Создать снимок зон/парковок с watermark |
| `GET /internal/exports/{id}` | Service | Статус и данные снимка |

## 8. Notification Service

**Bounded context:** Communication. **Команда-владелец:** A.

**Responsibility:** Доставка SMS на телефон и email на почту, шаблоны, настройки, повторы и статусы. Не определяет результат поездки или платежа.

**Owned Data:** Notification, DeliveryAttempt, TemplateVersion, ChannelPreference, ProviderCallback, Inbox/Outbox. Контакт — минимальный снимок получателя для задания с ретенцией.

**Dependencies:** Внешние SMS- и email-провайдеры по HTTPS; Kafka.

**Communication:** REST + Kafka. Вход NotificationRequested от Customer/Rental/Billing; выход NotificationDelivered / NotificationFailed. TripCompleted и PaymentCaptured не дублируют явный запрос доставки.

**Scalability и отказ:** Изолированные очереди/лимиты каналов, TTL OTP, backoff и DLQ. Сбой email не блокирует SMS, сбой обоих не останавливает активную аренду.

**API:**

| Метод и путь | Доступ | Назначение |
|---|---|---|
| `GET /users/me/notification-preferences` | Пользователь | Настройки каналов и необязательных сообщений |
| `PUT /users/me/notification-preferences` | Пользователь | Изменить настройки; не отключает необходимые OTP |
| `GET /users/me/notifications` | Пользователь | История безопасного содержимого без OTP |
| `GET /notifications/{id}` | Владелец | Статус доставки без секретного содержимого |
| `POST /internal/notifications` | Service | Альтернативный вход для несобытийного отправителя с requestId и TTL |
| `GET /internal/notifications/{id}` | Service | Результат принятого запроса |
| `POST /webhooks/sms-provider` | Provider ingress | Проверенный callback SMS-провайдера |
| `POST /webhooks/email-provider` | Provider ingress | Проверенный callback email-провайдера |
| `GET /admin/notifications` | Оператор | Поиск заданий/ошибок без кодов и полных контактов |
| `GET /admin/notifications/{id}/attempts` | Оператор | Попытки доставки с редактированными данными |
| `POST /admin/notifications/{id}/retry` | Оператор | Повтор только в пределах TTL и политики |
| `GET /admin/notification-templates` | Оператор | Шаблоны и версии |
| `POST /admin/notification-templates` | Оператор | Создать шаблон |
| `POST /admin/notification-templates/{id}/versions` | Оператор | Создать версию шаблона |
| `POST /admin/notification-templates/{id}/publish` | Оператор | Опубликовать проверенную версию |
| `POST /admin/notification-templates/{id}/test` | Оператор | Тестовый рендер без реальной отправки |
