<div align="center" style="padding: 32px 24px; border-radius: 28px; background: linear-gradient(135deg, rgba(99,102,241,.22), rgba(14,165,233,.12)); border: 1px solid rgba(255,255,255,.18); box-shadow: 0 18px 60px rgba(15,23,42,.18); backdrop-filter: blur(18px);">

  <div style="display:inline-block; padding:14px; border-radius:24px; background:rgba(255,255,255,.12); border:1px solid rgba(255,255,255,.28); box-shadow:0 12px 35px rgba(15,23,42,.18); backdrop-filter:blur(20px);">
    <img src="https://img.shields.io/badge/davinci-UEFI-7c3aed?logo=xiaomi&amp;style=for-the-badge&amp;labelColor=111827" alt="davinci UEFI logo" width="380" style="border-radius:16px;" />
  </div>

  <h1>📱 davinci <span style="color:#7c3aed;">UEFI</span></h1>
  <h3>EDK2 <b>×</b> rEFInd <b>×</b> SM7150</h3>
  <p><em>Experimental UEFI firmware &amp; boot menu for Xiaomi Mi 9T / Redmi K20</em></p>

</div>

<p align="center">
  <img src="https://img.shields.io/badge/status-experimental-f59e0b?style=flat-square" alt="Experimental" />
  <img src="https://github.com/flinchiks6/davinci-uefi/actions/workflows/build-refind.yml/badge.svg" alt="GitHub Actions" />
  <img src="https://img.shields.io/badge/AArch64-64--bit-2563eb?style=flat-square" alt="AArch64" />
  <img src="https://img.shields.io/badge/Linux-target-165036?logo=linux&amp;style=flat-square" alt="Linux target" />
  <img src="https://img.shields.io/badge/Android-future-3DDC84?logo=android&amp;style=flat-square" alt="Android future" />
</p>

## 💠 О проекте

**davinci-uefi** — экспериментальный порт **EDK2 + rEFInd** для
**Xiaomi Mi 9T / Redmi K20** (`davinci`, Snapdragon 730 / SM7150).

Цель — безопасно собрать UEFI для телефона и добавить меню выбора
**Linux + Android**. Windows on ARM остаётся поздней целью.

> **Статус: experimental.** Это не готовая прошивка и не гарантированный
> мультибут. Сначала нужно собрать EDK2 для davinci и проверить его через
> `fastboot boot` в RAM.

## 🧩 Что внутри

| Слой | Инструмент | Статус |
|---|---|---|
| 🧠 Firmware | EDK2 для SM7150 | Следующий этап |
| 📟 Boot menu | rEFInd 0.14.2 / AA64 | CI-сборка работает |
| 💿 ESP | ZIP + FAT32 image | Артефакты в Actions |
| 🐧 Linux | AArch64 EFI stub + device tree | Цель |
| 🤖 Android | Vendor boot chain / UEFI shim | Отдельный этап |
| 🪟 Windows on ARM | WoA + device drivers | Stretch goal |

## 🚀 Текущий CI-эксперимент

GitHub Actions собирает **rEFInd 0.14.2 для AArch64** из pinned-исходников
rEFInd и GNU-EFI 3.0.18 и формирует:

- `refind_aa64.efi` — UEFI application;
- `refind-davinci-esp.zip` — готовое дерево ESP;
- `esp.img` — FAT32-образ для проверки;
- `SHA256SUMS` — контрольные суммы.

Artifact: **`refind-davinci-aa64`**. Извлекайте ZIP в корень ESP:
внутри уже есть каталог `EFI`, отдельный `esp/` не нужен.

[Workflow](.github/workflows/build-refind.yml) ·
[Actions](https://github.com/flinchiks6/davinci-uefi/actions) ·
[Подробный план](PLAN.md)

### Меню и кнопка Power

Патч `patches/refind-davinci-theme-and-power.patch` применяется к pinned-
исходникам rEFInd при каждой CI-сборке. Он переводит vendor scan code Power
(`EFI_SCAN_SUSPEND`, `0x0102`) в Enter и добавляет встроенные процедурные
иконы, мягкое выделение и градиентный фон. Графика не требует каталога
`icons` на ESP или во firmware volume; при отсутствии GOP/UGA остаётся
текстовый fallback. В графическом главном меню кнопки громкости также
переключают пункты линейно. Проверка на телефоне ещё не выполнена.

## 🗺️ Дорожная карта

1. **Recon** — устройство, SoC, существующие порты и ограничения.
2. **EDK2** — собрать firmware для davinci.
3. **Fastboot test** — загрузить UEFI в RAM без записи в storage.
4. **Display + touch** — проверить вывод и ввод.
5. **rEFInd** — проверить `.efi` на устройстве и настроить boot option.
6. **Optional install** — постоянная установка или интеграция с `edk2-msm`.

## ⚠️ Безопасность

Не записывайте UEFI в постоянную прошивку на первом этапе. Используйте
разблокированный bootloader и `fastboot boot`: после перезагрузки телефон
вернётся к Android. Сделайте резервную копию данных перед любыми изменениями
storage.

`CI не меняет BootOrder`. `default_selection` пока закомментирован, пока не
появится реальный device-specific Linux entry.
