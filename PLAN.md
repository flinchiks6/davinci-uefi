# davinci-uefi — портирование UEFI (EDK2) + rEFInd на Xiaomi Mi 9T (davinci)

> Статус: CI-эксперимент rEFInd AA64 успешен; основной порт EDK2 для davinci ещё не собран. Запись в storage телефона не выполняется.

## Важное различие
- **UEFI** здесь = порт **EDK2** (открытая реализация спецификации UEFI) под SoC телефона.
  Это «прошивка», которая даёт boot-окружение: фреймбуфер, storage (UFS), ввод, UEFI-протоколы.
- **rEFInd** — НЕ UEFI. Это UEFI-приложение (`.efi`), которое грузится *поверх* работающего UEFI
  и показывает меню выбора ОС, чейня каждый OS-лоадер.
- Задача распадается на: (1) поднять EDK2 на davinci, (2) собрать rEFInd как `.efi` и сделать его boot-опцией.

## Устройство (факты)
- Модель: Xiaomi Mi 9T / Redmi K20 (код `davinci`).
- SoC: **Snapdragon 730 = SM7150-AC**, внутреннее имя SoC «sdmmagpie».
  - 2× Cortex-A76 + 6× Cortex-A55 (ARMv8.2, без PAC), Adreno 618, 6 ГБ, UFS 2.1.
- Дисплей: своя панель (нужны DSI-тайминги/панельный драйвер).
- Тач: **Goodix GT9886/GT9889** (нужен fw из vendor-ядра).
- Boot: через `fastboot boot` Android-boot-образа + BootShim; UEFI грузится в RAM (без записи в storage — безопасно).
- BootShim base-адрес (по HakiOS): `0x9FC00000 / 0x300000`.

## Что уже есть (не изобретаем велосипед)
- **edk2-sm7150** (qaz6750, форк qualixxe): готовый порт EDK2 под SM7150, экран через `SimpleFbDxe`
  (из Lumia950XLPkg), сборка `build.sh`/`firstrun.sh`.
  - https://github.com/qaz6750/edk2-sm7150
  - https://github.com/qualixxe/edk2-sm7150
- **alt-w600d/edk-ii-uefi-mi9t-**: кто-то уже собрал «edk2 для mi9t» — лежат `davinci_UEFI.fd`,
  `BootShim.Dualboot.bin` и шаблон ZIP-инсталлятора A/B.
  - https://github.com/alt-w600d/edk-ii-uefi-mi9t-
- **HakiOS davinci / hakiOS-sm7150** (xorbidden, Pistachio-Project): детальные заметки по bring-up
  UEFI на davinci — золотая жила device-specific знаний (UFSDxe/HALIOMMUDxe/PILDxe нюансы, тач,
  отсутствие hypervisor-watchdog, USB-квирки).
  - https://github.com/Pistachio-Project/hakios-davinci
  - https://github.com/xorbidden/hakios-sm7150
- **edk2-msm**: современный «зонтичный» репозиторий (наследник Renegade Project) для Qualcomm
  (sdm845, sm8150, sm7325…). SM7150 как first-class цель — проверить. Логичный апстрим в итоге.
  - https://deepwiki.com/edk2-porting/edk2-msm

## Поддержка ОС (реальность)
- **Linux** — да, легко. postmarketOS уже поддерживает SM7150 (U-Boot-as-EFI); edk2-msm грузит
  mainline-дистрибутивы. rEFInd = меню выбора дистров. [postmarketOS SM7150](https://postmarketos.org/edge/2025/03/09/sm7150-generic-migration/)
- **Android** — да, но аккуратно. Android грузится своим boot-образом через ABL. Реалистично:
  Android на своём слоте + rEFInd чейнит его, либо UEFI-bootable Android (GKI). Мультибут Android↔Linux рабочий.
- **Windows on ARM** — теоретически да, но на SM7150 самый тяжёлый путь: нет официальной WoA-поддержки,
  GPU/периферия без драйверов. Stretch-goal, не Этап 1.

## Дорожная карта (по этапам)
- **Этап 0 — рекогносцировка (сейчас):** вычитать hakiOS-davinci notes + edk2-sm7150, зафиксировать
  факты по устройству в репо.
- **Этап 1 — окружение и сборка:** тулчейн (aarch64-gcc, nasm, iasl, uuid-dev, abootimg) → собрать
  edk2-sm7150 → `UEFI.fd` + `BootShim`. Без телефона.
- **Этап 2 — безопасный boot-тест:** `fastboot boot` собранного UEFI.fd на разблокированном davinci
  (только RAM, перезагрузка возвращает Android). Проверить фреймбуфер/меню.
- **Этап 3 — дисплей + тач:** панельные тайминги + поднять тач → меню интерактивно.
- **Этап 4 — rEFInd:** собрать как UEFI-app (`.efi`), подгрузить из образа/FAT-раздела, сделать
  дефолтной boot-опцией.
- **Этап 5 (опц.) — постоянная установка:** A/B инсталлятор (как у alt-w600d) или интеграция в edk2-msm.

## Текущий результат CI

- [x] Добавлен workflow GitHub Actions для кросс-сборки rEFInd AA64.
- [x] Добавлена сборка GNU-EFI 3.0.18 и rEFInd 0.14.2 из pinned-коммитов.
- [x] Добавлена валидация PE/COFF AA64 и EFI application.
- [x] Добавлены ESP ZIP, FAT32-образ и SHA256SUMS.
- [x] Actions run `51829928253` (commit `86a9d97`) прошёл успешно; artifact `refind-davinci-aa64` загружен в GitHub.
- [ ] Скачать artifact в GitHub UI и проверить rEFInd на davinci через `fastboot boot` после сборки EDK2.

## Открытые вопросы
- [x] Итоговая цель: Linux × Android; Windows on ARM — поздний stretch goal.
- [ ] Есть ли у пользователя davinci с разблокированным bootloader и ПК с fastboot?
- [ ] Базировать порт на edk2-sm7150 (уже SM7150) или портировать в edk2-msm (современный, но SM7150 неочевиден)?
