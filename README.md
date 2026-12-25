# davinci-uefi

Экспериментальный порт UEFI (EDK2) и rEFInd для **Xiaomi Mi 9T / Redmi K20
(codename `davinci`, Snapdragon 730 / SM7150)**.

## Текущий этап

GitHub Actions собирает **rEFInd 0.14.2 для AArch64 (AA64)** и формирует:

- `refind_aa64.efi` — сам UEFI-приложение;
- `refind-davinci-esp.zip` — дерево `EFI/BOOT/BOOTAA64.EFI`,
  `EFI/refind/refind_aa64.efi`, иконки и `refind.conf`;
- `esp.img` — FAT32-образ ESP для проверки;
- `SHA256SUMS` — контрольные суммы артефактов.

Workflow: [.github/workflows/build-refind.yml](.github/workflows/build-refind.yml).
Сборка использует pinned-исходники rEFInd 0.14.2 и GNU-EFI 3.0.18.
Запустить вручную можно через **Actions → Build rEFInd (AArch64 / davinci) → Run workflow**.
Готовый ZIP artifact называется `refind-davinci-aa64`; извлекайте его содержимое
в корень ESP (в ZIP уже лежит каталог `EFI`, отдельный `esp/` не нужен).
Последняя подтверждённая сборка: [GitHub Actions run 51829705976](https://github.com/flinchiks6/davinci-uefi/actions/runs/51829705976).

> Важно: это ещё не готовая прошивка для телефона. rEFInd — UEFI-приложение,
> которое запускается поверх работающего EDK2/UEFI. Сначала нужно собрать и
> безопасно протестировать UEFI для davinci через `fastboot boot`.
> CI не изменяет `BootOrder` телефона. `default_selection` пока закомментирован,
> пока не добавлен реальный device-specific Linux entry.

## Цели по ОС

- **Linux** — основная цель: AArch64 kernel с EFI stub, initramfs и davinci
  device tree; rEFInd будет меню выбора и загрузчиком.
- **Android** — возможен мультибут, но Android на davinci не является UEFI
  `.efi`. Нужен отдельный device-specific UEFI shim или выбор через vendor
  bootloader. Просто добавить Android boot image в rEFInd нельзя.
- **Windows on ARM** — stretch goal; требует совместимой WoA-установки и
  драйверов для SM7150. Пока не реализовано.

## Безопасность тестирования

Не прошивайте телефон постоянной UEFI прошивкой на первом этапе. Используйте
разблокированный bootloader и `fastboot boot` в RAM: после перезагрузки телефон
вернётся к Android. Не записывайте в storage до успешного теста и резервного
копирования данных.

Подробности и дорожная карта: [PLAN.md](PLAN.md).
