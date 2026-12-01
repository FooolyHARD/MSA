# Архитектурные диаграммы

Используется иерархия **C4: System Context → Container → Component**. Уровень Code по замечанию защиты исключён. Каждый C3 раскрывает один прикладной контейнер C2; соседние сервисы показаны контейнерами, а не их внутренними компонентами.

## Обзор

| Схема | Область | Изображение | Исходник |
|---|---|---|---|
| DDD Context Map | Бизнес-контексты, upstream/downstream и отношения интеграции | [SVG](context-map.svg) | [PlantUML](context-map.puml) |
| C1 — System Context | Платформа, акторы и внешние системы | [SVG](c4-context.svg) | [C4-PlantUML](c4-context.puml) |
| C2 — Container | Два клиента, Gateway, восемь бизнес-сервисов, БД и брокер | [SVG](c4-container.svg) | [C4-PlantUML](c4-container.puml) |

## Компонентные диаграммы C3

| Контейнер | Изображение | Исходник |
|---|---|---|
| Мобильное приложение | [SVG](c4-component-mobile.svg) | [C4-PlantUML](c4-component-mobile.puml) |
| Панель оператора | [SVG](c4-component-admin.svg) | [C4-PlantUML](c4-component-admin.puml) |
| API Gateway | [SVG](c4-component-gateway.svg) | [C4-PlantUML](c4-component-gateway.puml) |
| Customer Service | [SVG](c4-component-customer.svg) | [C4-PlantUML](c4-component-customer.puml) |
| Fleet Service | [SVG](c4-component-fleet.svg) | [C4-PlantUML](c4-component-fleet.puml) |
| Discovery Service | [SVG](c4-component-discovery.svg) | [C4-PlantUML](c4-component-discovery.puml) |
| Rental Service | [SVG](c4-component.svg) | [C4-PlantUML](c4-component.puml) |
| Pricing Service | [SVG](c4-component-pricing.svg) | [C4-PlantUML](c4-component-pricing.puml) |
| Billing Service | [SVG](c4-component-billing.svg) | [C4-PlantUML](c4-component-billing.puml) |
| Geo Service | [SVG](c4-component-geo.svg) | [C4-PlantUML](c4-component-geo.puml) |
| Notification Service | [SVG](c4-component-notification.svg) | [C4-PlantUML](c4-component-notification.puml) |

Это полный набор C3 прикладных контейнеров нашей платформы. Базы и Kafka остаются инфраструктурными контейнерами: внутреннее устройство PostgreSQL/Kafka не проектируется как компоненты нашего приложения. Внешние ЮKassa, S3 и SMS/email-сервисы тоже не раскрываются изнутри.

## Нотация и сборка

Диаграммы построены стандартными макросами локальной [C4-PlantUML v2.12.0](vendor/C4-PlantUML/README.md): Person, System, System_Ext, Container, ContainerDb, ContainerQueue, Component, System_Boundary, Container_Boundary и Rel. У элементов явно указаны тип, назначение и (для контейнеров/компонентов) технология; у межпроцессных связей — назначение и протокол. Легенда создаётся библиотекой. На схемах нет UML-классов. C3 — проектная декомпозиция, а не автоматически извлечённая схема готового кода.

PlantUML — формат исходника и средство построения изображения. C4 — модель архитектурных представлений; её можно рисовать различными инструментами. Здесь выбран узнаваемый стиль библиотеки вместо обычных UML-прямоугольников. Основание: [официальное описание нотации C4](https://c4model.com/diagrams/notation), [область компонентной диаграммы](https://c4model.com/diagrams/component).

В соответствии с ранее заданным оформлением заголовков на изображениях нет; тип/область указаны в этом индексе, имена сервисов — на границах. Фон белый (скрипт добавляет явную SVG-подложку для разных просмотрщиков), легенды сохранены.

Библиотека сохранена в репозитории с лицензией, сетевых include для построения не требуется. Проверенная версия рендера — PlantUML 1.2025.2. Команда из корня:

```bash
./scripts/render-diagrams.sh /absolute/path/to/plantuml.jar
```
