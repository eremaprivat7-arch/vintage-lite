# VintageLite Winter UI — тестовая ветка

База: main cbaf060 (2.2.19, build 30). Ветка ui/premium-winter. Это существующий target 3106, iOS 16.0+, не новый проект и не WebView. Production и серверные настройки не изменены. Ранее подготовленная security/server-catalog не была опубликована в main, поэтому редизайн не включает её изменения и не удаляет пакеты.

## Архитектура

- `App.swift`: композиция приложения; LicenseSession хранит ключ/device ID и делает существующие проверки; AppState управляет существующей инициализацией. Транспорт и LicenseSession сохранены побайтно. Изменены только верхняя композиция, presentation views и диагностическая строка версии.
- `ContentView.swift`: прежние environment objects, import routing и presentation modifiers; 4 вкладки. iPhone — custom safe-area bar, regular size class — существующая sidebar-композиция.
- `PatchProjectStore` / `PatchProjectLibrary` / `PatchPackageCodec`: каталог, пароли, локальные ресурсы, workspace и receipts. Не изменены.
- `PrivateContentView`: сохраняет категории, поиск, создание/импорт и выбор remote/local; новый баннер и карточки. Remote actions используют прежние calls; добавлено только представление их результатов.
- `PatchProjectsView`: DevicePatchService apply/restore, проверки, блокировка операций и подтверждение изменённых targets сохранены. Overlay отображает фактические stages/alerts; конфликт по-прежнему открывает recovery.
- `PrivateContentClient`, Worker, D1, боты, exploit/helper слой: без изменений.

## Новые файлы

| Файл | Назначение |
| --- | --- |
| views/VintageTheme.swift | Palette, Card, Button, Logo, TabBar, SnowParticleView, OperationStatusView и enum состояний |
| views/VintageScreens.swift | Splash, Banner, Home, Account, Settings |
| helpers/VintageFeedback.swift | Voice/Sound/Haptic managers и root lifecycle modifier |
| Tests/check_winter_ui.py | Guard неизменности лицензирования, регистрации компонентов и границ Home |
| tools/Build-VintageWinterPreview.ps1 | Только CI-ветка, без main/tag/release |
| docs/ui/SECURITY-AUDIT.md | Отдельный аудит и план усиления |

Дополнительно изменены App.swift, ContentView.swift, DesignSystem.swift, PrivateContentView.swift, PatchProjectsView.swift, project.pbxproj и workflow. Новые Swift-файлы добавлены в Sources target 3106. Все прежние ресурсы сохранены, включая 26 пакетов; используются имеющиеся VintageLogo и VintageSky.

## Поведение

- OLED palette #050507 / #101014 / #17171C, accent #9275FF, тонкие рамки; баннеры используют существующий аниме-ассет без добавления гор/ёлок.
- Снег: 30 мелких deterministic particles, Canvas, 24 FPS, без отдельных tasks; не перехватывает нажатия. Полностью отсутствует в фоне, при Low Power, Reduce Motion, выключенных анимациях или snow.
- Настройки AppStorage независимы от license Keychain. Голос отключается немедленно; feedback не влияет на успешность операций.
- Splash живёт только во время реального resume/check. Искусственной задержки нет; версия из Bundle.
- Home CLEANER очищает только URLCache.shared самого VintageLite. Реальные bytes — разность currentDiskUsage, без оценки памяти/кэша других приложений. Нулевой результат возможен. Apple API не возвращает ошибку очистки и не сообщает progress, поэтому показывается индикатор и измеренный результат.
- RESET GUEST: существующий bundled RESET GUEST.3105 из FPSBoost отображается в Home по packageID, бинарный пакет не изменён. Его карточка скрыта в общем каталоге. INJECT (с подтверждением) и RESTORE используют существующий PatchProjectDetailView, общую блокировку, receipts, восстановление и обратную связь. Отсутствующий или заблокированный пакет не запускается автоматически. Содержимое зашифрованного пакета и работа на устройстве требуют проверки владельцем.
- Account: серверное allowed/busy, countdown, срок, устройство/iOS/версия. «Доступ подтверждён» означает последнюю проверку лицензии, а не независимый мониторинг uptime. Ключ маскирован; полный ключ копируется только после подтверждения, local-only, на 60 сек.
- Голос: английский женский, наилучшее качество среди установленных женских голосов; fallback en-US. Качество и пол зависят от доступных голосов устройства. AVSpeechSynthesizer не требует API-сервера. Поддержаны будущие bundle-аудио vintage_voice_<cue>.m4a. Очередь не растёт, одна фраза за раз. Respect silent switch, mixWithOthers, без ducking музыки. При VoiceOver речь и звуки отключены во избежание конкуренции.
- Звуки: тихие короткие локально синтезированные PCM-chimes; никаких загрузок или приватных sound IDs. Haptics только при активном приложении.
- Update: версия текущего Bundle; серверная reply сейчас не содержит номер доступной версии, поэтому он не выдумывается.
- Ошибки: реальное существующее сообщение, @osinxff. Автоматического повторного apply нет. Конфликт и changed-target confirmation сохранены.

## Проверки в Linux

- Python check_private_release: версия, identity, существующие ресурсы/26 пакетов, licensing hooks — PASS.
- Python check_winter_ui: session/transport hash неизменён, новые Sources зарегистрированы, Home не удаляет файлы/не применяет патчи — PASS.
- Node private_content.test.mjs: серверные proofs/шифрование/replay/отзыв/admin/legacy — PASS.
- Node bonus_bot.test.mjs: legacy reseller/API/bonus/data — PASS.
- Swift syntax tree: все 8 изменённых/новых Swift-файлов без ERROR/missing nodes (это НЕ typecheck).
- OpenStep parse project.pbxproj и единственное включение каждого нового source в target — PASS.
- git diff --check — PASS; LicenseSession/transport и API-код, пакеты и assets сохранены.

## Проверки, требующие Mac/iPhone

Xcode/SwiftUI SDK в Linux нет: typecheck, линковка, полноценные native policy/package/transaction tests и визуальный layout должны пройти существующий GitHub Actions. Процесс публикует только CI artifact. workflow_dispatch теперь по умолчанию publish=false.

На iPhone проверить: SE и большой экран/Dynamic Island, Dynamic Type, Reduce Motion, Low Power, background/resume; оба типа каталога; activation/update/maintenance/error; ON/OFF и конфликт/recovery; сохранение пяти настроек; голос и музыка/беззвучный режим; ожидаемые 0 bytes для пустого HTTP-кэша.

Не публиковать production и не включать обязательное обновление до этих проверок. Версия/сборка не меняются в UI-preview; будущий релиз должен получить отдельный номер после тестирования.
