# Лабораторная работа №1. Декомпозиция системы на микросервисы

**Вариант 1114:** сервис аренды самокатов, **5 млн пользователей, 5 000 RPS**, три команды разработки.

## Артефакты

- [Декомпозиция, владение данными, сценарии и отказы](architecture/decomposition.md).
- [Context Map с upstream/downstream и отношениями DDD](architecture/context-map.svg), [исходник](architecture/context-map.puml).
- [Каталог восьми сервисов и полный реестр 149 HTTP-операций](architecture/service-catalog.md).
- [ADR-001 — границы сервисов и две альтернативы](architecture/ADR-001.md).
- [ADR-002 — завершение аренды, фото в S3 и действия администратора](architecture/ADR-002.md).
- [C1, C2 и одиннадцать C3 в нотации C4](architecture/diagrams.md). Уровень Code исключён.
- [ЮKassa, S3, SMS и email: внешние интеграции](architecture/integrations.md).
- [Соответствие замечаниям защиты](architecture/review-changes.md).

Исходники C4 используют локальную библиотеку C4-PlantUML, SVG сохраняются рядом. Сборка: `./scripts/render-diagrams.sh /absolute/path/to/plantuml.jar`.

## Основание и допущения

Использованы лекции из локального `docs/`: business capabilities → subdomains → bounded contexts → сервисы; cohesion/coupling, database ownership, Context Map/ACL, Conway и проверка независимости релизов. Каталог `docs/` исключён из Git; ссылки на локальные лекции не требуются для чтения артефактов в GitHub.

Нагрузка 5 000 RPS трактуется как пиковый клиентский HTTP-трафик; телеметрия и бинарные загрузки рассчитываются отдельно. Числа свежести, лимиты фото и сроки хранения — проектные гипотезы. Результат — архитектурный проект; приложение и нагрузочные испытания в эту работу не входят.
