# Розділ 2. Проєктування архітектури системи

Документ описує архітектуру «Сусіда» за моделлю C4 (рівні Context, Container, Component), модель даних, контракт API та алгоритми критичних вузлів у форматі Docs-as-Code (Mermaid, OpenAPI, SQL). Вимоги наведено у [srs.md](./srs.md), архітектурне рішення щодо доставки подій у [ADR-001](./adr/0001-choice-of-technology.md).

- [2.1. C4 Level 1: System Context](#c4-level-1-system-context)
- [2.1. C4 Level 2: Container](#c4-level-2-container)
- [2.2. C4 Level 3: Component (Trust Engine)](#c4-level-3-component-trust-engine)
- [2.3. Архітектурні рішення (ADR)](#23-архітектурні-рішення-adr)
- [Матриця трасування вимог на контейнери](#матриця-трасування-вимог-на-контейнери)
- [2.4. Проєктування та документування моделей даних](#24-проєктування-та-документування-моделей-даних)
- [2.5. Специфікація міжсервісних контрактів (API)](#25-специфікація-міжсервісних-контрактів-api)
- [2.6. Моделювання логіки критичних вузлів](#26-моделювання-логіки-критичних-вузлів)
- [2.7. Інтеграційний аудит та верифікація цілісності доменів](#27-інтеграційний-аудит-та-верифікація-цілісності-доменів)

## 2.1. Контекстне та контейнерне моделювання системи (C4 Model)

## C4 Level 1: System Context

```mermaid
C4Context
  title Система «Сусід»: діаграма контексту (рівень 1)

  Person(customer, "Замовник", "Шукає майстра, підтверджує виконання")
  Person(master, "Майстер", "Виконує замовлення")
  Person(moderator, "Модератор", "Модерує відгуки та акаунти")

  System(susid, "Сусід", "Платформа локальних послуг із рейтингом довіри")
  System_Ext(telegram, "Telegram Bot API", "Сповіщення, вхід, контакт для верифікації")

  Rel(customer, susid, "Користується", "HTTPS")
  Rel(master, susid, "Користується", "HTTPS")
  Rel(moderator, susid, "Модерує", "HTTPS")
  Rel(susid, telegram, "Сповіщення, оновлення бота", "Bot API / HTTPS")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Опис діаграми рівня 1

| Елемент | Тип | Призначення | Вимоги |
|---|---|---|---|
| Замовник | Person | Створює запити, підтверджує виконання, залишає відгуки | [SRS-FUN-11](./srs.md#srs-fun-11), [SRS-FUN-17](./srs.md#srs-fun-17) |
| Майстер | Person | Веде профіль, змінює статус замовлення, отримує підказку | [SRS-FUN-07](./srs.md#srs-fun-07), [SRS-FUN-39](./srs.md#srs-fun-39) |
| Модератор | Person | Перевіряє документи, чергу підозрілих відгуків, блокує акаунти | [SRS-FUN-06](./srs.md#srs-fun-06), [SRS-FUN-32](./srs.md#srs-fun-32) |
| Сусід | System | Предмет проєктування | [srs.md, розділ 1](./srs.md#1-system-context-контекст-системи) |
| Telegram Bot API | System_Ext | Зовнішній сервіс доставки сповіщень і верифікації контакту | [SRS-FUN-02](./srs.md#srs-fun-02), [SRS-FUN-05](./srs.md#srs-fun-05), [SRS-FUN-36](./srs.md#srs-fun-36) |

| Зв'язок | Протокол | Примітка |
|---|---|---|
| Користувачі → Сусід | HTTPS (TLS 1.2+) | [SRS-NFR-SEC-04](./srs.md#srs-nfr-sec-04) |
| Сусід → Telegram | Bot API / HTTPS | Вихідні виклики; ізоляція відмов [SRS-NFR-REL-03](./srs.md#srs-nfr-rel-03) |

Користувачі отримують сповіщення та передають контакт через клієнт Telegram (протокол MTProto); цей обмін відбувається поза межами системи, тому на діаграмі не показаний.

## C4 Level 2: Container

Діаграму контейнерів розділено на чотири вигляди за відповідальністю, щоб підписи зв'язків залишалися читабельними. Усі вигляди описують одну й ту саму систему; контейнери з'являються у кількох виглядах із тими самими назвами. Збір метрик Prometheus показано для Web Application і Trust Engine; Outbox Relay і Vision Worker експортують метрики за тим самим протоколом (HTTP GET /metrics).

### Частина 1. Вхідний трафік і доставка подій

```mermaid
C4Container
  title Рівень 2 (частина 1): вхідний трафік і доставка подій

  Person(user, "Користувачі", "Замовник, майстер, модератор")
  System_Ext(telegram, "Telegram Bot API", "Месенджер")

  System_Boundary(susid, "Сусід") {
    Container(proxy, "Reverse Proxy", "Nginx", "TLS, rate limiting")
    Container(web, "Web Application", "Flask, Gunicorn", "UI, REST API, RBAC")
    Container(bot, "Telegram Bot", "aiogram", "Команди, контакт")
    Container(relay, "Outbox Relay", "Python", "Публікує події")
    ContainerDb(db, "PostgreSQL", "PostgreSQL 16", "Джерело істини, outbox")
    ContainerQueue(redis, "Redis", "Redis 7", "Брокер, cache, ліміти")
  }

  Rel(user, proxy, "Запити", "HTTPS")
  Rel(proxy, web, "Проксує", "HTTP/1.1")
  Rel(bot, proxy, "Викликає API", "REST / HTTPS")
  Rel(bot, telegram, "Оновлення", "Bot API / HTTPS")
  Rel(web, db, "Дані, outbox", "SQL / TCP 5432")
  Rel(web, redis, "Cache, ліміти", "RESP / TCP 6379")
  Rel(relay, db, "Читає outbox", "SQL / TCP 5432")
  Rel(relay, redis, "Ставить задачі", "Celery / RESP")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Частина 2. Worker-процеси, черги та база даних

```mermaid
C4Container
  title Рівень 2 (частина 2): worker-процеси, черги та база даних

  System_Boundary(susid, "Сусід") {
    ContainerQueue(redis, "Redis", "Redis 7", "Черги Celery")
    Container(trust, "Trust Engine", "Celery worker", "Рейтинг, антинакрутка")
    Container(vision, "Vision Worker", "Celery worker, CLIP", "Аналіз фото")
    Container(support, "Support Worker", "Celery worker", "Сповіщення, очищення")
    ContainerDb(db, "PostgreSQL", "PostgreSQL 16", "Дані")
  }

  Rel(trust, redis, "Задачі trust", "Celery / RESP")
  Rel(vision, redis, "Задачі vision", "Celery / RESP")
  Rel(support, redis, "Задачі support", "Celery / RESP")
  Rel(trust, db, "Рейтинги, черга модерації", "SQL / TCP 5432")
  Rel(vision, db, "Підказки за фото", "SQL / TCP 5432")
  Rel(support, db, "Отримувачі, очищення", "SQL / TCP 5432")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Частина 3. Worker-процеси, файлові сховища та Telegram

```mermaid
C4Container
  title Рівень 2 (частина 3): worker-процеси, файлові сховища та Telegram

  System_Ext(telegram, "Telegram Bot API", "Месенджер")

  System_Boundary(susid, "Сусід") {
    Container(web, "Web Application", "Flask", "Завантаження фото")
    Container(trust, "Trust Engine", "Celery worker", "Рейтинг, антинакрутка")
    Container(vision, "Vision Worker", "Celery worker, CLIP", "Аналіз фото")
    Container(support, "Support Worker", "Celery worker", "Сповіщення, очищення")
    ContainerDb(media, "Media Storage", "Docker volume", "Фото без EXIF")
    ContainerDb(models, "Model Store", "Docker volume", "Моделі")
  }

  Rel(web, media, "Пише фото без EXIF", "File I/O")
  Rel(vision, media, "Читає фото", "File I/O")
  Rel(support, media, "Видаляє фото", "File I/O")
  Rel(trust, models, "Класифікатор", "File I/O")
  Rel(vision, models, "Ваги CLIP", "File I/O")
  Rel(support, telegram, "Сповіщення", "Bot API / HTTPS")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Частина 4. Резервне копіювання та моніторинг

```mermaid
C4Container
  title Рівень 2 (частина 4): резервне копіювання та моніторинг

  System_Boundary(susid, "Сусід") {
    ContainerDb(db, "PostgreSQL", "PostgreSQL 16", "Дані")
    Container(backup, "Backup Agent", "pg_basebackup, WAL, age", "Зашифровані копії")
    ContainerDb(backupstore, "Backup Storage", "Docker volume", "Копії та WAL")
    Container(web, "Web Application", "Flask", "Метрики")
    Container(trust, "Trust Engine", "Celery worker", "Метрики")
    Container(prom, "Prometheus", "Prometheus", "Збір метрик")
    Container(graf, "Grafana", "Grafana", "Панелі")
    Container(proxy, "Reverse Proxy", "Nginx", "Доступ адміністратора")
  }

  Rel(backup, db, "Базова копія, WAL", "Replication / TCP 5432")
  Rel(backup, backupstore, "Запис копій", "File I/O")
  Rel(prom, web, "Метрики", "HTTP /metrics")
  Rel(prom, trust, "Метрики", "HTTP /metrics")
  Rel(graf, prom, "Запити", "HTTP / PromQL")
  Rel(proxy, graf, "Проксує", "HTTP/1.1")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Опис контейнерів рівня 2

| Контейнер | Технологія | Відповідальність | Вимоги |
|---|---|---|---|
| Reverse Proxy | Nginx | TLS-термінація, rate limiting, статичні файли | [SRS-NFR-SEC-04](./srs.md#srs-nfr-sec-04), [SRS-NFR-SEC-05](./srs.md#srs-nfr-sec-05) |
| Web Application | Flask, Gunicorn, Jinja2, HTMX | Автентифікація, RBAC, профілі, каталог, автомат замовлень, відгуки, паспорт рейтингу, модерація, запис outbox, видалення EXIF | [SRS-FUN-01…04](./srs.md#srs-fun-01), [SRS-FUN-06…20](./srs.md#srs-fun-06), [SRS-FUN-25](./srs.md#srs-fun-25), [SRS-FUN-32](./srs.md#srs-fun-32), [SRS-FUN-33](./srs.md#srs-fun-33), [SRS-FUN-37](./srs.md#srs-fun-37), [SRS-FUN-40](./srs.md#srs-fun-40), [SRS-FUN-41](./srs.md#srs-fun-41), [SRS-NFR-SEC-01…03](./srs.md#srs-nfr-sec-01) |
| Outbox Relay | Python | Публікація подій, повторна публікація необроблених | [SRS-FUN-34](./srs.md#srs-fun-34), [SRS-NFR-ASYNC-01](./srs.md#srs-nfr-async-01), [SRS-NFR-ASYNC-05](./srs.md#srs-nfr-async-05), [ADR-001](./adr/0001-choice-of-technology.md) |
| Trust Engine | Celery worker, networkx, scikit-learn | Рейтинг довіри та виявлення накруток (деталізовано на рівні 3) | [SRS-FUN-21…24](./srs.md#srs-fun-21), [SRS-FUN-26…31](./srs.md#srs-fun-26), [SRS-NFR-ASYNC-02](./srs.md#srs-nfr-async-02), [SRS-NFR-ALG-01](./srs.md#srs-nfr-alg-01) |
| Vision Worker | Celery worker, CLIP | Діагностика за фото | [SRS-FUN-38](./srs.md#srs-fun-38), [SRS-FUN-39](./srs.md#srs-fun-39), [SRS-NFR-ASYNC-03](./srs.md#srs-nfr-async-03), [SRS-NFR-ALG-02](./srs.md#srs-nfr-alg-02) |
| Support Worker | Celery worker | Сповіщення в Telegram, очищення за строками зберігання | [SRS-FUN-35](./srs.md#srs-fun-35), [SRS-FUN-36](./srs.md#srs-fun-36), [SRS-NFR-COMP-01](./srs.md#srs-nfr-comp-01), [SRS-NFR-COMP-02](./srs.md#srs-nfr-comp-02) |
| Telegram Bot | aiogram | Верифікація телефону за контактом, прив'язка акаунта | [SRS-FUN-05](./srs.md#srs-fun-05) |
| PostgreSQL | PostgreSQL 16, pg_trgm | Дані, обмеження цілісності, outbox, пошук | [SRS-FUN-09](./srs.md#srs-fun-09), [SRS-FUN-12](./srs.md#srs-fun-12), [SRS-FUN-17](./srs.md#srs-fun-17), [SRS-FUN-18](./srs.md#srs-fun-18), [SRS-FUN-33](./srs.md#srs-fun-33) |
| Redis | Redis 7 | Брокер Celery, cache, rate limiting | [SRS-NFR-PERF-01](./srs.md#srs-nfr-perf-01), [SRS-NFR-SEC-05](./srs.md#srs-nfr-sec-05), [ADR-001](./adr/0001-choice-of-technology.md) |
| Media Storage | Docker volume | Фотографії без EXIF | [SRS-FUN-07](./srs.md#srs-fun-07), [SRS-FUN-11](./srs.md#srs-fun-11) |
| Model Store | Docker volume | Ваги моделей та класифікатор | [SRS-FUN-29](./srs.md#srs-fun-29), [SRS-FUN-38](./srs.md#srs-fun-38) |
| Backup Agent, Backup Storage | pg_basebackup, WAL, age | Резервне копіювання та відновлення | [SRS-NFR-REL-01](./srs.md#srs-nfr-rel-01) |
| Prometheus, Grafana | Prometheus, Grafana | Метрики та сповіщення | [SRS-NFR-OBS-01](./srs.md#srs-nfr-obs-01) |

Контейнери є окремо розгортуваними процесами або сховищами Docker Compose. Внутрішні модулі Web Application (auth, catalog, orders, reviews, moderation) є компонентами модульного моноліту й на рівні 2 не виділяються.

Рішення, пов'язані з відмовостійкістю: окремі черги й worker-процеси для Trust Engine, Vision Worker і Support Worker обмежують вплив збою одного типу задач на інші; бот і Web Application взаємодіють лише через REST API; доставка подій забезпечується таблицею outbox, а не Redis ([ADR-001](./adr/0001-choice-of-technology.md)).

## 2.2. Компонентне моделювання критичного сервісу системи

## C4 Level 3: Component (Trust Engine)

Обрано контейнер **Trust Engine**, оскільки він містить основне обчислювальне й алгоритмічне навантаження: рейтинг довіри, ознаки графа, векторні подання текстів і класифікатор накруток.

Діаграму компонентів розділено на п'ять виглядів за відповідальністю, щоб підписи зв'язків залишалися читабельними. Усі вигляди описують один і той самий контейнер Trust Engine; компоненти з'являються в кількох виглядах із тими самими назвами.

### Частина 1. Вхід і захисні компоненти

```mermaid
C4Component
  title Trust Engine (частина 1): вхід і захисні компоненти

  ContainerQueue(redis, "Redis", "Redis 7", "Брокер Celery")

  Container_Boundary(trust, "Trust Engine (Celery worker)") {
    Component(integrity, "Message Integrity Guard", "HMAC-SHA256", "Перевірка підпису")
    Component(consumer, "Domain Event Consumer", "Celery task", "Точка входу")
    Component(validator, "Payload Validator", "Pydantic", "Схема і версія події")
    Component(idem, "Idempotency Guard", "SQL, UNIQUE event_id", "Відкидає дублі")
    Component(errh, "Error Handler and Retry Policy", "Celery autoretry", "Повтори, dead_letter")
    Component(telemetry, "Telemetry", "prometheus_client", "Метрики, журнал")
  }

  Rel(consumer, redis, "Споживає задачі", "Celery / RESP, TCP 6379")
  Rel(consumer, integrity, "Перевіряє підпис", "Виклик, middleware")
  Rel(consumer, validator, "Валідує payload", "Виклик, middleware")
  Rel(consumer, idem, "Перевіряє event_id", "Виклик, middleware")
  Rel(consumer, errh, "Передає виняток", "Celery on_failure")
  Rel(consumer, telemetry, "Метрики, журнал", "Виклик функції")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Частина 2. Сценарій перерахунку рейтингу

```mermaid
C4Component
  title Trust Engine (частина 2): сценарій перерахунку рейтингу

  Container_Boundary(trust, "Trust Engine (Celery worker)") {
    Component(calc, "Rating Calculator", "Чиста функція", "Формула R")
    Component(ratingUC, "RecalculateRating UseCase", "Python service", "Оркестрація")
    Component(penalty, "Penalty Policy", "Чиста функція", "Штраф P")
    Component(consumer, "Domain Event Consumer", "Celery task", "Точка входу")
    Component(pReview, "ReviewPort", "Python Protocol", "Читання відгуків")
    Component(pSnap, "RatingSnapshotPort", "Python Protocol", "Запис знімка")
  }

  Rel(consumer, ratingUC, "Запускає сценарій", "Виклик UseCase, DI")
  Rel(ratingUC, calc, "Обчислює R", "Чиста функція")
  Rel(ratingUC, penalty, "Визначає P", "Чиста функція")
  Rel(ratingUC, pReview, "Читає відгуки", "DI, Protocol")
  Rel(ratingUC, pSnap, "Зберігає знімок", "DI, Protocol")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Частина 3. Сценарій перевірки відгуку на накрутку

```mermaid
C4Component
  title Trust Engine (частина 3): сценарій перевірки відгуку на накрутку

  Container_Boundary(trust, "Trust Engine (Celery worker)") {
    Component(featx, "Graph Feature Extractor", "networkx", "Ознаки графа")
    Component(textsim, "Text Similarity Scorer", "numpy", "Схожість текстів")
    Component(clf, "Fraud Classifier", "scikit-learn", "Оцінка від 0 до 1")
    Component(consumer, "Domain Event Consumer", "Celery task", "Точка входу")
    Component(fraudUC, "ScanReview UseCase", "Python service", "Оркестрація")
    Component(pQueue, "ModerationQueuePort", "Python Protocol", "Черга модератора")
    Component(pReview, "ReviewPort", "Python Protocol", "Читання, запис оцінки")
  }

  Rel(consumer, fraudUC, "Запускає сценарій", "Виклик UseCase, DI")
  Rel(fraudUC, featx, "Ознаки графа", "Виклик компонента")
  Rel(fraudUC, textsim, "Схожість текстів", "Виклик компонента")
  Rel(fraudUC, clf, "Оцінка підозрілості", "Виклик компонента")
  Rel(fraudUC, pQueue, "Елемент у чергу", "DI, Protocol")
  Rel(fraudUC, pReview, "Читає, пише оцінку", "DI, Protocol")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Частина 4. Порти та адаптери доступу до PostgreSQL

```mermaid
C4Component
  title Trust Engine (частина 4): порти та адаптери доступу до PostgreSQL

  ContainerDb(db, "PostgreSQL", "PostgreSQL 16", "Дані системи")

  Container_Boundary(trust, "Trust Engine (Celery worker)") {
    Component(aReview, "SQL Review Repository", "SQLAlchemy", "Відгуки, замовлення")
    Component(aSnap, "SQL Rating Snapshot Repository", "SQLAlchemy", "Знімки рейтингів")
    Component(aQueue, "SQL Moderation Queue Repository", "SQLAlchemy", "Черга модерації")
    Component(pReview, "ReviewPort", "Python Protocol", "Інтерфейс")
    Component(pSnap, "RatingSnapshotPort", "Python Protocol", "Інтерфейс")
    Component(pQueue, "ModerationQueuePort", "Python Protocol", "Інтерфейс")
  }

  Rel(aReview, db, "Запити", "SQL / TCP 5432")
  Rel(aSnap, db, "Запис знімків", "SQL / TCP 5432")
  Rel(aQueue, db, "Запис у чергу", "SQL / TCP 5432")
  Rel(aReview, pReview, "Реалізує", "Protocol, DIP")
  Rel(aSnap, pSnap, "Реалізує", "Protocol, DIP")
  Rel(aQueue, pQueue, "Реалізує", "Protocol, DIP")

  UpdateLayoutConfig($c4ShapeInRow="3", $c4BoundaryInRow="1")
```

### Частина 5. Порти та адаптери моделей

```mermaid
C4Component
  title Trust Engine (частина 5): порти та адаптери моделей

  ContainerDb(models, "Model Store", "Docker volume", "Моделі")

  Container_Boundary(trust, "Trust Engine (Celery worker)") {
    Component(aEmb, "Local Embedding Adapter", "sentence-transformers", "Вектори тексту")
    Component(aModel, "File Model Store", "joblib", "Класифікатор")
    Component(pEmb, "EmbeddingPort", "Python Protocol", "Інтерфейс")
    Component(pModel, "ModelStorePort", "Python Protocol", "Інтерфейс")
    Component(textsim, "Text Similarity Scorer", "numpy", "Схожість текстів")
    Component(clf, "Fraud Classifier", "scikit-learn", "Оцінка від 0 до 1")
  }

  Rel(aEmb, models, "Модель векторів", "File I/O")
  Rel(aModel, models, "Класифікатор", "File I/O")
  Rel(aEmb, pEmb, "Реалізує", "Protocol, DIP")
  Rel(aModel, pModel, "Реалізує", "Protocol, DIP")
  Rel(textsim, pEmb, "Отримує вектори", "DI, Protocol")
  Rel(clf, pModel, "Завантажує модель", "DI, Protocol")

  UpdateLayoutConfig($c4ShapeInRow="2", $c4BoundaryInRow="1")
```

### Опис компонентів рівня 3

| Шар | Компонент | Роль | Вимоги |
|---|---|---|---|
| Inbound | Domain Event Consumer | Точка входу: приймає задачу з черги, викликає захисні компоненти й сценарій | [SRS-FUN-26](./srs.md#srs-fun-26), [SRS-NFR-ASYNC-02](./srs.md#srs-nfr-async-02) |
| Захист | Message Integrity Guard | Перевіряє HMAC-SHA256 підпис повідомлення; відхиляє підроблені задачі за компрометації Redis | [SRS-NFR-SEC-08](./srs.md#srs-nfr-sec-08) |
| Захист | Payload Validator | Перевіряє схему та версію події до виконання логіки | [SRS-NFR-SEC-07](./srs.md#srs-nfr-sec-07) |
| Надійність | Idempotency Guard | Відкидає повторно доставлену подію за унікальним `event_id` | [SRS-FUN-35](./srs.md#srs-fun-35), [SRS-NFR-ASYNC-05](./srs.md#srs-nfr-async-05) |
| Надійність | Error Handler and Retry Policy | Повтор із експоненційною затримкою, після N невдач запис у `dead_letter` | [SRS-NFR-ASYNC-05](./srs.md#srs-nfr-async-05), [SRS-NFR-REL-04](./srs.md#srs-nfr-rel-04) |
| Спостережуваність | Telemetry | Метрики Prometheus і структуровані журнали з `request_id` | [SRS-NFR-OBS-01](./srs.md#srs-nfr-obs-01), [SRS-NFR-OBS-02](./srs.md#srs-nfr-obs-02) |
| Application | RecalculateRating UseCase | Сценарій перерахунку рейтингу майстра; залежить лише від портів і чистих функцій | [SRS-FUN-21](./srs.md#srs-fun-21), [SRS-FUN-25](./srs.md#srs-fun-25) |
| Application | ScanReview UseCase | Сценарій перевірки відгуку на накрутку | [SRS-FUN-27](./srs.md#srs-fun-27), [SRS-FUN-31](./srs.md#srs-fun-31) |
| Domain | Rating Calculator | Формула R без доступу до СУБД та мережі | [SRS-FUN-21…24](./srs.md#srs-fun-21) |
| Domain | Penalty Policy | Правило штрафу P за порогом θ | [SRS-FUN-30](./srs.md#srs-fun-30) |
| Domain | Graph Feature Extractor | Ознаки графа взаємодій | [SRS-FUN-27](./srs.md#srs-fun-27), [SRS-FUN-28](./srs.md#srs-fun-28) |
| Domain | Text Similarity Scorer | Схожість текстів за векторами | [SRS-FUN-28](./srs.md#srs-fun-28), [SRS-NFR-ASYNC-04](./srs.md#srs-nfr-async-04) |
| Domain | Fraud Classifier | Оцінка підозрілості | [SRS-FUN-29](./srs.md#srs-fun-29), [SRS-NFR-ALG-01](./srs.md#srs-nfr-alg-01) |
| Ports | ReviewPort, RatingSnapshotPort, ModerationQueuePort, EmbeddingPort, ModelStorePort | Інтерфейси (Python Protocol) між ядром і інфраструктурою | Принцип інверсії залежностей |
| Outbound | SQL Review / Rating Snapshot / Moderation Queue Repository | Реалізації портів через SQLAlchemy | [SRS-FUN-17](./srs.md#srs-fun-17), [SRS-FUN-31](./srs.md#srs-fun-31) |
| Outbound | Local Embedding Adapter, File Model Store | Локальні відкриті моделі, без зовнішніх API | [SRS-NFR-SEC-06](./srs.md#srs-nfr-sec-06) |

**Правила залежностей.** Domain не імпортує інфраструктурні пакети (SQLAlchemy, Celery). Application залежить від Domain і портів. Outbound-адаптери залежать від портів і реалізують їх. Inbound-компонент залежить від Application. Пряме звернення компонента Inbound або Domain до PostgreSQL заборонене; доступ до даних виконується лише через порти.

**Межа безпеки.** Автентифікація користувачів (JWT) і перевірка ролей (RBAC) виконуються в Web Application ([SRS-FUN-03](./srs.md#srs-fun-03), [SRS-FUN-04](./srs.md#srs-fun-04)). Trust Engine приймає лише задачі з валідним HMAC-підписом, що зменшує наслідки несанкціонованого запису в Redis. Знімок рейтингу читає Web Application із PostgreSQL, тому зворотного виклику Trust Engine не потрібно.

## 2.3. Архітектурні рішення (ADR)

| Номер | Назва | Статус |
|---|---|---|
| [ADR-001](./adr/0001-choice-of-technology.md) | Transactional Outbox у PostgreSQL + Celery + Redis замість RabbitMQ та Kafka | Approved |

## Матриця трасування вимог на контейнери

| Група вимог | Контейнери |
|---|---|
| [SRS-FUN-01…06](./srs.md#srs-fun-01) | Web Application, Telegram Bot, PostgreSQL |
| [SRS-FUN-07…16](./srs.md#srs-fun-07) | Web Application, PostgreSQL, Media Storage, Redis |
| [SRS-FUN-17…20](./srs.md#srs-fun-17) | Web Application, PostgreSQL |
| [SRS-FUN-21…31](./srs.md#srs-fun-21) | Trust Engine, PostgreSQL, Model Store |
| [SRS-FUN-33…36](./srs.md#srs-fun-33) | Web Application, Outbox Relay, Redis, Support Worker, Telegram Bot API |
| [SRS-FUN-37…40](./srs.md#srs-fun-37) | Web Application, Vision Worker, Media Storage, Model Store |
| [SRS-NFR-PERF-01…05](./srs.md#srs-nfr-perf-01) | Reverse Proxy, Web Application, Redis, PostgreSQL |
| [SRS-NFR-SEC-01…10](./srs.md#srs-nfr-sec-01) | Reverse Proxy, Web Application, Trust Engine |
| [SRS-NFR-REL-01…04](./srs.md#srs-nfr-rel-01) | Backup Agent, Backup Storage, Redis, Outbox Relay |
| [SRS-NFR-OBS-01…02](./srs.md#srs-nfr-obs-01) | Prometheus, Grafana, усі контейнери застосунку |

## 2.4. Проєктування та документування моделей даних

Підрозділ деталізує шар збереження даних контейнера **PostgreSQL** (рівень C4 Level 2, [2.1](#21-контекстне-та-контейнерне-моделювання-системи-c4-model)) відповідно до функціональних вимог [SRS-FUN-01…41](./srs.md#2-functional-requirements-функціональні-вимоги) та рішення [ADR-001](./adr/0001-choice-of-technology.md). Модель реляційна, оскільки вимоги цілісності відгуків ([SRS-FUN-17](./srs.md#srs-fun-17), [SRS-FUN-18](./srs.md#srs-fun-18)) виражаються через CHECK, UNIQUE та складений зовнішній ключ.

| Параметр | Значення |
|---|---|
| СУБД | PostgreSQL 16 |
| Розширення | `pg_trgm` (неточний пошук), `citext` (електронна пошта без урахування регістру) |
| Ідентифікатори сутностей | `UUID` (`gen_random_uuid()`); довідники та службові журнали: `SMALLINT` / `BIGINT` `GENERATED ALWAYS AS IDENTITY` |
| Час | `TIMESTAMPTZ` (UTC) |
| Кількість таблиць | 25 |
| Типи ENUM | 9 (перелік у [2.4.5](#245-типи-enum)) |
| Обсяги ([SRS-NFR-SCAL-01](./srs.md#srs-nfr-scal-01)) | 10 000 користувачів, 2 000 майстрів, 100 000 відгуків |

### 2.4.1. Оглядова ERD

Оглядова діаграма містить лише сутності та зв'язки. Атрибути наведено на чотирьох детальних діаграмах за відповідальністю (2.4.2). Нотація Crow's Foot: `||--o{` — один до багатьох, `||--o|` — один до нуля або одного, `||--||` — один до одного.

```mermaid
erDiagram
  districts ||--o{ users : "район проживання"
  users ||--o| master_profiles : "профіль майстра"
  users ||--o{ refresh_tokens : "сесії"
  master_profiles ||--o{ master_services : "послуги"
  categories ||--o{ master_services : "категорія"
  master_profiles ||--o{ master_districts : "обслуговує"
  districts ||--o{ master_districts : "район"
  master_profiles ||--o{ portfolio_items : "портфоліо"
  master_profiles ||--o{ verification_documents : "документи"
  users ||--o{ orders : "замовник"
  master_profiles ||--o{ orders : "виконавець"
  orders ||--o{ order_status_history : "історія"
  order_transitions ||--o{ order_status_history : "допустимий перехід"
  orders ||--o{ order_attachments : "фото"
  order_attachments ||--o| photo_diagnostics : "діагностика"
  photo_diagnostics ||--o{ diagnostic_corrections : "правки"
  orders ||--o| reviews : "один відгук"
  reviews ||--o| review_analysis : "ознаки"
  reviews ||--o| review_embeddings : "вектор"
  reviews ||--o{ review_complaints : "скарги"
  reviews ||--o{ moderation_queue : "підозра"
  review_complaints ||--o| moderation_queue : "скарга"
  master_profiles ||--|| rating_snapshots : "рейтинг"
  users ||--o{ moderator_audit_log : "дії"
  outbox ||--o{ dead_letter : "event_id"
```

### 2.4.2. Детальні ERD

Діаграму розділено на чотири вигляди, щоб підписи атрибутів залишалися читабельними. Позначення: `PK` — первинний ключ, `FK` — зовнішній ключ, `UK` — унікальний ключ. Точність параметризованих типів (`NUMERIC(4,3)`, `NUMERIC(10,2)`) наведено в специфікації (2.4.4), оскільки синтаксис `erDiagram` не допускає коми у типі.

#### Вигляд 1. Ідентифікація, довідники, профілі майстрів і каталог

```mermaid
erDiagram
  districts ||--o{ users : "район проживання"
  users ||--o| master_profiles : "профіль майстра"
  users ||--o{ refresh_tokens : "сесії"
  master_profiles ||--o{ master_services : "послуги"
  categories ||--o{ master_services : "категорія"
  master_profiles ||--o{ master_districts : "обслуговує"
  districts ||--o{ master_districts : "район"
  master_profiles ||--o{ portfolio_items : "портфоліо"
  master_profiles ||--o{ verification_documents : "документи"

  districts {
    SMALLINT id PK
    VARCHAR(100) name UK
    VARCHAR(100) city
  }
  categories {
    SMALLINT id PK
    VARCHAR(64) slug UK
    VARCHAR(100) name
  }
  users {
    UUID id PK
    CITEXT email UK "NULL для входу через Telegram"
    TEXT password_hash "Argon2id, NULL для Telegram"
    BIGINT telegram_id UK "NULL"
    VARCHAR(16) phone_e164 "NULL"
    TIMESTAMPTZ phone_verified_at "NULL"
    user_role role "customer, master, moderator"
    VARCHAR(100) display_name
    SMALLINT district_id FK
    BOOLEAN is_blocked
    TIMESTAMPTZ created_at
    TIMESTAMPTZ updated_at
    TIMESTAMPTZ deleted_at "soft delete"
    INTEGER version "оптимістичне блокування"
  }
  refresh_tokens {
    UUID jti PK
    UUID user_id FK
    UUID session_id
    TIMESTAMPTZ issued_at
    TIMESTAMPTZ expires_at
    TIMESTAMPTZ used_at "NULL"
    TIMESTAMPTZ revoked_at "NULL"
  }
  master_profiles {
    UUID user_id PK, FK
    VARCHAR(2000) bio "NULL"
    verification_status verification_status
    TIMESTAMPTZ created_at
    TIMESTAMPTZ updated_at
    INTEGER version
  }
  master_services {
    UUID id PK
    UUID master_id FK
    SMALLINT category_id FK
    VARCHAR(120) title
    VARCHAR(2000) description "NULL"
    NUMERIC price_from "UAH, NULL"
    TIMESTAMPTZ created_at
    TIMESTAMPTZ updated_at
    TIMESTAMPTZ deleted_at "soft delete"
  }
  master_districts {
    UUID master_id PK, FK
    SMALLINT district_id PK, FK
  }
  portfolio_items {
    UUID id PK
    UUID master_id FK
    VARCHAR(255) storage_key
    TIMESTAMPTZ created_at
    TIMESTAMPTZ deleted_at "soft delete"
  }
  verification_documents {
    UUID id PK
    UUID master_id FK
    VARCHAR(255) storage_key
    document_status status "pending, approved, rejected"
    UUID reviewed_by FK "NULL, users.id"
    TIMESTAMPTZ reviewed_at "NULL"
    TIMESTAMPTZ created_at
  }
```

#### Вигляд 2. Замовлення, історія статусів і діагностика фотографій

Таблиця `order_transitions` містить 9 допустимих переходів [Додатку A SRS](./srs.md#додаток-a-автомат-станів-замовлення). Складений зовнішній ключ `order_status_history (from_status, to_status, actor_role) → order_transitions` перешкоджає запису недопустимого переходу або переходу від недозволеної ролі на рівні СУБД ([SRS-FUN-12](./srs.md#srs-fun-12), [SRS-FUN-14](./srs.md#srs-fun-14)). Для запису створення замовлення `from_status = NULL`; такий рядок не перевіряється зовнішнім ключем (`MATCH SIMPLE`).

```mermaid
erDiagram
  users ||--o{ orders : "замовник"
  master_profiles ||--o{ orders : "виконавець"
  categories ||--o{ orders : "категорія"
  districts ||--o{ orders : "район"
  orders ||--o{ order_status_history : "історія"
  order_transitions ||--o{ order_status_history : "допустимий перехід"
  orders ||--o{ order_attachments : "фото"
  order_attachments ||--o| photo_diagnostics : "діагностика"
  photo_diagnostics ||--o{ diagnostic_corrections : "правки"
  users ||--o{ order_status_history : "ініціатор"
  master_profiles ||--o{ diagnostic_corrections : "автор правки"

  users {
    UUID id PK
  }
  master_profiles {
    UUID user_id PK
  }
  categories {
    SMALLINT id PK
  }
  districts {
    SMALLINT id PK
  }
  orders {
    UUID id PK
    UUID customer_id FK
    UUID master_id FK
    SMALLINT category_id FK
    SMALLINT district_id FK
    VARCHAR(2000) description
    order_status status "created ... disputed"
    TIMESTAMPTZ created_at
    TIMESTAMPTZ updated_at
    TIMESTAMPTZ completed_at "NULL"
    INTEGER version "оптимістичне блокування"
  }
  order_transitions {
    order_status from_status PK
    order_status to_status PK
    user_role actor_role PK
  }
  order_status_history {
    BIGINT id PK
    UUID order_id FK
    order_status from_status "NULL для першого запису"
    order_status to_status
    UUID actor_id FK
    user_role actor_role
    VARCHAR(500) comment "NULL"
    TIMESTAMPTZ created_at
  }
  order_attachments {
    UUID id PK
    UUID order_id FK
    VARCHAR(255) storage_key
    VARCHAR(32) mime_type
    INTEGER size_bytes "не більше 10485760"
    BOOLEAN exif_stripped
    TIMESTAMPTZ created_at
    TIMESTAMPTZ expires_at "завершення + 180 діб"
    TIMESTAMPTZ deleted_at "NULL"
  }
  photo_diagnostics {
    UUID id PK
    UUID attachment_id FK, UK
    VARCHAR(64) predicted_class
    REAL confidence "0..1"
    JSONB materials "перелік матеріалів"
    VARCHAR(64) model_version
    TIMESTAMPTZ created_at
  }
  diagnostic_corrections {
    UUID id PK
    UUID diagnostic_id FK
    UUID master_id FK
    VARCHAR(64) corrected_class
    JSONB corrected_materials "NULL"
    TIMESTAMPTZ created_at
  }
```

#### Вигляд 3. Відгуки, рейтинг і модерація

Сутності `orders`, `master_profiles`, `users` повторено лише з атрибутами, що беруть участь у зв'язках.

```mermaid
erDiagram
  orders ||--o| reviews : "один відгук"
  reviews ||--o| review_analysis : "ознаки"
  reviews ||--o| review_embeddings : "вектор"
  reviews ||--o{ review_complaints : "скарги"
  reviews ||--o{ moderation_queue : "підозра"
  review_complaints ||--o| moderation_queue : "скарга"
  master_profiles ||--|| rating_snapshots : "рейтинг"
  users ||--o{ review_complaints : "скаржник"
  users ||--o{ moderator_audit_log : "дії"

  orders {
    UUID id PK
    order_status status
    UUID customer_id
    UUID master_id
  }
  master_profiles {
    UUID user_id PK
  }
  users {
    UUID id PK
  }
  reviews {
    UUID id PK
    UUID order_id FK, UK
    order_status order_status "CHECK = confirmed"
    UUID author_id FK
    UUID master_id FK
    SMALLINT score "CHECK 1..5"
    VARCHAR(2000) body "NULL"
    review_status status "published, hidden"
    TIMESTAMPTZ created_at
    TIMESTAMPTZ updated_at
    INTEGER version
  }
  review_analysis {
    UUID review_id PK, FK
    SMALLINT burst_24h_count
    BOOLEAN is_mutual
    REAL cluster_coeff "0..1"
    REAL max_cosine "0..1"
    REAL suspicion_score "CHECK 0..1"
    VARCHAR(64) model_version
    TIMESTAMPTZ analyzed_at
  }
  review_embeddings {
    UUID review_id PK, FK
    REAL[] vector "384 елементи"
    VARCHAR(64) model_version
    TIMESTAMPTZ created_at
  }
  review_complaints {
    BIGINT id PK
    UUID review_id FK
    UUID complainant_id FK
    complaint_reason reason
    VARCHAR(500) comment "NULL"
    TIMESTAMPTZ created_at
  }
  moderation_queue {
    BIGINT id PK
    queue_kind kind "suspicious_review, complaint"
    UUID review_id FK "NULL"
    BIGINT complaint_id FK "NULL"
    queue_status status "open, resolved"
    moderation_action resolution "NULL"
    UUID resolved_by FK "NULL, users.id"
    TIMESTAMPTZ created_at
    TIMESTAMPTZ resolved_at "NULL"
  }
  rating_snapshots {
    UUID master_id PK, FK
    NUMERIC rating "0..5"
    NUMERIC mean_score
    NUMERIC smoothed_rating
    NUMERIC district_weight_share
    NUMERIC decay_factor_mean
    NUMERIC verification_bonus
    NUMERIC penalty
    INTEGER review_count
    UUID source_event_id "останній оброблений event_id"
    TIMESTAMPTZ computed_at
  }
  moderator_audit_log {
    BIGINT id PK
    UUID moderator_id FK
    VARCHAR(64) action
    VARCHAR(32) object_type
    VARCHAR(64) object_id
    JSONB details "NULL"
    TIMESTAMPTZ created_at
  }
```

#### Вигляд 4. Інтеграція подій (Transactional Outbox)

Таблиця `processed_events` не має зовнішнього ключа на `outbox`, оскільки опубліковані рядки `outbox` підлягають архівуванню, а запис про обробку повинен зберігатися довше. Зв'язок `outbox → dead_letter` обмежений унікальним `outbox.event_id`.

```mermaid
erDiagram
  outbox ||--o{ dead_letter : "event_id"
  outbox ||..o{ processed_events : "event_id, логічний зв'язок"

  outbox {
    BIGINT id PK
    UUID event_id UK
    VARCHAR(32) aggregate_type
    UUID aggregate_id
    VARCHAR(64) event_type
    JSONB payload
    CHAR(64) hmac_sha256
    SMALLINT attempts
    TIMESTAMPTZ created_at
    TIMESTAMPTZ published_at "NULL"
    TIMESTAMPTZ processed_at "NULL"
  }
  processed_events {
    UUID event_id PK
    VARCHAR(64) consumer PK
    TIMESTAMPTZ processed_at
  }
  dead_letter {
    BIGINT id PK
    UUID event_id FK
    VARCHAR(64) consumer
    JSONB payload
    TEXT error_text
    SMALLINT attempts
    TIMESTAMPTZ created_at
    TIMESTAMPTZ resolved_at "NULL"
  }
```

### 2.4.3. Інваріанти цілісності на рівні СУБД

Гарантія допуску відгуку лише до підтвердженого замовлення реалізується складеним зовнішнім ключем:

```sql
ALTER TABLE orders
  ADD CONSTRAINT uq_orders_review_anchor UNIQUE (id, status, customer_id, master_id);

CREATE TABLE reviews (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id     UUID NOT NULL,
  order_status order_status NOT NULL DEFAULT 'confirmed' CHECK (order_status = 'confirmed'),
  author_id    UUID NOT NULL,
  master_id    UUID NOT NULL,
  score        SMALLINT NOT NULL CHECK (score BETWEEN 1 AND 5),
  body         VARCHAR(2000),
  status       review_status NOT NULL DEFAULT 'published',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  version      INTEGER NOT NULL DEFAULT 1,
  CONSTRAINT uq_reviews_order UNIQUE (order_id),
  CONSTRAINT fk_reviews_confirmed_order
    FOREIGN KEY (order_id, order_status, author_id, master_id)
    REFERENCES orders (id, status, customer_id, master_id)
    ON UPDATE RESTRICT ON DELETE RESTRICT
);
```

Ключ відхиляє відгук, якщо замовлення має статус, відмінний від `confirmed`, або автор не є замовником, або `master_id` не збігається з майстром замовлення. Обмеження `UNIQUE (order_id)` забороняє другий відгук до того самого замовлення. `ON UPDATE RESTRICT` забороняє зміну статусу замовлення, до якого вже створено відгук; статус `confirmed` є кінцевим.

Елемент черги модерації має рівно одне посилання на джерело:

```sql
ALTER TABLE moderation_queue ADD CONSTRAINT ck_queue_source CHECK (
  (kind = 'suspicious_review' AND review_id IS NOT NULL AND complaint_id IS NULL) OR
  (kind = 'complaint'         AND complaint_id IS NOT NULL AND review_id IS NULL)
);
ALTER TABLE moderation_queue ADD CONSTRAINT ck_queue_resolution CHECK (
  (status = 'open'     AND resolution IS NULL AND resolved_at IS NULL) OR
  (status = 'resolved' AND resolution IS NOT NULL AND resolved_by IS NOT NULL AND resolved_at IS NOT NULL)
);
```


### 2.4.4. Специфікація таблиць

У специфікації наведено поля, типи, обмеження та призначення кожної таблиці. Повний DDL: [db/schema.sql](./db/schema.sql).

#### 2.4.4.1. Ідентифікація та довідники

**`districts`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `SMALLINT` | PK, GENERATED ALWAYS AS IDENTITY | Ідентифікатор району |
| `name` | `VARCHAR(100)` | UNIQUE, NOT NULL | Назва району |
| `city` | `VARCHAR(100)` | NOT NULL | Місто |

**`categories`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `SMALLINT` | PK, GENERATED ALWAYS AS IDENTITY | Ідентифікатор категорії послуг |
| `slug` | `VARCHAR(64)` | UNIQUE, NOT NULL, CHECK (slug ~ '^[a-z0-9_]+$') | Машинозчитуваний ключ категорії |
| `name` | `VARCHAR(100)` | NOT NULL | Назва категорії |

**`users`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор користувача; збігається з claim sub у JWT |
| `email` | `CITEXT` | UNIQUE (часткова: deleted_at IS NULL), NULL | Електронна пошта без урахування регістру |
| `password_hash` | `TEXT` | NULL | Хеш Argon2id ([SRS-NFR-SEC-01](./srs.md#srs-nfr-sec-01)) |
| `telegram_id` | `BIGINT` | UNIQUE, NULL | Ідентифікатор акаунта Telegram |
| `phone_e164` | `VARCHAR(16)` | NULL, CHECK (phone_e164 ~ '^\+[1-9][0-9]{7,14}$') | Номер телефону у форматі E.164 |
| `phone_verified_at` | `TIMESTAMPTZ` | NULL | Час підтвердження телефону ([SRS-FUN-05](./srs.md#srs-fun-05)) |
| `role` | `user_role` | NOT NULL | Роль RBAC |
| `display_name` | `VARCHAR(100)` | NOT NULL | Ім'я для відображення |
| `district_id` | `SMALLINT` | FK → districts.id, NOT NULL | Район проживання |
| `is_blocked` | `BOOLEAN` | NOT NULL, DEFAULT FALSE | Ознака блокування модератором |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час створення |
| `updated_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час останньої зміни |
| `deleted_at` | `TIMESTAMPTZ` | NULL | Soft delete; анонімізація ПД протягом 30 діб ([SRS-NFR-COMP-02](./srs.md#srs-nfr-comp-02)) |
| `version` | `INTEGER` | NOT NULL, DEFAULT 1 | Лічильник оптимістичного блокування |

**`refresh_tokens`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `jti` | `UUID` | PK | Ідентифікатор refresh-токена (claim jti) |
| `user_id` | `UUID` | FK → users.id, NOT NULL, ON DELETE CASCADE | Власник токена |
| `session_id` | `UUID` | NOT NULL | Ідентифікатор сесії (claim sid) |
| `issued_at` | `TIMESTAMPTZ` | NOT NULL | Час видачі |
| `expires_at` | `TIMESTAMPTZ` | NOT NULL, CHECK (expires_at > issued_at) | Кінець строку дії (issued_at + 7 діб) |
| `used_at` | `TIMESTAMPTZ` | NULL | Час використання; повторне використання скасовує сесію ([SRS-NFR-SEC-02](./srs.md#srs-nfr-sec-02)) |
| `revoked_at` | `TIMESTAMPTZ` | NULL | Час скасування |

#### 2.4.4.2. Профілі майстрів і каталог

**`master_profiles`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `user_id` | `UUID` | PK, FK → users.id | Збігається з ідентифікатором користувача (зв'язок 1:1) |
| `bio` | `VARCHAR(2000)` | NULL | Опис майстра |
| `verification_status` | `verification_status` | NOT NULL, DEFAULT 'unverified' | Статус верифікації; значення verified дає бонус B ([SRS-FUN-24](./srs.md#srs-fun-24)) |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час створення |
| `updated_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час останньої зміни |
| `version` | `INTEGER` | NOT NULL, DEFAULT 1 | Оптимістичне блокування |

**`master_services`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор послуги |
| `master_id` | `UUID` | FK → master_profiles.user_id, NOT NULL | Майстер |
| `category_id` | `SMALLINT` | FK → categories.id, NOT NULL | Категорія |
| `title` | `VARCHAR(120)` | NOT NULL | Назва послуги (пошук pg_trgm) |
| `description` | `VARCHAR(2000)` | NULL | Опис послуги (пошук pg_trgm) |
| `price_from` | `NUMERIC(10,2)` | NULL, CHECK (price_from >= 0) | Мінімальна ціна, грн; грошові значення не зберігаються в FLOAT |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час створення |
| `updated_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час останньої зміни |
| `deleted_at` | `TIMESTAMPTZ` | NULL | Soft delete |

**`master_districts`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `master_id` | `UUID` | PK (частина), FK → master_profiles.user_id, ON DELETE CASCADE | Майстер |
| `district_id` | `SMALLINT` | PK (частина), FK → districts.id | Район обслуговування; множина D_M в алгоритмі 2.6.1 |

**`portfolio_items`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор елемента портфоліо |
| `master_id` | `UUID` | FK → master_profiles.user_id, NOT NULL | Майстер |
| `storage_key` | `VARCHAR(255)` | NOT NULL | Ключ файлу в Media Storage |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час створення |
| `deleted_at` | `TIMESTAMPTZ` | NULL | Soft delete |

**`verification_documents`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор документа |
| `master_id` | `UUID` | FK → master_profiles.user_id, NOT NULL | Майстер |
| `storage_key` | `VARCHAR(255)` | NOT NULL | Ключ файлу в Media Storage |
| `status` | `document_status` | NOT NULL, DEFAULT 'pending' | Стан перевірки ([SRS-FUN-06](./srs.md#srs-fun-06)) |
| `reviewed_by` | `UUID` | FK → users.id, NULL | Модератор |
| `reviewed_at` | `TIMESTAMPTZ` | NULL, CHECK ((status = 'pending') = (reviewed_at IS NULL)) | Час рішення |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час завантаження |

#### 2.4.4.3. Замовлення та діагностика фотографій

**`order_transitions`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `from_status` | `order_status` | PK (частина) | Початковий статус |
| `to_status` | `order_status` | PK (частина) | Цільовий статус |
| `actor_role` | `user_role` | PK (частина) | Роль ініціатора; вміст таблиці відповідає Додатку A [SRS](./srs.md#додаток-a-автомат-станів-замовлення) (9 рядків) |

**`orders`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор замовлення |
| `customer_id` | `UUID` | FK → users.id, NOT NULL | Замовник |
| `master_id` | `UUID` | FK → master_profiles.user_id, NOT NULL, CHECK (master_id <> customer_id) | Майстер |
| `category_id` | `SMALLINT` | FK → categories.id, NOT NULL | Категорія |
| `district_id` | `SMALLINT` | FK → districts.id, NOT NULL | Район виконання |
| `description` | `VARCHAR(2000)` | NOT NULL, CHECK (char_length(description) >= 10) | Опис запиту |
| `status` | `order_status` | NOT NULL, DEFAULT 'created' | Поточний статус; UNIQUE (id, status, customer_id, master_id) слугує ціллю складеного FK відгуку |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час створення |
| `updated_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час останньої зміни |
| `completed_at` | `TIMESTAMPTZ` | NULL | Час переходу до completed; база відліку строку зберігання фото |
| `version` | `INTEGER` | NOT NULL, DEFAULT 1 | Оптимістичне блокування (expected_version в API) |

**`order_status_history`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `BIGINT` | PK, GENERATED ALWAYS AS IDENTITY | Послідовний ідентифікатор запису |
| `order_id` | `UUID` | FK → orders.id, NOT NULL | Замовлення |
| `from_status` | `order_status` | NULL | Попередній статус; NULL для запису створення ([SRS-FUN-15](./srs.md#srs-fun-15)) |
| `to_status` | `order_status` | NOT NULL | Новий статус |
| `actor_id` | `UUID` | FK → users.id, NOT NULL | Ініціатор |
| `actor_role` | `user_role` | NOT NULL | Роль ініціатора; (from_status, to_status, actor_role) → order_transitions |
| `comment` | `VARCHAR(500)` | NULL | Коментар до переходу |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час зміни |

**`order_attachments`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор файлу |
| `order_id` | `UUID` | FK → orders.id, NOT NULL | Замовлення; не більше 5 файлів на замовлення (перевірка в застосунку) |
| `storage_key` | `VARCHAR(255)` | NOT NULL | Ключ файлу в Media Storage |
| `mime_type` | `VARCHAR(32)` | NOT NULL, CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp')) | Тип вмісту |
| `size_bytes` | `INTEGER` | NOT NULL, CHECK (size_bytes BETWEEN 1 AND 10485760) | Розмір, байт ([SRS-FUN-11](./srs.md#srs-fun-11)) |
| `exif_stripped` | `BOOLEAN` | NOT NULL, DEFAULT FALSE, CHECK (exif_stripped) | Метадані EXIF видалено до збереження ([SRS-FUN-37](./srs.md#srs-fun-37)) |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час завантаження |
| `expires_at` | `TIMESTAMPTZ` | NULL | completed_at + 180 діб ([SRS-NFR-COMP-01](./srs.md#srs-nfr-comp-01)) |
| `deleted_at` | `TIMESTAMPTZ` | NULL | Час фізичного видалення файлу |

**`photo_diagnostics`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор діагностики |
| `attachment_id` | `UUID` | FK → order_attachments.id, UNIQUE, NOT NULL | Фотографія (зв'язок 1:1) |
| `predicted_class` | `VARCHAR(64)` | NOT NULL | Клас несправності з фіксованого переліку ([SRS-FUN-38](./srs.md#srs-fun-38)) |
| `confidence` | `REAL` | NOT NULL, CHECK (confidence BETWEEN 0 AND 1) | Імовірність класу |
| `materials` | `JSONB` | NOT NULL, DEFAULT '[]' | Перелік матеріалів та інструментів ([SRS-FUN-39](./srs.md#srs-fun-39)) |
| `model_version` | `VARCHAR(64)` | NOT NULL | Версія моделі |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час аналізу |

**`diagnostic_corrections`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор правки |
| `diagnostic_id` | `UUID` | FK → photo_diagnostics.id, NOT NULL | Діагностика |
| `master_id` | `UUID` | FK → master_profiles.user_id, NOT NULL | Автор правки ([SRS-FUN-40](./srs.md#srs-fun-40)) |
| `corrected_class` | `VARCHAR(64)` | NOT NULL | Виправлений клас |
| `corrected_materials` | `JSONB` | NULL | Виправлений перелік матеріалів |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час правки |

#### 2.4.4.4. Відгуки, рейтинг і модерація

**`reviews`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `UUID` | PK, DEFAULT gen_random_uuid() | Ідентифікатор відгуку |
| `order_id` | `UUID` | UNIQUE, NOT NULL | Замовлення; один відгук на замовлення ([SRS-FUN-18](./srs.md#srs-fun-18)) |
| `order_status` | `order_status` | NOT NULL, DEFAULT 'confirmed', CHECK (order_status = 'confirmed') | Службове поле для складеного FK ([SRS-FUN-17](./srs.md#srs-fun-17)) |
| `author_id` | `UUID` | NOT NULL | Автор; збігається з orders.customer_id через складений FK |
| `master_id` | `UUID` | NOT NULL | Майстер; збігається з orders.master_id через складений FK |
| `score` | `SMALLINT` | NOT NULL, CHECK (score BETWEEN 1 AND 5) | Оцінка ([SRS-FUN-19](./srs.md#srs-fun-19)) |
| `body` | `VARCHAR(2000)` | NULL | Текст відгуку |
| `status` | `review_status` | NOT NULL, DEFAULT 'published' | Видимість; hidden виставляє модератор |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час створення |
| `updated_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час останньої зміни |
| `version` | `INTEGER` | NOT NULL, DEFAULT 1 | Оптимістичне блокування |

**`review_analysis`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `review_id` | `UUID` | PK, FK → reviews.id, ON DELETE CASCADE | Відгук (зв'язок 1:1) |
| `burst_24h_count` | `SMALLINT` | NOT NULL, CHECK (burst_24h_count >= 0) | Кількість відгуків автора за 24 год ([SRS-FUN-28](./srs.md#srs-fun-28)) |
| `is_mutual` | `BOOLEAN` | NOT NULL | Ознака взаємної оцінки |
| `cluster_coeff` | `REAL` | NOT NULL, CHECK (cluster_coeff BETWEEN 0 AND 1) | Коефіцієнт кластеризації |
| `max_cosine` | `REAL` | NOT NULL, CHECK (max_cosine BETWEEN 0 AND 1) | Максимальна косинусна схожість тексту |
| `suspicion_score` | `REAL` | NOT NULL, CHECK (suspicion_score BETWEEN 0 AND 1) | Оцінка підозрілості s ([SRS-FUN-29](./srs.md#srs-fun-29)) |
| `model_version` | `VARCHAR(64)` | NOT NULL | Версія класифікатора |
| `analyzed_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час аналізу |

**`review_embeddings`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `review_id` | `UUID` | PK, FK → reviews.id, ON DELETE CASCADE | Відгук (зв'язок 1:1) |
| `vector` | `REAL[]` | NOT NULL, CHECK (array_length(vector, 1) = 384) | Вектор тексту (sentence-transformers) |
| `model_version` | `VARCHAR(64)` | NOT NULL | Версія моделі |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час обчислення |

**`review_complaints`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `BIGINT` | PK, GENERATED ALWAYS AS IDENTITY | Ідентифікатор скарги |
| `review_id` | `UUID` | FK → reviews.id, NOT NULL | Відгук |
| `complainant_id` | `UUID` | FK → users.id, NOT NULL | Скаржник; UNIQUE (review_id, complainant_id) |
| `reason` | `complaint_reason` | NOT NULL | Причина ([SRS-FUN-20](./srs.md#srs-fun-20)) |
| `comment` | `VARCHAR(500)` | NULL | Пояснення |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час подання |

**`moderation_queue`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `BIGINT` | PK, GENERATED ALWAYS AS IDENTITY | Ідентифікатор елемента черги |
| `kind` | `queue_kind` | NOT NULL | Тип елемента |
| `review_id` | `UUID` | FK → reviews.id, NULL | Відгук для kind = suspicious_review |
| `complaint_id` | `BIGINT` | FK → review_complaints.id, NULL | Скарга для kind = complaint |
| `status` | `queue_status` | NOT NULL, DEFAULT 'open' | Стан елемента |
| `resolution` | `moderation_action` | NULL | Рішення модератора ([SRS-FUN-32](./srs.md#srs-fun-32)) |
| `resolved_by` | `UUID` | FK → users.id, NULL | Модератор |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час постановки в чергу |
| `resolved_at` | `TIMESTAMPTZ` | NULL | Час рішення |

**`rating_snapshots`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `master_id` | `UUID` | PK, FK → master_profiles.user_id | Майстер (один знімок на майстра) |
| `rating` | `NUMERIC(4,3)` | NOT NULL, CHECK (rating BETWEEN 0 AND 5) | R ([SRS-FUN-21](./srs.md#srs-fun-21)) |
| `mean_score` | `NUMERIC(4,3)` | NOT NULL, CHECK (mean_score BETWEEN 0 AND 5) | Середня оцінка |
| `smoothed_rating` | `NUMERIC(4,3)` | NOT NULL, CHECK (smoothed_rating BETWEEN 0 AND 5) | R_s: згладжений рейтинг |
| `district_weight_share` | `NUMERIC(4,3)` | NOT NULL, CHECK (district_weight_share BETWEEN 0 AND 1) | Частка ваги районних відгуків |
| `decay_factor_mean` | `NUMERIC(4,3)` | NOT NULL, CHECK (decay_factor_mean BETWEEN 0 AND 1) | Середній множник затухання |
| `verification_bonus` | `NUMERIC(4,3)` | NOT NULL, CHECK (verification_bonus >= 0) | B |
| `penalty` | `NUMERIC(4,3)` | NOT NULL, CHECK (penalty >= 0) | P |
| `review_count` | `INTEGER` | NOT NULL, CHECK (review_count >= 0) | n_eff |
| `source_event_id` | `UUID` | NULL | Останній оброблений event_id |
| `computed_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час обчислення |

**`moderator_audit_log`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `BIGINT` | PK, GENERATED ALWAYS AS IDENTITY | Ідентифікатор запису |
| `moderator_id` | `UUID` | FK → users.id, NOT NULL | Виконавець ([SRS-NFR-SEC-10](./srs.md#srs-nfr-sec-10)) |
| `action` | `VARCHAR(64)` | NOT NULL | Дія: keep, hide_review, block_author, approve_document, reject_document |
| `object_type` | `VARCHAR(32)` | NOT NULL | Тип об'єкта |
| `object_id` | `VARCHAR(64)` | NOT NULL | Ідентифікатор об'єкта (UUID або BIGINT у текстовому вигляді) |
| `details` | `JSONB` | NULL | Контекст дії |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час дії; таблиця лише для додавання (REVOKE UPDATE, DELETE) |

#### 2.4.4.5. Інтеграція подій

**`outbox`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `BIGINT` | PK, GENERATED ALWAYS AS IDENTITY | Порядковий номер події |
| `event_id` | `UUID` | UNIQUE, NOT NULL, DEFAULT gen_random_uuid() | Ключ ідемпотентності ([SRS-FUN-35](./srs.md#srs-fun-35)) |
| `aggregate_type` | `VARCHAR(32)` | NOT NULL | order, review, master |
| `aggregate_id` | `UUID` | NOT NULL | Ідентифікатор агрегату |
| `event_type` | `VARCHAR(64)` | NOT NULL | order.status_changed, review.created, review.analyzed, review.moderated, master.verification_changed |
| `payload` | `JSONB` | NOT NULL | Тіло події |
| `hmac_sha256` | `CHAR(64)` | NOT NULL | Підпис цілісності (Message Integrity Guard) |
| `attempts` | `SMALLINT` | NOT NULL, DEFAULT 0, CHECK (attempts >= 0) | Кількість спроб публікації |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час запису в тій самій транзакції ([SRS-FUN-33](./srs.md#srs-fun-33)) |
| `published_at` | `TIMESTAMPTZ` | NULL | Час підтвердження брокером ([SRS-FUN-34](./srs.md#srs-fun-34)) |
| `processed_at` | `TIMESTAMPTZ` | NULL | Час підтвердження обробки споживачем або закриття через dead_letter |

**`processed_events`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `event_id` | `UUID` | PK (частина) | Подія; FK відсутній, оскільки рядки outbox підлягають архівуванню |
| `consumer` | `VARCHAR(64)` | PK (частина) | Ім'я споживача |
| `processed_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час обробки |

**`dead_letter`**

| Поле | Тип | Обмеження | Опис |
|---|---|---|---|
| `id` | `BIGINT` | PK, GENERATED ALWAYS AS IDENTITY | Ідентифікатор запису |
| `event_id` | `UUID` | FK → outbox.event_id, NOT NULL | Подія |
| `consumer` | `VARCHAR(64)` | NOT NULL | Споживач або relay |
| `payload` | `JSONB` | NOT NULL | Копія тіла події |
| `error_text` | `TEXT` | NOT NULL | Опис помилки |
| `attempts` | `SMALLINT` | NOT NULL | Кількість спроб |
| `created_at` | `TIMESTAMPTZ` | NOT NULL, DEFAULT now() | Час запису |
| `resolved_at` | `TIMESTAMPTZ` | NULL | Час ручного розбору |

### 2.4.5. Типи ENUM

| Тип | Значення | Термін SRS |
|---|---|---|
| `user_role` | `customer`, `master`, `moderator` | замовник, майстер, модератор |
| `verification_status` | `unverified`, `pending`, `verified`, `rejected` | верифікація майстра; `verified` = «підтверджено» ([SRS-FUN-24](./srs.md#srs-fun-24)) |
| `document_status` | `pending`, `approved`, `rejected` | очікує, схвалено, відхилено ([SRS-FUN-06](./srs.md#srs-fun-06)) |
| `order_status` | `created`, `accepted`, `rejected`, `cancelled`, `in_progress`, `completed`, `confirmed`, `disputed` | створено, прийнято, відхилено, скасовано, виконується, виконано, підтверджено, оскаржено ([Додаток A](./srs.md#додаток-a-автомат-станів-замовлення)) |
| `review_status` | `published`, `hidden` | опублікований, прихований модератором |
| `complaint_reason` | `spam`, `fake`, `abuse`, `other` | причина скарги |
| `queue_kind` | `suspicious_review`, `complaint` | тип елемента черги |
| `queue_status` | `open`, `resolved` | стан елемента черги |
| `moderation_action` | `keep`, `hide_review`, `block_author` | «залишити», «приховати відгук», «заблокувати акаунт автора» ([SRS-FUN-32](./srs.md#srs-fun-32)) |

Ті самі коди використано в схемах `components/schemas` файлу [openapi.yaml](./api/openapi.yaml).

### 2.4.6. Обґрунтування типів даних

| Рішення | Обґрунтування |
|---|---|
| `UUID` для користувачів, замовлень, відгуків | Ідентифікатор не розкриває кількість записів і не підбирається перебором; 16 байт проти змінної довжини `VARCHAR`. Збігається з `format: uuid` у контракті API |
| `SMALLINT` для довідників та `score` | Діапазон довідників менший за 32 767; зменшує розмір індексів і зовнішніх ключів |
| `NUMERIC(10,2)` для цін, `NUMERIC(4,3)` для складових рейтингу | Точне десяткове представлення без помилок округлення двійкових чисел; `FLOAT` не застосовується для грошових значень |
| `TIMESTAMPTZ` | Однозначний момент часу; відповідає `format: date-time` (RFC 3339) в API |
| `VARCHAR(n)` із довжиною з SRS | `VARCHAR(2000)` для `body` і `description` реалізує обмеження [SRS-FUN-19](./srs.md#srs-fun-19) на рівні СУБД; `TEXT` без обмеження застосовано лише для `password_hash` та `error_text` |
| `CITEXT` для `email` | Унікальність без урахування регістру без індексу за виразом `lower(email)` |
| `JSONB` для `materials`, `payload`, `details` | Структура змінна, поля не використовуються в умовах `WHERE`; індексація не потрібна |
| `REAL[]` (384 елементи) для вектора відгуку | Косинусна схожість обчислюється в застосунку серед не більш ніж 500 останніх відгуків одного майстра ([2.6.2](#262-алгоритм-виявлення-накрутки-відгуку)); обсяг сховища: 100 000 × 384 × 4 байт ≈ 154 МБ. Розширення pgvector та індекс HNSW не застосовуються: вибірка обмежена одним майстром, а стек обмежено вимогою [CON-02](./srs.md#14-обмеження-та-припущення) |
| `CHAR(64)` для `hmac_sha256` | Фіксована довжина шістнадцяткового подання HMAC-SHA256 |

### 2.4.7. План індексування

| Таблиця | Індекс | Тип | Запит або обмеження | Вимога |
|---|---|---|---|---|
| `users` | `uq_users_email` на `(email)` `WHERE deleted_at IS NULL` | B-Tree, UNIQUE, часткова | Вхід за електронною поштою | [SRS-FUN-01](./srs.md#srs-fun-01) |
| `users` | `uq_users_telegram` на `(telegram_id)` `WHERE telegram_id IS NOT NULL` | B-Tree, UNIQUE, часткова | Вхід через Telegram | [SRS-FUN-02](./srs.md#srs-fun-02) |
| `users` | `ix_users_district` на `(district_id)` | B-Tree | Зовнішній ключ; вага району | [SRS-FUN-22](./srs.md#srs-fun-22) |
| `refresh_tokens` | `ix_refresh_user_session` на `(user_id, session_id)` | B-Tree | Скасування всіх токенів сесії | [SRS-NFR-SEC-02](./srs.md#srs-nfr-sec-02) |
| `master_services` | `gin_services_trgm` на `((title \|\| ' ' \|\| coalesce(description, '')) gin_trgm_ops)` `WHERE deleted_at IS NULL` | GIN, pg_trgm | Текстовий пошук з допуском помилок | [SRS-FUN-09](./srs.md#srs-fun-09), [SRS-NFR-PERF-02](./srs.md#srs-nfr-perf-02) |
| `master_services` | `ix_services_category` на `(category_id, master_id)` `WHERE deleted_at IS NULL` | B-Tree, часткова | Фільтр за категорією | [SRS-FUN-08](./srs.md#srs-fun-08) |
| `master_districts` | `ix_master_districts_district` на `(district_id, master_id)` | B-Tree | Фільтр за районом (зворотний порядок до PK) | [SRS-FUN-08](./srs.md#srs-fun-08) |
| `rating_snapshots` | `ix_rating_desc` на `(rating DESC, master_id)` | B-Tree | Сортування каталогу за рейтингом | [SRS-FUN-10](./srs.md#srs-fun-10), [SRS-NFR-PERF-01](./srs.md#srs-nfr-perf-01) |
| `orders` | `ix_orders_customer` на `(customer_id, created_at DESC)` | B-Tree | Перелік замовлень замовника | [SRS-FUN-16](./srs.md#srs-fun-16) |
| `orders` | `ix_orders_master` на `(master_id, status, created_at DESC)` | B-Tree | Перелік замовлень майстра за статусом | [SRS-FUN-16](./srs.md#srs-fun-16) |
| `orders` | `uq_orders_review_anchor` на `(id, status, customer_id, master_id)` | B-Tree, UNIQUE | Ціль складеного зовнішнього ключа відгуку | [SRS-FUN-17](./srs.md#srs-fun-17) |
| `order_status_history` | `ix_history_order` на `(order_id, id)` | B-Tree | Історія статусів | [SRS-FUN-15](./srs.md#srs-fun-15) |
| `order_attachments` | `ix_attachments_expiry` на `(expires_at)` `WHERE deleted_at IS NULL AND expires_at IS NOT NULL` | B-Tree, часткова | Щоденне видалення прострочених фото | [SRS-NFR-COMP-01](./srs.md#srs-nfr-comp-01) |
| `reviews` | `uq_reviews_order` на `(order_id)` | B-Tree, UNIQUE | Один відгук на замовлення | [SRS-FUN-18](./srs.md#srs-fun-18) |
| `reviews` | `ix_reviews_master_published` на `(master_id, created_at DESC)` `WHERE status = 'published'` | B-Tree, часткова | Вибірка відгуків для перерахунку R | [SRS-FUN-21](./srs.md#srs-fun-21) |
| `reviews` | `ix_reviews_author_time` на `(author_id, created_at DESC)` | B-Tree | Ознака «відгуків автора за 24 год» | [SRS-FUN-28](./srs.md#srs-fun-28) |
| `reviews` | `ix_reviews_pair` на `(author_id, master_id)` | B-Tree | Ознака взаємної оцінки; ребра графа | [SRS-FUN-27](./srs.md#srs-fun-27) |
| `review_complaints` | `uq_complaint_once` на `(review_id, complainant_id)` | B-Tree, UNIQUE | Одна скарга від користувача на відгук | [SRS-FUN-20](./srs.md#srs-fun-20) |
| `moderation_queue` | `ix_queue_open` на `(created_at)` `WHERE status = 'open'` | B-Tree, часткова | Відкриті елементи черги | [SRS-FUN-31](./srs.md#srs-fun-31) |
| `moderation_queue` | `uq_queue_open_review` на `(review_id)` `WHERE kind = 'suspicious_review' AND status = 'open'` | B-Tree, UNIQUE, часткова | Один відкритий елемент на відгук (ідемпотентність аналізу) | [SRS-FUN-35](./srs.md#srs-fun-35) |
| `outbox` | `uq_outbox_event` на `(event_id)` | B-Tree, UNIQUE | Ідемпотентність; ціль FK `dead_letter` | [SRS-FUN-35](./srs.md#srs-fun-35) |
| `outbox` | `ix_outbox_pending` на `(id)` `WHERE processed_at IS NULL` | B-Tree, часткова | Вибірка пакета ретранслятором | [SRS-FUN-34](./srs.md#srs-fun-34), [SRS-NFR-ASYNC-01](./srs.md#srs-nfr-async-01) |
| `outbox` | `brin_outbox_created` на `(created_at)` | BRIN | Архівування старих рядків | [SRS-NFR-REL-04](./srs.md#srs-nfr-rel-04) |
| `moderator_audit_log` | `ix_audit_moderator` на `(moderator_id, created_at DESC)` | B-Tree | Перегляд дій модератора | [SRS-NFR-SEC-10](./srs.md#srs-nfr-sec-10) |
| `dead_letter` | `ix_dead_unresolved` на `(created_at)` `WHERE resolved_at IS NULL` | B-Tree, часткова | Невирішені події | [SRS-NFR-ASYNC-05](./srs.md#srs-nfr-async-05) |

Hash-індекси не застосовуються: B-Tree виконує пошук за рівністю з порівнянною швидкістю та підтримує UNIQUE. Індекси HNSW/IVFFlat не застосовуються з причини, наведеної в 2.4.6. Перевірка використання `gin_services_trgm` виконується командою `EXPLAIN ANALYZE` ([SRS, розділ 4](./srs.md#4-verification-criteria-критерії-верифікації)).


**Правило запиту до `gin_services_trgm`.** Індекс частковий і побудований за виразом, тому запит повинен містити предикат `deleted_at IS NULL` та вираз `(title || ' ' || coalesce(description, ''))` без змін. Для порівняння короткого запиту з довгим текстом застосовується оператор `<%` (`word_similarity`), який підтримується GIN-індексом; оператор `%` порівнює рядки цілком, і для короткого запиту та довгого опису схожість нижча за поріг 0.3.

```sql
SELECT id FROM master_services
WHERE deleted_at IS NULL
  AND 'змішувач' <% (title || ' ' || coalesce(description, ''));
```

### 2.4.8. Нормалізація та свідомі відхилення від 3NF

Таблиці відповідають третій нормальній формі: кожен неключовий атрибут залежить лише від первинного ключа. Багатозначні зв'язки (райони майстра, послуги, фотографії) винесено в окремі таблиці (`master_districts`, `master_services`, `order_attachments`).

| Відхилення | Причина | Контроль узгодженості |
|---|---|---|
| `reviews.author_id`, `reviews.master_id`, `reviews.order_status` дублюють `orders.customer_id`, `orders.master_id`, `orders.status` | Складений зовнішній ключ потребує цих колонок у таблиці-нащадку для перевірки статусу та авторства на рівні СУБД | Складений FK `fk_reviews_confirmed_order`; розходження неможливе |
| `rating_snapshots` містить похідні значення | Каталог сортується за рейтингом без обчислення формули в запиті ([SRS-NFR-PERF-01](./srs.md#srs-nfr-perf-01)) | Джерело істини — `reviews`; знімок відтворюється алгоритмом [2.6.1](#261-алгоритм-перерахунку-рейтингу-довіри) |
| `order_status_history.actor_role` дублює `users.role` | Роль у момент переходу фіксується незмінно; за зміни ролі історія не спотворюється | Складений FK на `order_transitions` |
| `JSONB`-поля `materials`, `payload`, `details` | Значення атомарні для запитів; структура змінна | Валідація схемою Pydantic у застосунку ([SRS-NFR-SEC-07](./srs.md#srs-nfr-sec-07)) |

### 2.4.9. Технічні поля та політика видалення

| Механізм | Таблиці | Реалізація |
|---|---|---|
| Часові мітки створення та зміни | усі змінювані таблиці | `created_at`, `updated_at` (оновлення тригером `set_updated_at`) |
| Soft delete | `users`, `master_services`, `portfolio_items`, `order_attachments` | `deleted_at`; запити каталогу виключають `deleted_at IS NOT NULL` |
| Оптимістичне блокування | `users`, `master_profiles`, `orders`, `reviews` | `version`; `UPDATE … WHERE version = :expected`; відповідність `expected_version` в API |
| Журнал змін статусу | `orders` | `order_status_history`, запис у тій самій транзакції |
| Журнал дій модератора | модерація | `moderator_audit_log`, лише додавання |
| Каскадне видалення | `refresh_tokens`, `master_districts`, `review_analysis`, `review_embeddings` | `ON DELETE CASCADE` для залежних службових даних; для бізнес-сутностей `ON DELETE RESTRICT` |
### 2.4.10. Перевірка DDL

Схему відтворено у файлі [db/schema.sql](./db/schema.sql) і виконано на PostgreSQL 16.15 без помилок: 25 таблиць, 9 типів ENUM, 55 індексів (разом із первинними та унікальними), 5 тригерів `set_updated_at`. Обмеження цілісності перевірено негативними та позитивними сценаріями (таблиця нижче).

| № | Сценарій | Очікуваний результат | Фактичний результат |
|---|---|---|---|
| 1 | Відгук до замовлення зі статусом `created` | Відхилення | `fk_reviews_confirmed_order` |
| 2 | Відгук від користувача, який не є замовником | Відхилення | `fk_reviews_confirmed_order` |
| 3 | Оцінка 6 | Відхилення | `reviews_score_check` |
| 4 | Коректний відгук до підтвердженого замовлення | Запис створено | `INSERT 0 1` |
| 5 | Другий відгук до того самого замовлення | Відхилення | `uq_reviews_order` |
| 6 | Зміна статусу замовлення, до якого є відгук | Відхилення | `fk_reviews_confirmed_order` (RESTRICT) |
| 7 | Запис створення в історії (`from_status = NULL`) | Запис створено | `INSERT 0 1` |
| 8 | Перехід `created → accepted` від майстра | Запис створено | `INSERT 0 1` |
| 9 | Перехід `created → completed` | Відхилення | `fk_history_transition` |
| 10 | Перехід `completed → confirmed` від майстра | Відхилення | `fk_history_transition` |
| 11 | Елемент черги з двома джерелами | Відхилення | `ck_queue_source` |
| 12 | Другий відкритий елемент для того самого відгуку | Відхилення | `uq_queue_open_review` |
| 13 | Файл 11 000 000 байт | Відхилення | `order_attachments_size_bytes_check` |
| 14 | Користувач без `email` і `telegram_id` | Відхилення | `ck_users_identity` |
| 15 | Дубль електронної пошти в іншому регістрі | Відхилення | `uq_users_email` |
| 16 | `dead_letter` для неіснуючого `event_id` | Відхилення | `dead_letter_event_id_fkey` |
| 17 | Пошук `<%` за 5 000 рядків із предикатом `deleted_at IS NULL` | Використання GIN | `Bitmap Index Scan on gin_services_trgm` |

Обмеження перевірки: сценарій 17 виконано на малому наборі з вимкненим послідовним скануванням (`enable_seqscan = off`); оцінка продуктивності за [SRS-NFR-PERF-02](./srs.md#srs-nfr-perf-02) виконується в Розділі 3 на обсязі за [SRS-NFR-SCAL-01](./srs.md#srs-nfr-scal-01).

## 2.5. Специфікація міжсервісних контрактів (API)

Підхід API-First: контракт зафіксовано до реалізації та використовується для генерації серверних заглушок і клієнтських SDK. Деталізовану специфікацію кінцевих точок у форматі OpenAPI 3.0 зафіксовано у файлі [openapi.yaml](./api/openapi.yaml). Вимога [SRS-NFR-MNT-03](./srs.md#srs-nfr-mnt-03) (100 % кінцевих точок описано специфікацією OpenAPI) виконується цим файлом.

### 2.5.1. Контейнери, між якими визначено інтерфейс

| Клієнт (C4 Level 2) | Сервер (C4 Level 2) | Протокол | Охоплені сценарії |
|---|---|---|---|
| Web Browser (SPA) | Web Application (Flask) | REST, HTTPS, JSON | Автентифікація, каталог, замовлення, відгуки, модерація |
| Telegram Bot (aiogram) | Web Application (Flask) | REST, HTTPS, JSON | Ті самі кінцеві точки з токеном користувача (вхід, перегляд і зміна статусу замовлення) |
| Docker Compose healthcheck | Web Application (Flask) | HTTP | `GET /health/ready` |

Інтерфейс «Web Application → Trust Engine» є асинхронним і реалізується подіями `outbox`/Celery ([ADR-001](./adr/0001-choice-of-technology.md)); синхронний API для нього не створюється.

### 2.5.2. Перелік кінцевих точок

Базовий шлях: `/api/v1`. Ім'я ресурсу — іменник у множині; зміна стану виконується методом `PATCH` (часткове оновлення статусу) або `PUT` (ідемпотентне рішення модератора); створення — `POST` із кодом 201.

| Метод | Шлях | operationId | Доступ | Коди відповідей |
|---|---|---|---|---|
| POST | `/auth/login` | `loginWithPassword` | публічна | 200, 400, 401, 422, 429, 500, 503 |
| POST | `/auth/refresh` | `refreshTokens` | публічна | 200, 400, 401, 422, 429, 500, 503 |
| GET | `/masters` | `listMasters` | публічна | 200, 400, 422, 429, 500, 503 |
| GET | `/masters/{masterId}/rating-passport` | `getRatingPassport` | публічна | 200, 400, 404, 429, 500, 503 |
| POST | `/orders` | `createOrder` | JWT | 201, 400, 401, 403, 404, 422, 429, 500, 503 |
| GET | `/orders` | `listMyOrders` | JWT | 200, 400, 401, 422, 429, 500, 503 |
| GET | `/orders/{orderId}` | `getOrder` | JWT | 200, 400, 401, 403, 404, 429, 500, 503 |
| PATCH | `/orders/{orderId}/status` | `changeOrderStatus` | JWT | 200, 400, 401, 403, 404, 409, 422, 429, 500, 503 |
| POST | `/orders/{orderId}/attachments` | `uploadOrderAttachment` | JWT | 201, 400, 401, 403, 404, 409, 413, 415, 429, 500, 503 |
| POST | `/orders/{orderId}/review` | `createReview` | JWT | 201, 400, 401, 403, 404, 409, 422, 429, 500, 503 |
| POST | `/reviews/{reviewId}/complaints` | `createComplaint` | JWT | 201, 400, 401, 404, 409, 422, 429, 500, 503 |
| GET | `/moderation/queue` | `listModerationQueue` | JWT | 200, 400, 401, 403, 422, 429, 500, 503 |
| PUT | `/moderation/queue/{itemId}/resolution` | `resolveModerationItem` | JWT | 200, 400, 401, 403, 404, 409, 422, 429, 500, 503 |
| GET | `/moderation/stats` | `getModerationStats` | JWT | 200, 401, 403, 429, 500, 503 |
| GET | `/health/ready` | `getReadiness` | публічна | 200, 503 |

### 2.5.3. Автентифікація та авторизація

| Параметр | Значення | Вимога |
|---|---|---|
| Схема | `securitySchemes.bearerAuth`: `type: http`, `scheme: bearer`, `bearerFormat: JWT` | [SRS-FUN-03](./srs.md#srs-fun-03) |
| Алгоритм підпису | RS256 | [SRS-NFR-SEC-02](./srs.md#srs-nfr-sec-02) |
| TTL access-токена | 15 хв (`expires_in: 900`) | [SRS-NFR-SEC-02](./srs.md#srs-nfr-sec-02) |
| TTL refresh-токена | 7 діб; ротація; повторне використання скасовує сесію | [SRS-NFR-SEC-02](./srs.md#srs-nfr-sec-02) |
| Claims | `sub` (UUID), `role` (`user_role`), `sid` (UUID), `iat`, `exp`, `jti` | [SRS-FUN-04](./srs.md#srs-fun-04) |
| Публічні кінцеві точки | `security: []` для `/auth/*`, `GET /masters`, `GET /masters/{masterId}/rating-passport`, `GET /health/ready` | — |

### 2.5.4. Обробка помилок

| Код | Коли повертається | Приклади `code` |
|---|---|---|
| 400 | Некоректний JSON, формат UUID або тип параметра | `BAD_REQUEST` |
| 401 | Токен відсутній, недійсний або прострочений; хибні облікові дані | `TOKEN_EXPIRED`, `INVALID_CREDENTIALS`, `REFRESH_TOKEN_REUSED` |
| 403 | Роль або власність недостатні | `ORDER_ROLE_NOT_ALLOWED`, `FORBIDDEN` |
| 404 | Ресурс відсутній або недоступний | `NOT_FOUND` |
| 409 | Конфлікт зі станом | `ORDER_INVALID_TRANSITION` ([SRS-FUN-13](./srs.md#srs-fun-13)), `ORDER_VERSION_CONFLICT`, `ORDER_NOT_CONFIRMED`, `REVIEW_ALREADY_EXISTS`, `COMPLAINT_ALREADY_EXISTS` |
| 422 | Порушення схеми: `minimum`, `maximum`, `minLength`, `maxLength`, `pattern`, `enum` | `VALIDATION_FAILED` + масив `details` |
| 413 | Файл більший за 10 МБ | `FILE_TOO_LARGE` |
| 415 | Недозволений тип файлу | `UNSUPPORTED_MEDIA_TYPE` |
| 429 | Перевищено ліміт ([SRS-NFR-SEC-05](./srs.md#srs-nfr-sec-05)); заголовок `Retry-After` | `RATE_LIMITED` |
| 500 | Внутрішня помилка; деталі лише в журналі за `request_id` | `INTERNAL_ERROR` |
| 503 | PostgreSQL недоступна; заголовок `Retry-After` | `SERVICE_UNAVAILABLE` |

Усі помилки мають єдину схему `Error` (`code`, `message`, `request_id`); `request_id` збігається з полем журналу ([SRS-NFR-OBS-02](./srs.md#srs-nfr-obs-02)).

### 2.5.5. Валідація вхідних даних

| Поле | Обмеження в контракті | Збіг із даними |
|---|---|---|
| `ReviewCreate.score` | `integer`, `minimum: 1`, `maximum: 5` | `reviews.score SMALLINT CHECK (1..5)` |
| `ReviewCreate.body` | `maxLength: 2000` | `reviews.body VARCHAR(2000)` |
| `OrderCreate.description` | `minLength: 10`, `maxLength: 2000` | `orders.description VARCHAR(2000)` |
| `LoginRequest.password` | `minLength: 8`, `maxLength: 128` | Хеш Argon2id, довжина пароля не зберігається |
| `limit` | `minimum: 1`, `maximum: 100`, `default: 20` | Захист від вибірки без обмежень |
| `q` | `minLength: 2`, `maxLength: 100` | Мінімальна довжина для триграмного пошуку |
| `Idempotency-Key` | `format: uuid`, обов'язковий для `POST /orders` | Запобігання дублюванню замовлення при повторі |
| `category_id`, `district_id` | `int32`, `minimum: 1`, `maximum: 32767` | `SMALLINT` (діапазон 1…32767) |
| `price_from` | `maximum: 99999999.99`, `multipleOf: 0.01` | `NUMERIC(10,2)` |
| `file` (вкладення) | `format: binary`; 413 за розміру понад 10485760 байт; 415 за типу поза `image/jpeg`, `image/png`, `image/webp` | `order_attachments.size_bytes`, `mime_type` |
| Ідентифікатори ресурсів | `format: uuid` | `UUID` |

### 2.5.6. Валідація контракту

Файл проходить перевірку `openapi-spec-validator` без помилок (15 операцій, 14 шляхів). Перевірка входить до конвеєра CI ([SRS-NFR-MNT-04](./srs.md#srs-nfr-mnt-04)).

Фрагмент контракту (повний текст: [openapi.yaml](./api/openapi.yaml)):

```yaml
paths:
  /orders/{orderId}/review:
    post:
      tags: [reviews]
      operationId: createReview
      summary: Створення відгуку до підтвердженого замовлення
      parameters:
        - $ref: '#/components/parameters/OrderId'
      requestBody:
        required: true
        content:
          application/json:
            schema:
              $ref: '#/components/schemas/ReviewCreate'
      responses:
        '201': { description: Відгук створено }
        '401': { $ref: '#/components/responses/Unauthorized' }
        '403': { $ref: '#/components/responses/Forbidden' }
        '404': { $ref: '#/components/responses/NotFound' }
        '409': { $ref: '#/components/responses/Conflict' }
        '422': { $ref: '#/components/responses/ValidationFailed' }
components:
  schemas:
    ReviewCreate:
      type: object
      required: [score]
      additionalProperties: false
      properties:
        score: { type: integer, format: int32, minimum: 1, maximum: 5 }
        body:  { type: string, maxLength: 2000 }
```

## 2.6. Моделювання логіки критичних вузлів

Обрано три алгоритми контейнерів **Trust Engine** і **Outbox Relay** ([C4 Level 3](#22-компонентне-моделювання-критичного-сервісу-системи)), де зосереджено обчислювальну та координаційну логіку: перерахунок рейтингу довіри, виявлення накрутки відгуку, публікація подій Transactional Outbox.

### 2.6.0. Нотація блок-схем

| Елемент | Правило |
|---|---|
| Присвоювання | Оператор `:=`. Знак `=` застосовується лише як порівняння в умовах |
| Логічні зв'язки | `AND`, `OR`, `NOT` великими літерами |
| Індекси | `Review[i]`, `Author[i]`, `O[j]`, `Batch[i]`; нумерація з 0; кількість елементів: `n`, `o`, `b` |
| Належність множині | `∈`; `D_M` — множина районів обслуговування майстра `M` |
| Індикатор | `1[умова]` дорівнює 1, якщо умова істинна, і 0 в іншому випадку |
| Блоки (ДСТУ ISO 5807) | Термінатор — `([ ])`; процес — `[ ]`; рішення — `{ }`; дані (ввід/вивід) — `[/ /]`; попередньо визначений процес (звернення до зовнішнього компонента) — `[[ ]]` |
| Лічильники спроб | `k` — спроби в межах одного виконання; `K_max` — ліміт |

Відповідність символів сутностям даних і контракту:

| Символ | Сутність | Джерело |
|---|---|---|
| `M`, `master_id` | `master_profiles.user_id` | [2.4](#24-проєктування-та-документування-моделей-даних) |
| `Review[i].score` | `reviews.score` (1…5) | `ReviewCreate.score` в [openapi.yaml](./api/openapi.yaml) |
| `Review[i].created_at` | `reviews.created_at` | `Review.created_at` |
| `Review[i].s` | `review_analysis.suspicion_score` (`NULL`, якщо аналіз не завершено) | [SRS-FUN-29](./srs.md#srs-fun-29) |
| `Author[i].district_id`, `Author[i].is_blocked` | `users.district_id`, `users.is_blocked` | [2.4.4](#244-специфікація-таблиць) |
| `D_M` | `master_districts.district_id` для `M` | [SRS-FUN-22](./srs.md#srs-fun-22) |
| `Prof.verification_status` | `master_profiles.verification_status` | `VerificationStatus` в API |
| `C` | середня оцінка опублікованих відгуків платформи; якщо відгуків немає, `C := C_0` | Розділ 1, підрозділ 1.5.1 |
| `E`, `event_id` | `outbox.event_id` | [SRS-FUN-35](./srs.md#srs-fun-35) |
| `O[j]` | `review_embeddings.vector` інших відгуків майстра | [2.4.6](#246-обґрунтування-типів-даних) |

Параметри:

| Параметр | Значення | Опис |
|---|---|---|
| `α`, `τ`, `m`, `θ`, `B_v`, `p`, `P_max`, `C_0` | визначаються експериментально (Розділ 3) | Параметри формули R, порогу підозрілості та штрафу; зберігаються в конфігурації |
| `K_max` | 5 | Ліміт повторів операції в межах задачі |
| `t_0` | 2 с | Початкова затримка повтору; `t_k := t_0 · 2^k` |
| `J_max` | 500 | Ліміт порівнюваних векторів |
| `T` | 5 хв | Строк очікування обробки до повторної публікації ([ADR-001](./adr/0001-choice-of-technology.md)) |
| `N_max` | 10 | Ліміт спроб публікації події |
| `F_max` | 3 | Ліміт послідовних відмов публікації в пакеті |
| `t_pub` | 2 с | Тайм-аут публікації однієї події |
| `d_0`, `d_max` | 1 с, 60 с | Початкова та гранична затримка циклу ретранслятора |


### 2.6.1. Алгоритм перерахунку рейтингу довіри

**Вузол:** `RecalculateRating UseCase`, `Rating Calculator`, `Penalty Policy` (Trust Engine, C4 Level 3 частина 2). **Тригери:** події `order.status_changed` (перехід у `confirmed`), `review.analyzed`, `review.moderated`, `master.verification_changed` ([SRS-FUN-26](./srs.md#srs-fun-26)). **Вимоги:** [SRS-FUN-21…25](./srs.md#srs-fun-21), [SRS-FUN-30](./srs.md#srs-fun-30), [SRS-NFR-ASYNC-02](./srs.md#srs-nfr-async-02).

**Математична модель.** Для відгуків `Review[i]`, `i = 0 … n−1`, зі статусом `published` авторів без блокування:

`Δt_i := MAX(0, t_now − Review[i].created_at)` (у добах); `d_i := 2^(−Δt_i / τ)`; `w_i := w_d_i · d_i`; `w_d_i := α`, якщо `Author[i].district_id ∈ D_M`, інакше `w_d_i := 1`;

`R_s := (Σ w_i · Review[i].score + m · C) / (Σ w_i + m)`; `P := MIN(P_max, p · N_s)`, де `N_s` — кількість відгуків із `Review[i].s ≥ θ`; `R := MAX(0, MIN(5, R_s + B − P))`, де `B := B_v · 1[Prof.verification_status = verified]`.

Знаменник `Σ w_i + m` додатний за умови `m > 0`, тому поділ на нуль неможливий і за відсутності відгуків (`R_s := C`).

**Кроки.**

1. Вхід: `M := master_id`, `E := event_id`. `k := 0`.
2. Прочитати з БД відгуки `Review[0..n−1]`, авторів `Author[i]`, множину `D_M`, профіль `Prof`, середню оцінку `C`, конфігурацію. За помилки БД або тайм-ауту: `k := k + 1`; якщо `k < K_max`, очікувати `t_k` і повторити крок 2; інакше записати подію в `dead_letter` і завершити.
3. Якщо `n = 0`, встановити всі накопичувачі та показники в 0 і перейти до кроку 6.
4. Для кожного `i` від 0 до `n−1`: пропустити відгук, якщо `Review[i].score < 1 OR Review[i].score > 5 OR Author[i].is_blocked = TRUE`; інакше накопичити `S_w`, `S_wr`, `S_s`, `S_d`, `S_wd`, `n_eff` за формулами моделі; якщо `Review[i].s ≠ NULL AND Review[i].s ≥ θ`, збільшити `N_s`.
5. Якщо `n_eff = 0`, перейти до кроку 6 з нульовими показниками; інакше `mean := S_s / n_eff`, `dec := S_d / n_eff`, `sh := S_wd / S_w`.
6. Обчислити `R_s`, `B`, `P`, `R`.
7. У одній транзакції виконати `UPSERT rating_snapshots` (поля `rating := R`, `mean_score := mean`, `smoothed_rating := R_s`, `district_weight_share := sh`, `decay_factor_mean := dec`, `verification_bonus := B`, `penalty := P`, `review_count := n_eff`, `source_event_id := E`) та `INSERT processed_events (E, consumer)`. За помилки запису перейти до кроку 2 із лічильником `k`.
8. Скинути кеш каталогу Redis для `M`. Помилка Redis не перериває алгоритм (запис у журнал; кеш спливає за TTL; [SRS-NFR-REL-04](./srs.md#srs-nfr-rel-04)).

**Складність:** O(n) за часом, O(1) додаткової пам'яті; `n ≤ 100 000` ([SRS-NFR-SCAL-01](./srs.md#srs-nfr-scal-01)).

**Блок-схема.**

```mermaid
graph TD
  S([Початок]) --> I[/"Ввід: M := master_id; E := event_id"/]
  I --> K0["k := 0"]
  K0 --> RD[["Читання за M: Review[0..n-1]; Author[i]; D_M; Prof; C; cfg"]]
  RD --> Q1{"Помилка БД OR тайм-аут"}
  Q1 -- Так --> K1["k := k + 1"]
  K1 --> Q2{"k < K_max"}
  Q2 -- Так --> W1["Очікування t_k := t_0 · 2^k"] --> RD
  Q2 -- Ні --> DL[/"Запис у dead_letter; метрика помилки"/] --> EN([Кінець])
  Q1 -- Ні --> Q3{"n = 0"}
  Q3 -- Так --> Z["S_w := 0; S_wr := 0; N_s := 0; mean := 0; dec := 0; sh := 0"]
  Q3 -- Ні --> INIT["i := 0; S_w := 0; S_wr := 0; S_s := 0; S_d := 0; S_wd := 0; N_s := 0; n_eff := 0"]
  INIT --> LP{"i < n"}
  LP -- Так --> Q4{"Review[i].score < 1 OR Review[i].score > 5 OR Author[i].is_blocked = TRUE"}
  Q4 -- Так --> SK["i := i + 1"] --> LP
  Q4 -- Ні --> CALC["Δt := MAX(0, (t_now − Review[i].created_at) / 86400); d := 2^(−Δt/τ)"]
  CALC --> Q5{"Author[i].district_id ∈ D_M"}
  Q5 -- Так --> WD1["w_d := α; g := 1"]
  Q5 -- Ні --> WD2["w_d := 1; g := 0"]
  WD1 --> ACC
  WD2 --> ACC["w := w_d · d; S_w := S_w + w; S_wr := S_wr + w · Review[i].score; S_s := S_s + Review[i].score; S_d := S_d + d; S_wd := S_wd + g · w; n_eff := n_eff + 1"]
  ACC --> Q6{"Review[i].s ≠ NULL AND Review[i].s ≥ θ"}
  Q6 -- Так --> NS["N_s := N_s + 1"] --> NXT
  Q6 -- Ні --> NXT["i := i + 1"] --> LP
  LP -- Ні --> Q9{"n_eff = 0"}
  Q9 -- Так --> Z
  Q9 -- Ні --> MEAN["mean := S_s / n_eff; dec := S_d / n_eff; sh := S_wd / S_w"]
  MEAN --> FIN
  Z --> FIN["R_s := (S_wr + m · C) / (S_w + m); B := B_v · 1[Prof.verification_status = verified]; P := MIN(P_max, p · N_s); R := MAX(0, MIN(5, R_s + B − P))"]
  FIN --> TX[["Транзакція: UPSERT rating_snapshots(M, R, ...); INSERT processed_events(E, consumer)"]]
  TX --> Q7{"Помилка запису БД"}
  Q7 -- Так --> K1
  Q7 -- Ні --> CA["Скидання кешу каталогу Redis для M"]
  CA --> Q8{"Помилка Redis"}
  Q8 -- Так --> LG[/"Журнал: попередження; кеш спливе за TTL"/] --> EN
  Q8 -- Ні --> EN
```

**Крайові умови.**

| Ситуація | Поведінка |
|---|---|
| Немає відгуків (`n = 0`) | `R_s := C`; показники складових нульові |
| Усі відгуки пропущено (`n_eff = 0`) | Те саме; ділення на `n_eff` не виконується |
| `Review[i].score` поза 1…5 (порушення CHECK) | Відгук пропущено |
| `Δt_i < 0` (розбіжність годинників) | `Δt_i := 0` |
| Помилка БД або тайм-аут читання чи запису | Повтор до `K_max` із експоненційною затримкою; потім `dead_letter` |
| Подію оброблено раніше | Відхиляється Idempotency Guard до виклику алгоритму (`processed_events`) |
| Недоступний Redis | Алгоритм завершується успішно; кеш спливає за TTL |
| `R` поза [0; 5] | Обмежується функціями `MAX`, `MIN` |


### 2.6.2. Алгоритм виявлення накрутки відгуку

**Вузол:** `AnalyzeReview UseCase`, `Graph Feature Extractor`, `Text Similarity Scorer`, `Fraud Classifier` (Trust Engine, C4 Level 3 частина 3). **Тригер:** подія `review.created`. **Вимоги:** [SRS-FUN-27…31](./srs.md#srs-fun-27), [SRS-NFR-ASYNC-04](./srs.md#srs-nfr-async-04), [SRS-NFR-ALG-01](./srs.md#srs-nfr-alg-01).

**Ознаки.** `n24` — кількість відгуків автора за 24 год до `r.created_at`; `mut` — ознака взаємної оцінки (існує відгук автора `r.master_id` про `r.author_id`); `cc` — коефіцієнт кластеризації локального підграфа `H` радіуса 2 навколо автора; `max_cos := MAX_j (v · O[j]) / (‖v‖ · ‖O[j]‖)` — максимальна косинусна схожість тексту з іншими відгуками майстра. Оцінка підозрілості `s := Clf(x)`, `x := (n24, mut, cc, max_cos)`, `s ∈ [0; 1]`.

**Кроки.**

1. Вхід: `V := review_id`, `E := event_id`; `k := 0`.
2. Прочитати відгук `r`, список `A[0..a−1]` відгуків автора за 24 год і вектори `O[0..o−1]` інших відгуків майстра. За помилки БД перейти до кроку 11.
3. Якщо `r = NULL OR r.status ≠ published`, записати в журнал пропуск і завершити (подію оброблено без побічного ефекту).
4. Якщо `r.body = NULL OR LEN(r.body) = 0`, встановити `v := NULL`, `max_cos := 0` і перейти до кроку 7.
5. Обчислити вектор `v := Embed(r.body)` з тайм-аутом 2 с. За помилки моделі або тайм-ауту перейти до кроку 11.
6. Для `j` від 0 до `MIN(o, J_max) − 1`: якщо `O[j] ≠ NULL`: якщо `‖v‖ · ‖O[j]‖ = 0`, то `c := 0`, інакше `c := (v · O[j]) / (‖v‖ · ‖O[j]‖)`; `max_cos := MAX(max_cos, c)`.
7. Обчислити `n24 := COUNT(A)`, `mut`, побудувати `H := EgoGraph(G, r.author_id, 2)`; якщо `V(H) < 3`, то `cc := 0`, інакше `cc := ClusterCoeff(H)`.
8. Обчислити `s := Clf(x)`. Якщо модель недоступна або `s < 0 OR s > 1`, перейти до кроку 11.
9. У одній транзакції виконати `UPSERT review_analysis`, `UPSERT review_embeddings`, `INSERT outbox (review.analyzed)`, `INSERT processed_events`. Якщо `s ≥ θ`, додатково `INSERT moderation_queue (kind := suspicious_review, review_id := V) ON CONFLICT DO NOTHING`.
10. `COMMIT` і зафіксувати метрику `suspicion_score`. За помилки запису перейти до кроку 11. Кінець.
11. `k := k + 1`. Якщо `k < K_max`, очікувати `t_k` і перейти до кроку 2; інакше записати подію в `dead_letter` і завершити.

**Складність:** O(MIN(o, J_max) · 384) для порівняння векторів; граф обмежено підграфом радіуса 2.

**Блок-схема.**

```mermaid
graph TD
  S([Початок]) --> I[/"Ввід: V := review_id; E := event_id"/]
  I --> K0["k := 0"]
  K0 --> RD[["Читання: r := Review[V]; A[0..a-1] := відгуки автора за 24 год; O[0..o-1] := вектори інших відгуків майстра"]]
  RD --> Q0{"Помилка БД OR тайм-аут"}
  Q0 -- Так --> RT
  Q0 -- Ні --> Q1{"r = NULL OR r.status ≠ published"}
  Q1 -- Так --> SKP[/"Журнал: відгук пропущено"/] --> EN([Кінець])
  Q1 -- Ні --> Q2{"r.body = NULL OR LEN(r.body) = 0"}
  Q2 -- Так --> V0["v := NULL; max_cos := 0"]
  Q2 -- Ні --> EMB[["v := Embed(r.body), тайм-аут 2 с"]]
  EMB --> Q3{"Помилка моделі OR тайм-аут"}
  Q3 -- Так --> RT["k := k + 1"]
  Q3 -- Ні --> J0["j := 0; max_cos := 0"]
  RT --> Q4{"k < K_max"}
  Q4 -- Так --> RD
  Q4 -- Ні --> DL[/"Запис у dead_letter"/] --> EN
  J0 --> LP{"j < MIN(o, J_max)"}
  LP -- Так --> Q5{"O[j] ≠ NULL"}
  Q5 -- Ні --> NJ["j := j + 1"] --> LP
  Q5 -- Так --> Q5b{"‖v‖ · ‖O[j]‖ = 0"}
  Q5b -- Так --> C0["c := 0"] --> MX
  Q5b -- Ні --> CS["c := (v · O[j]) / (‖v‖ · ‖O[j]‖)"] --> MX["max_cos := MAX(max_cos, c); j := j + 1"]
  MX --> LP
  LP -- Ні --> FT
  V0 --> FT["n24 := COUNT(A); mut := EXISTS(відгук з автором r.master_id про r.author_id); H := EgoGraph(G, r.author_id, 2)"]
  FT --> Q10{"V(H) < 3"}
  Q10 -- Так --> CC0["cc := 0"] --> X
  Q10 -- Ні --> CC1["cc := ClusterCoeff(H)"] --> X["x := (n24, mut, cc, max_cos); s := Clf(x)"]
  X --> Q6{"Помилка моделі OR s < 0 OR s > 1"}
  Q6 -- Так --> RT
  Q6 -- Ні --> TX[["Транзакція: UPSERT review_analysis(V, x, s); UPSERT review_embeddings(V, v); INSERT outbox(review.analyzed); INSERT processed_events(E)"]]
  TX --> Q7{"s ≥ θ"}
  Q7 -- Так --> MQ[["INSERT moderation_queue(kind := suspicious_review, review_id := V) ON CONFLICT DO NOTHING"]]
  Q7 -- Ні --> CM
  MQ --> CM[/"COMMIT; метрика suspicion_score"/]
  CM --> Q8{"Помилка запису БД"}
  Q8 -- Так --> RT
  Q8 -- Ні --> EN
```

**Крайові умови.**

| Ситуація | Поведінка |
|---|---|
| Відгук видалено або приховано до початку аналізу | Пропуск без запису |
| Текст відгуку порожній | `max_cos := 0`; ознаки графа обчислюються |
| Немає інших відгуків майстра (`o = 0`) | Цикл не виконується; `max_cos := 0` |
| Нульовий вектор (`‖v‖ · ‖O[j]‖ = 0`) | `c := 0`; ділення на нуль неможливе |
| Підграф `H` містить менше 3 вершин | `cc := 0` |
| Модель векторизації або класифікатор недоступні, тайм-аут | Повтор до `K_max`; потім `dead_letter`; рейтинг не змінюється |
| `s` поза [0; 1] або нечислове | Трактується як помилка моделі |
| Повторна доставка події | `INSERT moderation_queue … ON CONFLICT DO NOTHING` та `processed_events` усувають побічні ефекти |


### 2.6.3. Алгоритм публікації подій Transactional Outbox

**Вузол:** `Outbox Relay` ([ADR-001](./adr/0001-choice-of-technology.md)). **Вимоги:** [SRS-FUN-33…35](./srs.md#srs-fun-33), [SRS-NFR-ASYNC-01](./srs.md#srs-nfr-async-01), [SRS-NFR-ASYNC-05](./srs.md#srs-nfr-async-05), [SRS-NFR-REL-04](./srs.md#srs-nfr-rel-04). Семантика доставки: щонайменше один раз; ідемпотентність споживачів за `event_id`.

**Кроки (нескінченний цикл із керованими затримками).**

1. `d := d_0`. Початок транзакції.
2. Вибрати пакет `Batch[0..b−1]` (до 100 рядків) `WHERE processed_at IS NULL AND (published_at IS NULL OR published_at < t_now − T) ORDER BY id FOR UPDATE SKIP LOCKED`. За помилки БД: `ROLLBACK`, `d := MIN(2 · d, d_max)`, очікування `d`, повернення до кроку 1.
3. Якщо `b = 0`: `COMMIT`, `d := d_0`, очікування 1 с, повернення до кроку 1.
4. `i := 0`, `f := 0`. Для кожного `i < b`:
   1. Якщо `Batch[i].attempts ≥ N_max`: записати подію в `dead_letter` (`consumer := relay`), `Batch[i].processed_at := t_now`; перейти до `i := i + 1`.
   2. Опублікувати подію в Celery з `task_id := Batch[i].event_id` і тайм-аутом `t_pub`.
   3. Якщо `ack = FALSE OR` тайм-аут: `Batch[i].attempts := Batch[i].attempts + 1`, `f := f + 1`; якщо `f ≥ F_max`, перервати обробку пакета (`i := b`).
   4. Інакше `Batch[i].published_at := t_now`, `Batch[i].attempts := Batch[i].attempts + 1`, `f := 0`.
5. Виконати `UPDATE outbox` для `Batch[0..b−1]` і `COMMIT`. За помилки `COMMIT` записати попередження про можливі дублі та виконати `ROLLBACK` із затримкою за кроком 2.
6. Оновити метрику `outbox_lag := t_now − MIN(created_at)` для непублікованих рядків.
7. Якщо `f ≥ F_max` (брокер недоступний): `d := MIN(2 · d, d_max)`, очікування `d`; інакше `d := d_0`, очікування 1 с. Повернення до кроку 1.

Подія вважається обробленою, коли споживач встановлює `processed_at`; якщо цього не сталося протягом `T`, ретранслятор публікує її повторно (захист від втрати повідомлень у Redis, [ADR-001](./adr/0001-choice-of-technology.md)).

**Складність:** O(b) на ітерацію; `b ≤ 100`; черга оброблюється зі швидкістю до 100 подій/с, що забезпечує Outbox lag p95 ≤ 5 с.

**Блок-схема.**

```mermaid
graph TD
  S([Початок]) --> D0["d := d_0; f := 0"]
  D0 --> CY["Початок циклу: BEGIN"]
  CY --> SEL[["Batch[0..b-1] := SELECT outbox WHERE processed_at IS NULL AND (published_at IS NULL OR published_at < t_now − T) ORDER BY id LIMIT 100 FOR UPDATE SKIP LOCKED"]]
  SEL --> Q1{"Помилка БД"}
  Q1 -- Так --> RB["ROLLBACK; d := MIN(2 · d, d_max)"] --> SL1["Очікування d"] --> CY
  Q1 -- Ні --> Q2{"b = 0"}
  Q2 -- Так --> SL0["COMMIT; d := d_0; очікування 1 с"] --> CY
  Q2 -- Ні --> I0["i := 0; f := 0"]
  I0 --> LP{"i < b"}
  LP -- Так --> Q3{"Batch[i].attempts ≥ N_max"}
  Q3 -- Так --> DLQ[["INSERT dead_letter(Batch[i].event_id, consumer := relay); Batch[i].processed_at := t_now"]]
  DLQ --> NX["i := i + 1"] --> LP
  Q3 -- Ні --> PUB[["ack := Publish(Batch[i].event_type, Batch[i].payload, task_id := Batch[i].event_id), тайм-аут t_pub"]]
  PUB --> Q4{"ack = FALSE OR тайм-аут"}
  Q4 -- Так --> FL["Batch[i].attempts := Batch[i].attempts + 1; f := f + 1"]
  Q4 -- Ні --> OK["Batch[i].published_at := t_now; Batch[i].attempts := Batch[i].attempts + 1; f := 0"]
  FL --> Q5{"f ≥ F_max"}
  Q5 -- Так --> BR["Припинення пакета: i := b"] --> LP
  Q5 -- Ні --> NX
  OK --> NX
  LP -- Ні --> UPD[["UPDATE outbox для Batch[0..b-1]; COMMIT"]]
  UPD --> Q6{"Помилка COMMIT"}
  Q6 -- Так --> LG[/"Журнал: можливі дублі; ідемпотентність споживачів за event_id"/] --> RB
  Q6 -- Ні --> MT["lag := t_now − MIN(created_at WHERE published_at IS NULL); метрика outbox_lag"]
  MT --> Q7{"f ≥ F_max"}
  Q7 -- Так --> BO["d := MIN(2 · d, d_max); очікування d"] --> CY
  Q7 -- Ні --> D1["d := d_0; очікування 1 с"] --> CY
```

**Крайові умови.**

| Ситуація | Поведінка |
|---|---|
| Таблиця `outbox` порожня | Очікування 1 с без навантаження на СУБД |
| Два екземпляри ретранслятора | `FOR UPDATE SKIP LOCKED` виключає повторне читання тих самих рядків |
| Redis недоступний | Публікації завершуються тайм-аутом; після `F_max` відмов пакет перервано, затримка зростає до `d_max`; події залишаються в `outbox` |
| Збій між публікацією та `COMMIT` | Подія може бути опублікована повторно; дублікат відкидає Idempotency Guard |
| Подія не обробляється споживачем | Повторна публікація через `T`; після `N_max` спроб запис у `dead_letter` |
| Помилка БД | `ROLLBACK`, експоненційна затримка до `d_max` |

## 2.7. Інтеграційний аудит та верифікація цілісності доменів

Підрозділ фіксує наскрізну перевірку трьох артефактів: схеми даних ([2.4](#24-проєктування-та-документування-моделей-даних), [db/schema.sql](./db/schema.sql)), контракту API ([2.5](#25-специфікація-міжсервісних-контрактів-api), [openapi.yaml](./api/openapi.yaml)) і алгоритмів ([2.6](#26-моделювання-логіки-критичних-вузлів)). Аудит виконано за трьома напрямами: «API → БД», «Логіка → API/БД», «Готовність до реалізації». Усі розбіжності усунено у відповідних файлах; фінальний стан відповідає таблицям нижче.

### 2.7.1. Відповідність «API → БД»

| Поле API | Тип в API | Стовпець БД | Тип в БД | Результат |
|---|---|---|---|---|
| `*_id` (користувач, замовлення, відгук, майстер) | `string`, `format: uuid` | `users.id`, `orders.id`, `reviews.id`, `master_profiles.user_id` | `UUID` | Збігається |
| `category_id`, `district_id` | `integer`, `int32`, `1…32767` | `categories.id`, `districts.id` | `SMALLINT` | Збігається після виправлення F3 |
| `item_id`, `complaint_id` | `integer`, `int64` | `moderation_queue.id`, `review_complaints.id` | `BIGINT` | Збігається |
| `OrderStatus` | `enum` із 8 значень | `order_status` | `ENUM` | Збігається ([2.4.5](#245-типи-enum)) |
| `Order.version`, `OrderStatusChange.expected_version` | `integer`, `int32`, `≥ 1` | `orders.version` | `INTEGER` | Збігається |
| `OrderCreate.description` | `string`, `10…2000` | `orders.description` | `VARCHAR(2000)`, `CHECK (≥ 10)` | Збігається |
| `ReviewCreate.score` | `integer`, `1…5` | `reviews.score` | `SMALLINT`, `CHECK (1..5)` | Збігається |
| `ReviewCreate.body` | `string`, `≤ 2000`, необов'язкове | `reviews.body` | `VARCHAR(2000)`, `NULL` | Збігається |
| `ReviewStatus` | `published`, `hidden` | `review_status` | `ENUM` | Збігається |
| `ComplaintCreate.reason` | `spam`, `fake`, `abuse`, `other` | `complaint_reason` | `ENUM` | Збігається |
| `ModerationAction` | `keep`, `hide_review`, `block_author` | `moderation_action` | `ENUM` | Збігається |
| `MasterSummary.price_from` | `number`, `≤ 99999999.99`, `multipleOf 0.01` | `master_services.price_from` | `NUMERIC(10,2)` | Збігається після виправлення F5 |
| `RatingPassport.*` | `number`, `0…5` / `0…1` | `rating_snapshots.*` | `NUMERIC(4,3)` | Збігається; серіалізація в `double` |
| `Attachment.size_bytes`, `mime_type` | `≤ 10485760`; `image/jpeg`, `image/png`, `image/webp` | `order_attachments.size_bytes`, `mime_type` | `INTEGER` із CHECK; `VARCHAR(32)` із CHECK | Збігається |
| `*_at` | `string`, `format: date-time` | `created_at`, `computed_at`, … | `TIMESTAMPTZ` | Збігається |
| `OrderStatusHistoryItem.actor_role` | `UserRole` | `order_status_history.actor_role` | `user_role` | Збігається |
| `ModerationStats.*` | `integer`, `int64` | Агрегати `COUNT(*)` | `BIGINT` | Збігається; окремої таблиці немає |
| Ключ `Idempotency-Key` | `uuid`, заголовок | Зберігається в Redis із TTL | — | Не потребує стовпця БД |

### 2.7.2. Відповідність «Логіка → API/БД»

| Символ алгоритму | Сутність у БД | Присутність у API | Результат |
|---|---|---|---|
| `Review[i].score`, `.created_at` (2.6.1) | `reviews.score`, `created_at` | `Review.score`, `created_at` | Збігається |
| `Review[i].s` (2.6.1) | `review_analysis.suspicion_score` | `ModerationQueueItem.suspicion_score` | Збігається після виправлення F6 |
| `Author[i].district_id`, `.is_blocked` | `users.district_id`, `is_blocked` | `block_author` змінює `is_blocked` | Збігається |
| `D_M` | `master_districts` | `MasterSummary.district_ids` | Збігається |
| `Prof.verification_status` | `master_profiles.verification_status` | `VerificationStatus` | Збігається |
| Вихід `R`, `mean`, `R_s`, `sh`, `dec`, `B`, `P`, `n_eff` | `rating_snapshots.rating`, `mean_score`, `smoothed_rating`, `district_weight_share`, `decay_factor_mean`, `verification_bonus`, `penalty`, `review_count` | `RatingPassport` (ті самі поля) | Збігається |
| `r.status ≠ published` (2.6.2) | `reviews.status` | `Review.status` | Збігається |
| `O[j]` (2.6.2) | `review_embeddings.vector REAL[384]` | Не експонується | Внутрішнє поле |
| `n24`, `mut`, `cc`, `max_cos`, `s` | `review_analysis.burst_24h_count`, `is_mutual`, `cluster_coeff`, `max_cosine`, `suspicion_score` | Не експонуються, окрім `suspicion_score` | Збігається |
| Запис у чергу (2.6.2) | `moderation_queue.kind = suspicious_review` | `ModerationQueueItem.kind` | Збігається |
| `Batch[i].*` (2.6.3) | `outbox.attempts`, `published_at`, `processed_at`, `event_id` | Не експонуються | Внутрішні поля |
| `dead_letter`, `processed_events` | Однойменні таблиці | Не експонуються | Внутрішні таблиці |
| Події `order.status_changed`, `review.created`, `review.analyzed`, `review.moderated`, `master.verification_changed` | `outbox.event_type` | Створюються кінцевими точками `PATCH /orders/{orderId}/status`, `POST /orders/{orderId}/review`, `PUT /moderation/queue/{itemId}/resolution` | Збігається |

### 2.7.3. Єдиний словник статусів

| Термін SRS | Код в БД та API | Де використано |
|---|---|---|
| створено | `created` | SRS Додаток A, `order_status`, `OrderStatus` |
| прийнято | `accepted` | те саме |
| відхилено | `rejected` | те саме |
| скасовано | `cancelled` | те саме |
| виконується | `in_progress` | те саме |
| виконано | `completed` | те саме |
| підтверджено | `confirmed` | те саме; умова складеного FK відгуку |
| оскаржено | `disputed` | те саме |

Кожен перехід [Додатку A SRS](./srs.md#додаток-a-автомат-станів-замовлення) представлено рядком таблиці `order_transitions` (9 рядків), текстом опису `PATCH /orders/{orderId}/status` і кодами в колонці «Код» Додатку A.

### 2.7.4. Покриття функціональних вимог контрактом API

| Група вимог | Покриття | Примітка |
|---|---|---|
| [SRS-FUN-01, 03](./srs.md#srs-fun-01) | `/auth/login`, `/auth/refresh` | Критичний сценарій |
| [SRS-FUN-08…10](./srs.md#srs-fun-08) | `GET /masters`, `GET /masters/{masterId}/rating-passport` | Критичний сценарій |
| [SRS-FUN-11…16](./srs.md#srs-fun-11) | `POST /orders`, `POST /orders/{orderId}/attachments`, `GET /orders`, `GET /orders/{orderId}`, `PATCH /orders/{orderId}/status` | Критичний сценарій |
| [SRS-FUN-17…20](./srs.md#srs-fun-17) | `POST /orders/{orderId}/review`, `POST /reviews/{reviewId}/complaints` | Критичний сценарій |
| [SRS-FUN-25](./srs.md#srs-fun-25) | `GET /masters/{masterId}/rating-passport` | — |
| [SRS-FUN-31, 32, 41](./srs.md#srs-fun-31) | `GET /moderation/queue`, `PUT /moderation/queue/{itemId}/resolution`, `GET /moderation/stats` | — |
| [SRS-FUN-21…24, 26…30, 33…35](./srs.md#srs-fun-21) | Не мають зовнішнього API; реалізуються алгоритмами 2.6 та подіями `outbox` | — |
| [SRS-FUN-02, 04, 05, 06, 07, 36…40](./srs.md#srs-fun-02) | Контракт не охоплює (вхід через Telegram, профіль майстра, перевірка документів, діагностика) | Відкладено до розширення контракту в Розділі 3; схема БД ці вимоги підтримує (`users.telegram_id`, `master_services`, `verification_documents`, `photo_diagnostics`) |

### 2.7.5. Виявлені розбіжності та їх усунення

| № | Розбіжність | Рівень | Усунення | Файл |
|---|---|---|---|---|
| F1 | [SRS-FUN-41](./srs.md#srs-fun-41) (панель статистики) не мала кінцевої точки API | Високий | Додано `GET /moderation/stats`, схему `ModerationStats` | `api/openapi.yaml` |
| F2 | [SRS-FUN-11](./srs.md#srs-fun-11) (до 5 фотографій до 10 МБ) не мала кінцевої точки завантаження; `order_attachments` без відповідника в API | Високий | Додано `POST /orders/{orderId}/attachments` (multipart), відповіді 413 і 415, схему `Attachment` | `api/openapi.yaml` |
| F3 | `category_id`, `district_id`: `int32` в API, `SMALLINT` у БД (розмірність різна) | Середній | Додано `maximum: 32767` у параметри та схему `OrderCreate` | `api/openapi.yaml` |
| F4 | Статуси замовлення в SRS українською, у БД та API англійськими кодами; відповідність не задокументована | Середній | Додано колонку «Код» у Додаток A SRS та глосарій кодів | `srs.md` |
| F5 | `price_from`: `number` без меж в API, `NUMERIC(10,2)` у БД | Середній | Додано `maximum: 99999999.99`, `multipleOf: 0.01` | `api/openapi.yaml` |
| F6 | Символ `Review[i].s` в алгоритмі не мав визначення | Низький | Додано таблицю відповідності символів і сутностей ([2.6.0](#260-нотація-блок-схем)) | `2_design.md` |
| F7 | Пошук `%` (pg_trgm) повертав 0 рядків для короткого запиту за довгим описом | Середній | Правило запиту: оператор `<%` і предикат `deleted_at IS NULL` ([2.4.7](#247-план-індексування)) | `2_design.md` |
| F8 | Назви значень `document_status` та `verification_status` відрізнялися від термінів SRS («схвалено», «підтверджено») | Низький | Додано колонку «Термін SRS» у [2.4.5](#245-типи-enum) | `2_design.md` |

Після виправлень повторна перевірка за таблицями 2.7.1…2.7.4 розбіжностей не виявила; `openapi.yaml` проходить `openapi-spec-validator`; `schema.sql` виконується на PostgreSQL 16.15 без помилок; Mermaid-блоки розділу проходять синтаксичну перевірку `mermaid.parse`.

### 2.7.6. Production Readiness Report

| № | Критерій | Результат |
|---|---|---|
| 1 | Типи ідентифікаторів і дат узгоджені між API та БД | Виконано |
| 2 | Усі значення `enum` API відповідають типам `ENUM` БД | Виконано |
| 3 | Кожне поле `request`/`response` критичних сценаріїв має стовпець БД або обчислюється з агрегатів | Виконано |
| 4 | Кожен символ алгоритмів 2.6 має сутність у БД | Виконано |
| 5 | Інваріанти предметної області забезпечені на рівні СУБД (відгук лише до `confirmed`, один відгук на замовлення, допустимі переходи, ліміти значень) | Виконано; перевірено 17 сценаріями ([2.4.10](#2410-перевірка-ddl)) |
| 6 | Контракт містить схему безпеки JWT, помилки 4xx/5xx, пагінацію, валідацію значень | Виконано |
| 7 | Алгоритми мають обмеження циклів (`K_max`, `N_max`, `F_max`, `J_max`), тайм-аути та обробку порожніх вхідних даних і помилок БД, Redis, моделей | Виконано |
| 8 | Трасування вимог SRS → контейнери → дані → API → алгоритми | Виконано (посилання в підрозділах 2.4…2.7) |
| 9 | Критичні блокери (Showstoppers) | Відсутні |

**Висновок.** Специфікації даних, контракту та алгоритмів узгоджені між собою за типами, переліками значень і сутностями; конфліктів інтеграції в межах критичних сценаріїв (автентифікація, каталог, замовлення, відгук, рейтинг, модерація, доставка подій) не виявлено. Артефакти готові до передачі в реалізацію (Розділ 3).

**Залишкові ризики та обмеження.**

| № | Обмеження | Дія |
|---|---|---|
| R1 | Значення параметрів `α`, `τ`, `m`, `θ`, `B_v`, `p`, `P_max` не визначено | Підбір на синтетичному датасеті в Розділі 3 ([SRS-NFR-ALG-01](./srs.md#srs-nfr-alg-01)) |
| R2 | Контракт не охоплює вимоги, перелічені в останньому рядку 2.7.4 | Розширення `openapi.yaml` у Розділі 3 |
| R3 | Продуктивність індексів і SLA за [SRS-NFR-PERF](./srs.md#srs-nfr-perf-01) не виміряно | Навантажувальне тестування в Розділі 3 |
| R4 | Блок-схеми перевірено на синтаксис Mermaid; відображення перевіряється у GitHub Preview | Візуальна перевірка перед захистом |
