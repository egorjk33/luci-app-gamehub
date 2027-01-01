# Game Hub 1.3.3

## Что изменилось
* Фоновый GT начинает с прямого подключения. После сбоя повторяй подключение в CS2 вручную. На следующих попытках Game Hub переключается между GT1, GT2, GT3 и GT4. Успешное прямое подключение остаётся прямым.
* Chrome Bridge 1.2 позволяет сменить страну в режиме «Роутер» через открытую авторизованную вкладку LuCI. Страна общая для VPN-сети и подключённых к ней профилей Chrome. Включать прокси можно отдельно в каждом профиле.
* В исходники включены модули Premium, прокси для роутера, расширение и инструкции по сборке.

## Установка
Перед обновлением выйди из матча и останови GT. Сохрани резервную копию настроек. Запрет можно оставить включённым.

| Сценарий | Скачать | Инструкция |
| --- | --- | --- |
| Чистая установка и обновление панели | [Portable](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/OpenWrt-GameHub-1.3.3-Portable.ps1) | [OpenWrt и откат](https://github.com/egorjk33/luci-app-gamehub/blob/v1.3.3/docs/install.md) |
| Обновление с 1.3.2 при установленных Premium и ghchrome, с автозапуском GT | [Update](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-1.3.3-Update.ps1) | [Windows](https://github.com/egorjk33/luci-app-gamehub/blob/v1.3.3/addons/desktop-update/README.md) |
| Управление выделенной VPN-сетью | [Premium](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-Premium-1.2.ps1) | [Требования](https://github.com/egorjk33/luci-app-gamehub/blob/v1.3.3/addons/wifi-vpn/README.md) |
| Прокси и расширение | [Bridge](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-Bridge.ps1) | [Режимы работы](https://github.com/egorjk33/luci-app-gamehub/blob/v1.3.3/addons/chrome-premium/README.md) |
| Только расширение | [Bridge ZIP](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-Bridge.zip) | [Профили Chrome](https://github.com/egorjk33/luci-app-gamehub/blob/v1.3.3/addons/chrome-premium/README.md) |
| Прежний вариант для прокси роутера | [Chrome](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-Chrome.ps1) | [Описание](https://github.com/egorjk33/luci-app-gamehub/blob/v1.3.3/addons/chrome-vpn/README.md) |
| Исходники, документация, тесты и Portable | [Комплект ZIP](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/GameHub-1.3.3-Portable.zip) | [Сборка](https://github.com/egorjk33/luci-app-gamehub/blob/v1.3.3/docs/development.md) |

[Контрольные суммы SHA-256](https://github.com/egorjk33/luci-app-gamehub/raw/refs/heads/downloads/v1.3.3/SHA256SUMS) · [Стабильная 1.3.1](https://github.com/egorjk33/luci-app-gamehub/releases/tag/v1.3.1)

Предварительная версия. Проверена в лабораторном окружении. Перед использованием в матче проверь профиль на своём роутере и тестовом сервере.
