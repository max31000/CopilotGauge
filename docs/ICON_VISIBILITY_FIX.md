# Исполнительный документ: иконка CopilotGauge не видна в меню-баре

Дата диагностики: 2026-06-11. Диагностика проведена полностью, причина доказана.
Этот документ — предписание для исполнителя (Sonnet): что сделать, как проверить,
чего не делать. Причину заново НЕ исследовать — она установлена.

## TL;DR

Приложение работает корректно. Его статус-айтем создаётся и вставляется в
меню-бар, но macOS прячет его, потому что айтем попадает **под чёлку (notch)**
встроенного дисплея, а видимая часть статус-зоны справа от чёлки занята
другими иконками **на 100%, без единого свободного пункта**. Это поведение
macOS на ноутбуках с чёлкой, а не баг CopilotGauge. Правки иконки
(GaugeIcon.swift/SVGPath.swift) не при чём — проверено сборкой чистого v0.1.0,
иконки так же не было.

## Доказательства (собраны, перепроверять не нужно)

1. **Процесс жив и айтем существует.** Окно статус-айтема есть в window server:

   ```
   owner=CopilotGauge name=Item-0 layer=25 onscreen=NO bounds={X:1086, Y:0, W:34, H:43}
   ```

   `layer=25` — слой статус-айтемов; `onscreen=false` — window server его не отображает.

2. **Геометрия чёлки** (NSScreen, дисплей 2056×1329 logical, режим "More Space"):

   ```
   auxiliaryTopLeftArea:  (0, 1291, 918, 38)
   auxiliaryTopRightArea: (1138, 1291, 918, 38)
   => чёлка занимает x = 918...1138
   ```

   Айтем CopilotGauge занимает x = 1086–1120 — **целиком внутри чёлки**.

3. **Видимая статус-зона забита полностью.** Все видимые айтемы (от ChatGPT
   x=1192 до часов, заканчивающихся на x=2058 при ширине экрана 2056) уложены
   вплотную, без единого зазора. Свободное место справа от чёлки: **0 pt**.
   Крупнейший потребитель — Clocker: **182 pt** (три мировых часов).

4. **Скрыт не только CopilotGauge.** В той же «мёртвой зоне» у чёлки спрятаны
   Todoist (x=1120) и Claude (x=1152) — пользователь их тоже не видит.

5. **Не регрессия от правок кода.** Сборка чистого v0.1.0 (git stash) давала
   тот же результат: процесс жив, иконки нет.

## Причинно-следственная цепочка

- На Mac с чёлкой меню-бар жёстко разделён: меню приложения слева от чёлки,
  статус-айтемы — только справа. Пустое место слева от чёлки (после меню
  «Справка» активного приложения) для статус-айтемов **недоступно** — поэтому
  «на вид место есть», а по факту нет.
- Статус-айтемы укладываются справа налево от часов. Когда зона справа от
  чёлки кончается, очередные айтемы попадают под чёлку и macOS их просто
  не отображает (без какого-либо индикатора переполнения).
- Новый/перезапущенный айтем вставляется в **самый левый** слот ряда.
  Во время отладки CopilotGauge несколько раз перезапускали → он каждый раз
  оказывался в самом левом (скрытом) слоте. Раньше иконка была видна, потому
  что айтем занимал слот правее, а с тех пор добавились новые иконки
  (Claude desktop и др.) и были перезапуски.
- Позиция айтема НЕ персистится (домен настроек `dev.mvv42.copilotgauge`
  не существует — проверено `defaults read`): ключ
  `NSStatusItem Preferred Position Item-0` macOS записывает только когда
  пользователь сам перетаскивает иконку Cmd-драгом.

## Предписание

### Шаг 1 — код: засеять предпочтительную позицию айтема

В `Sources/CopilotGauge/App.swift` добавить `init()` в `CopilotGaugeApp`,
который один раз записывает предпочтительную позицию ДО создания
`MenuBarExtra` (значение — отступ в пунктах от правого края экрана; 400–500
попадает в видимую зону):

```swift
init() {
    // On notched MacBooks the menu bar is split by the camera housing and
    // status items that land under the notch are hidden entirely. Newly
    // launched apps are inserted at the leftmost (most hideable) slot, so
    // seed a preferred position once to land in the visible zone. A user
    // Cmd-drag overwrites this value later, which is the desired behavior.
    let key = "NSStatusItem Preferred Position Item-0"
    if UserDefaults.standard.object(forKey: key) == nil {
        UserDefaults.standard.set(450, forKey: key)
    }
}
```

Имя ключа именно `NSStatusItem Preferred Position Item-0` — `Item-0` это
autosave-имя айтема, созданного MenuBarExtra (подтверждено именем окна в
window server, см. доказательство №1).

### Шаг 2 — пересборка и запуск одного экземпляра

```bash
make test && make app
pkill -f CopilotGauge.app/Contents/MacOS/CopilotGauge; sleep 1
open ./CopilotGauge.app
```

Следить, чтобы работал ровно один экземпляр (раньше параллельно работали
копии из /Applications и из каталога проекта).

### Шаг 3 — верификация (обязательна, скриншоту не верить на глаз)

Запустить скрипт и убедиться, что у CopilotGauge `onscreen=YES`:

```bash
cat > /tmp/winlist.swift << 'EOF'
import CoreGraphics
import Foundation
guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { exit(1) }
for w in list {
    guard let layer = w[kCGWindowLayer as String] as? Int, layer == 25 else { continue }
    let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
    let onscreen = w[kCGWindowIsOnscreen as String] as? Bool ?? false
    let b = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
    print("x=\(b["X"] ?? -1) w=\(b["Width"] ?? -1) onscreen=\(onscreen) \(owner)")
}
EOF
swift /tmp/winlist.swift | sort -n -t= -k2 | grep -E "CopilotGauge|onscreen"
```

Также проверить, что домен настроек появился:
`defaults read dev.mvv42.copilotgauge`.

### Шаг 4 — честно сообщить пользователю про игру с нулевой суммой

Зона справа от чёлки переполнена ровно в ноль, поэтому вставка CopilotGauge
в видимую зону вытеснит под чёлку чью-то другую иконку (скорее всего самую
левую видимую — сейчас это ChatGPT). Это не чинится кодом. Чтобы видеть всё,
пользователю нужно освободить ~34 pt в меню-баре, например:

- Clocker занимает 182 pt — убрать один-два города в его настройках;
- либо закрыть любую неиспользуемую статус-иконку;
- после появления иконки CopilotGauge можно перетащить её Cmd-драгом в
  удобное место — позиция сохранится в defaults и переживёт перезапуски.

## Чего НЕ делать

- НЕ трогать `GaugeIcon.swift` и `SVGPath.swift` — незакоммиченные правки
  (Octicon-иконка в центре кольца) к проблеме отношения не имеют и ждут
  отдельного ревью пользователем.
- НЕ перезапускать `SystemUIServer` и НЕ переустанавливать приложение —
  бесполезно, причина не в этом.
- НЕ выходить из аккаунта / не трогать Keychain — авторизация работает.
- НЕ запускать одновременно копию из /Applications и из каталога проекта.
- После успеха обновить копию в /Applications (`make install`), иначе при
  логине поднимется старая копия без засеянной позиции (домен defaults,
  впрочем, общий — достаточно одного успешного запуска любой копии).
