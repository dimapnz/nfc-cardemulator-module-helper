# Участие в разработке

Спасибо за интерес к NFC Card Emulator Helper!

- Баги и идеи — через [Issues](https://github.com/dimapnz/nfc-cardemulator-module-helper/issues) (для GitVerse — раздел задач репозитория).
- Вопросы безопасности — см. [SECURITY.md](SECURITY.md) (тема проекта на 4PDA).
- Общение — по [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## Ветки и релизы

- `develop` — основная ветка разработки и ветка по умолчанию. Все изменения и pull request'ы идут сюда.
- `release/x.y.z` — ветки подготовки конкретного релиза (например, `release/1.0.0`). Отводятся мейнтейнером от `develop`; в них попадают только исправления этого релиза.
- `main` не используется.
- Свою ветку для изменений отводите от `develop` (например, `feature/kratkoe-nazvanie`) и открывайте PR обратно в `develop`.
- CI автоматически собирает zip-артефакт для `develop` и для всех веток `release/**`. При push в `develop` также обновляется **pre-release** с тегом `develop` (виден на странице Releases как Pre-release; это не стабильный релиз).
- Выпуск релиза: в ветке `release/x.y.z` обновить `version=` и `versionCode=` в `module.prop`, создать тег `vX.Y.Z` на коммите релизной ветки и запушить его — workflow `Release` проверит совпадение тега с `module.prop`, соберёт модуль и опубликует релиз. Если в релизную ветку вносились исправления, после выпуска перенесите их обратно в `develop`.

## Pull requests

- Отводите ветку от `develop`; один PR — одно логичное изменение. PR открывайте обратно в `develop` (в `release/x.y.z` — только согласованные с мейнтейнером исправления релиза).
- Опишите, что изменено, зачем и как проверено; приложите вывод тестов/логов (без полных UID карт и личных данных).
- Не меняйте несвязанное поведение и не переформатируйте файлы целиком.
- Сообщения установщика: по-русски для `ru*` локали, иначе всегда по-английски (`error_*` ключи в `customize.sh`).
- Shell-скрипты — POSIX `sh` с работой на Android toybox/toolbox и fallback на встроенный BusyBox; не добавляйте новых внешних зависимостей.
- Установщик `customize.sh` должен оставаться транзакционным (staging → commit/rollback) и не завершаться `exit 0`, потому что root-менеджеры подключают его через `.`.
- Не добавляйте в репозиторий APK, ключи, личные UID карт, серийные номера и локальные пути.

## Проверка перед PR

```sh
bash -n customize.sh service.sh uninstall.sh nfc_toggle/*.sh \
  META-INF/com/google/android/update-binary scripts/build_zip.sh
bash scripts/build_zip.sh
# ожидается 22 файла в dist/NFC_Card_Emulator_Helper_v<version>.zip
```

Если меняете установщик или runtime — по возможности проверьте на реальном устройстве/эмуляторе (APatch / Magisk / KernelSU, ON/OFF обеих карт, возврат MirPay, `payment_guard`, чистый `orig`/live-конфиг, нулевой CPU в простое) и опишите результаты в PR. CI workflow соберёт zip и проверит 22 записи автоматически.

## Лицензия

Отправляя изменения, вы соглашаетесь, что они распространяются под **GPL-3.0-only** (см. `LICENSE`). Встроенные бинарники BusyBox остаются неизменёнными под **GPL-2.0-only** (см. `nfc_toggle/bin/README.txt` и `COPYING.GPL-2.0`).
