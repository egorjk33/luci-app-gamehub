![Game Hub · OpenWrt / LuCI](docs/assets/header.svg)

<p align="center">
  <a href="https://github.com/egorjk33/luci-app-gamehub/releases/tag/v1.3.1"><img alt="Portable 1.3.1" src="https://img.shields.io/badge/Portable-1.3.1-167d68?style=flat-square"></a>
  <a href="https://github.com/egorjk33/luci-app-gamehub/releases/tag/v1.3.2"><img alt="Preview 1.3.2" src="https://img.shields.io/badge/Preview-1.3.2-855bcb?style=flat-square"></a>
  <img alt="OpenWrt 24.10 / 25.12" src="https://img.shields.io/badge/OpenWrt-24.10%20%7C%2025.12-23689c?style=flat-square">
  <img alt="Windows PowerShell 5.1+" src="https://img.shields.io/badge/PowerShell-5.1%2B-345785?style=flat-square">
  <a href="LICENSE"><img alt="GPL-3.0-only" src="https://img.shields.io/badge/Game%20Hub-GPLv3-56637b?style=flat-square"></a>
</p>

<p align="center">
  <b>Русский</b> · <a href="README.en.md">English</a> &nbsp; / &nbsp;
  <a href="docs/install.md">Установка</a> · <a href="docs/guide.md">Настройки</a> ·
  <a href="docs/troubleshooting.md">Диагностика</a> · <a href="CHANGELOG.md">История версий</a>
</p>

**Game Hub** добавляет в LuCI одну страницу для управления подключением игрового ПК. Включи авторотацию перед входом в CS2, выбери профиль Запрета или посмотри, чем занят канал WAN. После настройки можно закрыть вкладку и PowerShell. Службы продолжат работать на роутере.

### Скачать Game Hub

| Версия | Профили для CS2 | Файлы |
| --- | --- | --- |
| [1.3.2 · предварительная](https://github.com/egorjk33/luci-app-gamehub/releases/tag/v1.3.2) | Авторотация и ручной выбор GT1–GT4 | [Установщик PS1](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.2/OpenWrt-GameHub-1.3.2-Portable.ps1) · [ZIP с исходниками](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.2/GameHub-1.3.2-Portable.zip) · [SHA-256](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.2/SHA256SUMS) |
| [1.3.1 · стабильная](https://github.com/egorjk33/luci-app-gamehub/releases/tag/v1.3.1) | GT1 | [Установщик PS1](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.1/OpenWrt-GameHub-1.3.1-Portable.ps1) · [Все файлы](https://github.com/egorjk33/luci-app-gamehub/tree/downloads/v1.3.1) |

В 1.3.2 ты повторяешь `connect` в игре, а роутер подбирает профиль для каждого нового потока. [Как работает ротация](docs/guide.md) · [Обновление с 1.3.1 и откат](docs/install.md#обновление-с-131-и-откат)

[![Панель Game Hub с автоматическим определением сервера, графиком WAN и выбором стратегии](docs/assets/dashboard.png)](docs/assets/overview.png)

*Интерфейс с демонстрационными данными. Нажми на изображение, чтобы увидеть всю страницу.*

## Что умеет панель

| Раздел | Возможности |
| --- | --- |
| **CS2 / FACEIT** | Роутер выбирает GT1–GT4 при повторных подключениях. Можно вручную указать IPv4 и порт сервера из лобби. |
| **Запрет** | Один переключатель, базовый профиль и 24 адаптированные стратегии Flowseal. |
| **Game Filter и IPSet** | Отдельные диапазоны TCP и UDP, готовые или свои списки IPv4, исключения и дополнительные домены. |
| **Мониторинг** | Приём и отдача WAN за последнюю минуту по всей сети, интерфейсы, время работы, свободная память и место на диске. |
| **Обновления** | Проверка по расписанию, ручная установка и возврат к исходным версиям компонентов. |

## Первая установка 1.3.2

Нужны официальный **OpenWrt 24.10.x или 25.12.x**, firewall4, SSH-доступ root из домашней сети и Windows с PowerShell 5.1+ и OpenSSH. Роутер должен иметь доступ к GitHub и репозиториям своей прошивки. Флешка необязательна.

> [!IMPORTANT]
> Перед установкой сохрани резервную копию OpenWrt. Скрипт ставит системные зависимости и добавляет еженедельное задание cron. Для работы GT роутер скачивает проприетарный [Tachyon Core на условиях автора](https://github.com/Dushnilin/tachyon-core/blob/v0.7.7/LICENSE). Ознакомься с ними до установки.

1. Скопируй PS1 в «Загрузки» на **игровом ПК**. Если браузер показывает текст, нажми Ctrl+S и сохрани файл с расширением .ps1 без .txt. [Сверь SHA-256](docs/install.md#проверка-файла) с контрольной суммой сборки.
2. Выполни команду в PowerShell. Если адрес роутера другой, замени `192.168.1.1`. Для предварительной проверки добавь в конец `-Action Check`.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\Downloads\OpenWrt-GameHub-1.3.2-Portable.ps1" -Router 192.168.1.1
```

3. Дождись `HUB-OK-install`. Открой **LuCI → Службы → Game Hub** и проверь адрес игрового ПК. Для первого теста выбери «Авто», включи авторотацию и затем подключись к серверу.

По умолчанию роутер определяет ПК по SSH-соединению. Закрепи его IPv4 в DHCP. При установке и после каждой перезагрузки GT и Запрет выключены. Выбранные настройки сохраняются.

## Где проверено

| Среда | Что проверили |
| --- | --- |
| OpenWrt 24.10.8 и 25.12.7 · x86-64 · QEMU | Установка с подготовленными зависимостями и локальными архивами, запуск и остановка служб, повторная установка, смена ПК, удаление. |
| MIPSel · эмуляция | Проверка конфигураций обоими ядрами. |
| Chromium · тестовый API | Выбор стратегии, Game Filter, IPSet, расписание и адаптивная вёрстка. |

Подбор архивов предусмотрен для восьми семейств процессоров. [Требования к памяти и список платформ](docs/install.md#требования). Переносимая сборка пока не проверена на физических роутерах. Подключение к конкретному игровому серверу и снижение пинга не гарантируются.

## Документация

- [Установка, USB, смена ПК и удаление](docs/install.md)
- [GT1–GT4, Запрет, Game Filter, IPSet и обновления](docs/guide.md)
- [Что проверить при ошибке](docs/troubleshooting.md)
- [Архитектура и сборка из исходников](docs/development.md)
- [Как предложить изменение](CONTRIBUTING.md) · [Безопасность](SECURITY.md) · [Сторонние компоненты](THIRD_PARTY.md)

## Авторы и лицензия

Проект [egorjk33](https://github.com/egorjk33). В разработке, тестировании и подготовке документации использовался OpenAI Codex. Благодарность [bol-van](https://github.com/bol-van/zapret2), [Flowseal](https://github.com/Flowseal/zapret-discord-youtube) и [Dushnilin](https://github.com/Dushnilin/tachyon-core) за их проекты.

Код Game Hub распространяется по [GNU GPL версии 3](LICENSE) (`GPL-3.0-only`). Для материалов Flowseal и загружаемых компонентов действуют [отдельные условия](THIRD_PARTY.md). Game Hub — независимый проект, не связанный с Valve, FACEIT или командой OpenWrt. Делал под себя, изначальной целью было включение в OpenWRT "старого интернета" и возможность установки всего перечисленного на openwrt в один клик. В итоге, рабочий фейсит, дискорд, ютуб, установка в один клик. Буду обновлять так же под себя, возможно кому-то будет полезно. 


