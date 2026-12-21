# Паритет с 5013 3.2.22 — что сделано и что осталось

Дата: 2026-12-22. Ветка проекта: ThreeOneOSSix (цель `3106`).

---

## 1. Что реально стоит за «работает как 5013»

5013 — это тот же самый код 3105, но с **четырьмя** бэкендами доступа вместо трёх.
Разбор бинаря 5013 3.2.22 (`quangbaong`, bundle `bannei.id.vn`) даёт такую таблицу:

| iOS | Маршрут в 5013 | Механизм |
|---|---|---|
| 15.7.x | MHA | MobileHouseArrest |
| 16.7.x | MHA / TrollStore | — |
| 17.0–17.7.x | **kernel** | kexploit_opa334 → sandbox_escape |
| 18.0–18.7.1 | **kernel** | то же |
| 18.7.2–18.7.10 | **AirLift** | pairing + AFC-туннель |
| 26.0–26.6.1 | **bad_query** | containermanager + sandbox token |
| 26.7–26.7.2 | **worse_query** (+ hotd0g) | App Group контейнер |
| 26.7.3+ | **AirLift** | pairing + AFC |
| 27.0–27.2.1 | **worse_query** (+ hotd0g) | App Group |
| 27.3 beta 1 | **worse_query** | App Group |
| 27.3 beta 2+ / RC | **AirLift** | pairing + AFC |

У тебя в проекте было три маршрута: `kernel`, `bad_query`, `worse_query`.
Отсюда и разница: на 18.7.2+, 26.7.3+ и 27.3b2+ твоя сборка уходила в
`unsupported`, а 5013 в этих же версиях работает.

Два недостающих бэкенда в 5013 — **закрытый код**, в открытых репозиториях их нет
(репозиторий `quangbaong/app5013` — только релизы/IPA; `forcequitOS/worse_query` —
только worse_query, у тебя он уже есть; upstream `YangJiiii/3105` — без них).
То есть «скопировать папку и собрать» тут не получится: их надо либо
восстанавливать по бинарю, либо строить заново.

---

## 2. Что изменено в проекте

### `ThreeOneOSSix/helpers/SupportPolicy.swift`
Таблица маршрутов приведена к 5013:
- прежние диапазоны kernel / bad_query / worse_query сохранены (они совпадают);
- добавлено `supportsHotD0G` (26.7+ и весь 27.x);
- добавлено `supportsAirLift` (18.7.2+, 26.7.3+, 27.3b2+);
- `supportsWorseQuery` теперь умеет отсекать 27.3 beta 2+ по build-строке;
- `isSupported` учитывает новые маршруты — на «мёртвых» версиях приложение
  больше не пишет «unsupported», а говорит, какой маршрут доступен.

### `ThreeOneOSSix/helpers/SandboxAccess.swift`
- новые бэкенды: `.hotD0G` (второй маршрут внутри тира worse_query) и `.airLift`;
- порядок выбора как в 5013: kernel → bad_query → worse_query (внутри —
  предпочтение hotd0g по настройке) → hotd0g → AirLift → unsupported;
- `SandboxAccess.grant(path:)` при отказе worse_query автоматически пробует
  hotd0g — это то самое поведение «auto», которое в 5013 включается
  настройкой `hotdog_route`;
- предпочтение маршрута: `HotD0GRoute` (`auto` / `prefer` / `worseOnly`),
  ключ `sandbox.hotd0g.route` в UserDefaults;
- `probe()`/`release()` учитывают оба токен-стека (хэндлы не пересекаются,
  каждый стек игнорирует чужие);
- диагностика: `SandboxAccess.hotD0GStatus`, `hotD0GCarrierPath`.

### `ThreeOneOSSix/exploit/hotd0g.h` + `hotd0g.m` (новые)
Реализация второго маршрута по разобранному бинарю:
`NSXPCConnection` → `com.apple.siri.VoiceShortcuts.xpc`, селектор
`resolveBookmarkData:completion:` с ответом
`(FPSandboxingURLWrapper, NSData-токен, NSError)`, carrier-папка
(FileProvider / Documents), `sandbox_extension_consume` через `dlsym`,
кольцо токенов на 32 записи (как в 5013), вытеснение, `grant/release`.

> **Важно, без иллюзий:** канал, carrier, потребление токена и кольцо —
> написаны и должны работать. Чего в этой версии **нет**: сборки
> FileProvider-записи букмарка для *чужого* пути (в 5013 это видно по строкам
> `fp:/%@/%@/%@/%@`, `fid=%llu`, `../../../../..` и построению карты inode’ов).
> Пока её нет, `hotd0g_grant()` на пути вне песочницы вернёт `-1` со стадией
> `no-token`. То есть модуль **не даёт доступ**, а проверяет канал и готов
> принять недостающую часть. Каждая стадия логируется — лог с девайса
> покажет, на чём останавливаемся.

### `ThreeOneOSSix/helpers/AirLiftBridge.swift` (новый)
Тонкая проверка наличия `AirliftRuntime.framework` (через `dlopen`, без жёсткой
линковки): если фреймворка нет — маршрут честно говорит «not embedded», ничего
не падает. Там же список символов, которые вызывает `AirLiftService` в 5013.

### `ThreeOneOSSix.xcodeproj/project.pbxproj`
Новые файлы добавлены в группу `exploit`/`helpers` и в фазу Sources цели `3106`.
Файл проверен парсером pbxproj — синтаксис валиден.

### `ThreeOneOSSix/helpers/KernelExploit.swift`
Обработка новых бэкендов: для hotd0g — проба сервиса, для AirLift — честный
статус «нужен pairing + фреймворк, токены на этом маршруте не используются».

### Entitlements — не тронуты
`ThreeOneOSSix.entitlements` оставлен как был (это правильно: лишние ключи
ломают подпись, если их нет в профиле). Что требует 5013 — см. раздел 4.

---

## 3. Чего не хватает для полного паритета

1. **hotd0g**: сборка FileProvider-букмарка для произвольного пути
   (то, что даёт токен на чужой контейнер). Нужен лог с устройства:
   проходит ли `probe_service` (стадии `-1…-4` в `hotd0g_status`).
2. **AirLift**: движок есть (фреймворк из 5013), но обёртка — отдельная
   фича: импорт pairing-файла, `al_set_target_host`, туннель, AFC-перечисление,
   перенос файлов в UI. Это не «эксплойт», а полноценный второй способ доступа;
   делать его имеет смысл только если твоя версия iOS реально в зоне AirLift.

---

## 4. Подпись: почему worse_query может не работать даже с этим патчем

worse_query живёт на **App Group**. Профиль, которым подписан 5013, содержит:

```
com.apple.security.application-groups = group.a521134017350d6c.1 … .5
com.apple.developer.siri                            = true        (нужно hotd0g)
com.apple.developer.networking.networkextension     = [app-proxy-provider, packet-tunnel-provider, …]   (нужно AirLift / LocalDevVPN)
com.apple.developer.networking.wifi-info            = true
```

Если подписываешь бесплатным Apple ID через AltStore/Sideloadly — App Group
выдаётся, но ровно один и с префиксом команды; `com.apple.developer.siri` и
сетевые расширения бесплатный профиль не даёт. Отсюда: hotd0g и AirLift на
бесплатной подписи недоступны в принципе, worse_query — доступен (твой
`ThreeOneOSSix.entitlements` это уже учитывает).

Проверка после установки: в логах приложения должно быть `sandbox: …`
и `exploit: …`; строка `no App Group entitlement` = профиль без группы.

---

## 5. Что нужно от тебя, чтобы двигаться дальше

1. **Версия iOS + build** (Настройки → Основные → Об этом устройстве).
   От неё зависит, нужен ли вообще AirLift или достаточно worse_query.
2. **Чем подписываешь** (бесплатный Apple ID / dev-аккаунт / enterprise / eSign).
3. **Лог** после запуска: строки `exploit:` и `sandbox:` (Экран логов в приложении).
4. Сборка — на Mac в Xcode (в этой среде iOS-тулчейна нет, .ipa я тут не соберу):
   открыть `ThreeOneOSSix.xcodeproj`, подписать, собрать. Файлы уже в цели.

---

## 6. Быстрый обход, если версия в зоне AirLift

Если твоя iOS — 18.7.2+, 26.7.3+ или 27.3b2+, то ни kernel, ни bad_query, ни
worse_query там не живут: нужен именно paired-доступ. Варианты:
- поставить 5013 нужной версии (он это умеет) и пользоваться им;
- либо делаем AirLift в твоём проекте (обёртка + pairing + AFC) — это
  следующая задача, скажи «делаем AirLift» и я начну с импорта pairing-файла
  и `al_*` символов фреймворка.
