<div align="center">

  <img src="https://raw.githubusercontent.com/hlepnik/obhodfot/main/app_icon.png" width="100" height="100" alt="obhodfot">

  <h1>obhodfot</h1>

  <p><strong>Локальная обработка сетевого трафика. Без VPN и удалённых серверов.</strong></p>

  <br>

  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011-2563EB?style=flat-square&logo=windows&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/Flutter-Interface-087EA4?style=flat-square&logo=flutter&logoColor=white" alt="Flutter">
  <img src="https://img.shields.io/badge/Go-Core-00ADD8?style=flat-square&logo=go&logoColor=white" alt="Go">
  <img src="https://img.shields.io/badge/DPI-Local%20Engine-7952B3?style=flat-square&logo=cloudflare&logoColor=white" alt="DPI">
  <img src="https://img.shields.io/badge/License-MIT-16865A?style=flat-square&logo=opensourceinitiative&logoColor=white" alt="MIT">

  <br><br>

  <a href="https://github.com/hlepnik/obhodfot/releases">
    <img src="https://img.shields.io/badge/DOWNLOAD-RELEASES-242424?style=for-the-badge&logo=github&logoColor=white" alt="Releases">
  </a>

  <br><br>

  <a href="#features">Возможности</a>
  &nbsp;·&nbsp;
  <a href="#how-it-works">Принцип работы</a>
  &nbsp;·&nbsp;
  <a href="#architecture">Архитектура</a>
  &nbsp;·&nbsp;
  <a href="#installation">Установка</a>
  &nbsp;·&nbsp;
  <a href="#license">Лицензия</a>

</div>

---

<div align="center">

  <img src="https://img.shields.io/badge/⚠-ACTIVE%20DEVELOPMENT-D92D20?style=flat-square" alt="Active Development">

</div>

> **ВНИМАНИЕ: ПРОЕКТ НАХОДИТСЯ В АКТИВНОЙ РАЗРАБОТКЕ.**
>
> Приложение пока не является стабильным релизом. Возможны ошибки, нестабильная работа, неполная реализация функций и несовместимость с отдельными конфигурациями Windows и сетевого оборудования.
>
> Работа отдельных стратегий и функций не гарантируется. В некоторых случаях возможны временные перебои с сетевым подключением.
>
> Используйте тестовые версии на собственный риск. Перед использованием рекомендуется предусмотреть возможность восстановления стандартных сетевых настроек.
>
> Интерфейс, функциональность и архитектура проекта могут изменяться без предварительного уведомления.

---

<a id="about"></a>

## О проекте

**obhodfot** — самостоятельное десктоп-приложение для Windows с собственным локальным сетевым движком, предназначенное для обработки трафика и работы с ограничениями DPI (Deep Packet Inspection).

Проект объединяет минималистичный интерфейс на **Flutter** и собственное сетевое ядро на **Go**.

В отличие от традиционных VPN, obhodfot не требует перенаправления интернет-соединения через удалённые серверы. Обработка выполняется непосредственно на компьютере пользователя.

### Основная идея

Локальная обработка сетевых пакетов без необходимости менять исходный маршрут интернет-соединения.

---

<a id="how-it-works"></a>

## Как это работает

Работа приложения основана на трёх основных этапах.

**01 — Перехват**

Сетевое ядро получает доступ к выбранным TCP- и UDP-пакетам через низкоуровневый механизм обработки сетевого трафика Windows.

**02 — Обработка**

К выбранным соединениям применяются алгоритмы модификации и фрагментации пакетов. Это позволяет изменять представление трафика для систем DPI-фильтрации.

**03 — Передача**

Обработанные пакеты продолжают движение по исходному сетевому маршруту. Соединения, которым не требуется специальная обработка, проходят напрямую.

### Маршрутизация трафика

```text
                       YOUR PC
                          |
                          v
                 +------------------+
                 |                  |
                 |     obhodfot     |
                 |                  |
                 |   FLUTTER + GO   |
                 |   LOCAL ENGINE   |
                 |                  |
                 +------------------+
                          |
                +---------+---------+
                |                   |
                v                   v
         +-------------+     +-------------+
         |    GAMES    |     |  RESOURCES  |
         |             |     |             |
         +-------------+     +-------------+
                |                   |
                v                   v
          DIRECT ROUTE       LOCAL PROCESSING
                |                   |
                +---------+---------+
                          |
                          v
                       INTERNET
```

Отсутствие промежуточного VPN-сервера позволяет избежать задержек, связанных с дополнительной маршрутизацией через него.

Фактические показатели скорости и задержки зависят от провайдера, состояния сети, сервера назначения и конфигурации приложения.

---

<a id="comparison"></a>

## obhodfot vs VPN

| Характеристика | obhodfot | Обычный VPN |
|:---|:---|:---|
| Удалённый сервер | Не требуется | Обычно требуется |
| Дополнительный маршрут | Нет | Обычно есть |
| Зависимость от нагрузки сервера | Нет | Да |
| Настройка отдельных приложений | Профили и правила | Зависит от клиента |
| Локальная обработка | Да | Обычно нет |

---

<a id="features"></a>

## Возможности

### Управление

- **One-click запуск** — управление сетевым движком одним нажатием.
- **Auto Strategy** — автоматический подбор подходящих параметров обработки.
- **System Tray** — управление приложением непосредственно из системного трея.

### Персонализация

- **Game Profiles** — индивидуальные профили для приложений `.exe` и сетевых портов.
- **Custom Scripts** — поддержка пользовательских `.bat`-файлов и конфигураций.
- **Rules Editor** — встроенный редактор правил и параметров обработки.
- **DNS over HTTPS** — поддержка защищённых DNS-запросов.

---

<a id="interface"></a>

## Интерфейс

<div align="center">

  <sub>Скриншот главного окна будет добавлен после публикации соответствующего изображения.</sub>

</div>

---

<a id="architecture"></a>

## Архитектура

Проект использует разделение пользовательского интерфейса и системной логики.

| Компонент | Технология | Назначение |
|:---|:---|:---|
| Frontend | Flutter / Dart | Пользовательский интерфейс |
| Core | Go | Собственный сетевой движок |
| Orchestrator | Go | Управление процессами и конфигурациями |
| Platform | Windows API | Взаимодействие с Windows |

### Технологический стек

<div align="center">

  <img src="https://img.shields.io/badge/Flutter-087EA4?style=flat-square&logo=flutter&logoColor=white" alt="Flutter">
  <img src="https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart&logoColor=white" alt="Dart">
  <img src="https://img.shields.io/badge/Go-00ADD8?style=flat-square&logo=go&logoColor=white" alt="Go">
  <img src="https://img.shields.io/badge/Windows-2563EB?style=flat-square&logo=windows&logoColor=white" alt="Windows">

</div>

---

<a id="installation"></a>

## Установка

Готовые сборки будут публиковаться в официальном разделе Releases.

<div align="center">

  <a href="https://github.com/hlepnik/obhodfot/releases">
    <img src="https://img.shields.io/badge/OPEN-RELEASES-242424?style=for-the-badge&logo=github&logoColor=white" alt="Open Releases">
  </a>

  <br><br>

  <sub>Если опубликованных версий пока нет, следите за обновлениями проекта.</sub>

</div>

После публикации релиза:

1. Откройте раздел Releases.
2. Выберите последнюю доступную версию.
3. Скачайте архив для Windows.
4. Распакуйте файлы.
5. Запустите `obhodfot.exe`.

Для работы системных компонентов могут потребоваться права администратора.

---

<a id="build"></a>

## Сборка из исходников

**Исходный код Frontend и Core пока не представлен в публичном составе репозитория.** Поэтому самостоятельная сборка текущей опубликованной версии пока недоступна.

После публикации исходников здесь появятся инструкции по установке зависимостей, настройке окружения и сборке приложения.

### Планируемое окружение

- Windows 10 / 11 (64-bit).
- Flutter SDK.
- Go.
- Git.
- Visual Studio с компонентом Desktop development with C++.

---

<a id="license"></a>

## Лицензия

**MIT License**

obhodfot распространяется на условиях лицензии MIT.

Разрешается использовать, копировать, изменять и распространять программное обеспечение при соблюдении условий лицензии.

Полный текст доступен в файле [LICENSE](LICENSE).

---

<a id="disclaimer"></a>

## Отказ от ответственности

Программное обеспечение предоставляется «как есть», без каких-либо гарантий.

Автор не гарантирует совместимость со всеми конфигурациями оборудования, сетей, операционных систем и методами фильтрации.

Пользователь самостоятельно несёт ответственность за использование программы и соблюдение применимого законодательства и правил используемых сетевых сервисов.

Автор не несёт ответственности за возможные последствия использования программного обеспечения, включая перебои сетевого подключения и некорректную работу системы.

---

<div align="center">

  <img src="https://raw.githubusercontent.com/hlepnik/obhodfot/main/obhodfot_cover.png" width="100%" alt="obhodfot cover">

  <br><br>

  <h2>obhodfot</h2>

  **Local processing. Direct connection.**

  <br>

  <a href="https://github.com/hlepnik/obhodfot">GitHub Repository</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/hlepnik/obhodfot/releases">Releases</a>

  <br><br>

  <sub>Designed for Windows. Built with Flutter and Go.</sub>

</div>
