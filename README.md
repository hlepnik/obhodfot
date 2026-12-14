<div align="center">

  <img src="https://raw.githubusercontent.com/hlepnik/obhodfot/main/app_icon.png" width="92" height="92" alt="obhodfot logo">

  <h1>obhodfot</h1>

  **Локальная обработка сетевого трафика. Без VPN и удалённых серверов.**

  <br>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011-161616?style=flat-square&logo=windows&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/Flutter-Frontend-161616?style=flat-square&logo=flutter&logoColor=white" alt="Flutter">
  <img src="https://img.shields.io/badge/Go-Core-161616?style=flat-square&logo=go&logoColor=white" alt="Go">
  <img src="https://img.shields.io/badge/DPI-Local%20Engine-161616?style=flat-square&logo=cloudflare&logoColor=white" alt="DPI">
  <img src="https://img.shields.io/badge/License-MIT-161616?style=flat-square&logo=opensourceinitiative&logoColor=white" alt="MIT">
</p>

</div>

<p align="center">
  <a href="https://github.com/hlepnik/obhodfot/releases">Скачать</a>
  &nbsp;·&nbsp;
  <a href="#features">Возможности</a>
  &nbsp;·&nbsp;
  <a href="#architecture">Архитектура</a>
  &nbsp;·&nbsp;
  <a href="#installation">Установка</a>
  &nbsp;·&nbsp;
  <a href="#build">Сборка</a>
</p>

---

<a id="about"></a>

## О проекте

**obhodfot** — самостоятельное приложение для Windows с собственным сетевым движком, предназначенное для локальной обработки трафика и работы с ограничениями DPI (Deep Packet Inspection).

Проект объединяет минималистичный интерфейс на Flutter и высокопроизводительное сетевое ядро на Go.

В отличие от традиционных VPN, obhodfot не требует перенаправления интернет-соединения через удалённые серверы. Обработка выполняется непосредственно на компьютере пользователя.

**Основная идея — работать с сетевыми пакетами, а не менять маршрут соединения.**

<a id="how-it-works"></a>

## Как это работает

Работа приложения состоит из трёх основных этапов.

**01. Перехват**

Сетевое ядро получает доступ к выбранным TCP- и UDP-пакетам через низкоуровневый механизм обработки сетевого трафика Windows.

**02. Локальная обработка**

К выбранным соединениям применяются алгоритмы модификации и фрагментации пакетов. Это позволяет изменять представление трафика для систем DPI-фильтрации.

**03. Передача**

Обработанные пакеты продолжают движение по исходному сетевому маршруту. Соединения, которым не требуется специальная обработка, проходят напрямую.

### Схема маршрутизации

```text
                         YOUR PC
                            |
                            v
                   +------------------+
                   |                  |
                   |     obhodfot     |
                   |                  |
                   |   Flutter + Go   |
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

Отсутствие промежуточного VPN-сервера позволяет избежать задержек, связанных с дополнительной маршрутизацией. Реальный пинг и скорость зависят от провайдера, состояния сети и конфигурации.

<a id="comparison"></a>

## obhodfot vs VPN

| Характеристика | obhodfot | Обычный VPN |
|:---|:---|:---|
| Удалённый сервер | Не требуется | Обычно требуется |
| Дополнительный маршрут | Нет | Обычно есть |
| Зависимость от нагрузки сервера | Нет | Да |
| Настройка отдельных приложений | Профили и правила | Зависит от клиента |
| Локальная обработка трафика | Да | Обычно нет |

<a id="features"></a>

## Возможности

**Управление**

- **One-click запуск** — управление движком одним нажатием.
- **Автоподбор стратегии** — подбор параметров обработки под сетевые условия.
- **System Tray** — управление приложением из системного трея.

**Настройка**

- **Game Profiles** — отдельные профили для приложений `.exe` и сетевых портов.
- **Custom Scripts** — поддержка пользовательских `.bat`-файлов и конфигураций.
- **Rules Editor** — встроенный редактор правил обработки.
- **DNS over HTTPS** — поддержка защищённых DNS-запросов.

<a id="architecture"></a>

## Архитектура

obhodfot построен на разделении пользовательского интерфейса и системной логики.

| Компонент | Технология | Назначение |
|:---|:---|:---|
| Frontend | Flutter / Dart | Пользовательский интерфейс |
| Core | Go | Собственный сетевой движок |
| Orchestrator | Go | Управление процессами |
| Platform | Windows API | Взаимодействие с Windows |

<a id="installation"></a>

## Установка

Готовые сборки будут публиковаться в официальном разделе Releases.

1. Откройте [страницу релизов](https://github.com/hlepnik/obhodfot/releases).
2. Выберите последнюю доступную версию.
3. Скачайте архив для Windows.
4. Распакуйте файлы.
5. Запустите `obhodfot.exe`.

Для работы системных сетевых компонентов могут потребоваться права администратора.

<a id="build"></a>

## Сборка из исходников

**Исходный код приложения пока не опубликован в текущем публичном составе репозитория.** Поэтому команды ниже станут применимы после публикации соответствующих каталогов.

### Требования

- Windows 10 / 11 (64-bit).
- Flutter SDK.
- Go.
- Git.
- Visual Studio с компонентом Desktop development with C++.

### Клонирование

```bash
git clone https://github.com/hlepnik/obhodfot.git
cd obhodfot
```

### Установка зависимостей Flutter

```bash
flutter pub get
```

### Запуск

```bash
flutter run -d windows
```

### Release-сборка

```bash
flutter build windows --release
```

Для полноценной работы необходимо также собрать Go-компоненты и подготовить системные ресурсы проекта.

<a id="license"></a>

## Лицензия

**MIT License**

Проект распространяется на условиях лицензии MIT.

Разрешается использовать, копировать, изменять и распространять программное обеспечение при соблюдении условий лицензии.

Полный текст доступен в файле [LICENSE](LICENSE).

<a id="disclaimer"></a>

## Отказ от ответственности

obhodfot предназначен для обеспечения стабильного доступа к сети, диагностики и тестирования сетевой инфраструктуры.

Программа предоставляется «как есть», без каких-либо гарантий. Автор не гарантирует совместимость со всеми конфигурациями оборудования, сетей и методами фильтрации.

Пользователь самостоятельно несёт ответственность за соблюдение применимого законодательства и правил используемых сетевых сервисов.

---

<div align="center">

  <img src="https://raw.githubusercontent.com/hlepnik/obhodfot/main/obhodfot_cover.png" width="100%" alt="obhodfot cover">

  <br><br>

  **obhodfot**

  *Local processing. Direct connection.*

  <br>

  <a href="https://github.com/hlepnik/obhodfot">GitHub</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/hlepnik/obhodfot/releases">Releases</a>

  <br><br>

  <sub>Designed for Windows. Built with Flutter and Go.</sub>

</div>
