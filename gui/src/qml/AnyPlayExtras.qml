// AnyPlay 180: розділ «Налаштування» — усі додаткові можливості для комп'ютера в одному місці, кожна з перемикачем.
// Один і той самий у головному вікні (вкладка «Налаштування») і в меню паузи (пункт «Налаштування», inGame: true).
// Розділи:
//   Занурення     — віддача на екрані (краї темніють від вібрації, через неї екран ніби блимає), сильна віддача,
//                   віддача від пострілів і ударів, тремор камери; один загальний перемикач вимикає все одразу.
//                   Діє лише з клавіатурою й мишею (113): геймпад вібрує сам.
//   Керування     — автоматичний транспорт, повільніша миша в прицілі, інверсія миші, меню з геймпада (Create, L3 + R3)
//   Під час гри   — спливні написи (режим, геймпад/клавіатура, порада про меню), показники в куті, підказки клавіш
//   Переклад гри  — перекладач GTA VI українською (поки окрема програма на Mac власника, див. QmlSettings::anyplayTranslator)
// Перемикачі ті самі, що були розкидані по екрану клавіш («Ще…»), меню паузи й «Зображенню»: значення спільні.
// Навігація: ↑↓ по рядках, Enter / пробіл перемикає, ← повертає на пункт меню ліворуч (navLeft).
// demo: перегляд меню паузи в панелі адміна — перемикачі змінюються лише тут, налаштувань комп'ютера не чіпають.
import QtQuick
import QtQuick.Layouts

import org.streetpea.chiaking

FocusScope {
    id: ex
    property bool inGame: false
    property bool demo: false
    property Item navLeft: null
    property real maxW: 1180
    property bool low: false                 // 196: низьке головне вікно (1280x720): щільніше, щоб без прокрутки
    property bool showKeyHints: true         // підказки клавіш у грі (180, anyplaykeyhints.h)
    readonly property Item firstControl: ex
    // 189: у меню гри фішки GTA VI (підказки клавіш, переклад) показуємо лише тоді, коли на приставці GTA VI
    // (Chiaki.cloud.gta6; поки гра невідома — за обраною грою). У головному вікні — завжди, щоб налаштувати наперед.
    // 196: перекладач стоїть лише на Mac власника, тож решті клієнтів цей розділ не показуємо
    property bool trHere: Chiaki.cloud.admin === true
    readonly property bool gtaHere: demo || !inGame || Chiaki.cloud.gta6 === true
    AnyPlayStyle { id: ap }

    implicitHeight: col.implicitHeight
    readonly property real w: Math.min(width, maxW)
    readonly property bool twoCol: !inGame && w >= 900
    // 196: три розділи поруч, коли вистачає ширини: усе на одному екрані без прокрутки
    readonly property int cols: !twoCol ? 1 : (w >= 1100 && tabModel.length === 3 ? 3 : 2)
    // 191: у меню гри (і у вузькому вікні) розділи — вкладками-блоками, щоб кожен влазив на один екран без прокрутки
    readonly property bool tabbed: inGame || !twoCol
    property int section: 0
    readonly property var tabModel: {
        const out = [];
        for (let i = 0; i < groups.length; i++)
            if (!groups[i].hidden) out.push({ id: String(i), text: groups[i].tab || groups[i].cap });
        return out;
    }
    onTabModelChanged: {   // розділ сховали (переклад поза GTA VI): на перший
        for (let i = 0; i < tabModel.length; i++) if (tabModel[i].id === String(section)) return;
        section = 0;
    }
    readonly property bool isMac: Qt.platform.os === "osx"

    // ── значення: справжні налаштування або копія для перегляду ──
    property var opts: Chiaki.settings.anyplayOptions()
    property var demoVals: ({})
    Connections {
        target: Chiaki.settings
        function onAnyplayOptionsChanged() { ex.opts = Chiaki.settings.anyplayOptions(); }
    }
    function val(name) {
        if (demo && demoVals[name] !== undefined) return demoVals[name];
        if (name === "haptic_screen") return Chiaki.settings.anyplayHapticScreen === true;
        if (name === "invert_y") return Chiaki.settings.anyplayInvertY === true;
        if (name === "show_stats") return Chiaki.cloud.showStats === true;
        if (name === "translator") return tr.running;
        return opts[name] === true;
    }
    function set(name, on) {
        if (demo) { const d = Object.assign({}, demoVals); d[name] = on; demoVals = d; return; }
        if (name === "haptic_screen") Chiaki.settings.anyplayHapticScreen = on;
        else if (name === "invert_y") Chiaki.settings.anyplayInvertY = on;
        else if (name === "show_stats") Chiaki.cloud.showStats = on;
        else if (name === "translator") tr.toggle(on);
        else Chiaki.settings.setAnyplayOption(name, on);
    }
    // «Занурення» разом: увімкнене, якщо діє хоч один ефект (сильна віддача й віддача від пострілів без самої
    // віддачі на екрані нічого не роблять)
    readonly property bool immersion: { opts; demoVals; Chiaki.settings.anyplayHapticScreen; return val("haptic_screen") || val("tremor"); }
    function setImmersion(on) {
        set("haptic_screen", on);
        set("tremor", on);
        if (on) set("kick_screen", true);
    }

    // ── перекладач: стан з програми (pid), оновлюється, поки сторінку видно ──
    QtObject {
        id: tr
        property bool available: false
        property bool running: false
        property bool waiting: false      // натиснули, чекаємо, поки він справді запуститься чи зупиниться
        property bool want: false
        property int waitTicks: 0
        property bool failed: false
        function refresh() {
            const s = Chiaki.settings.anyplayTranslator();
            available = s.available === true;
            if (available && !ex.trHere) ex.trHere = true;
            running = s.running === true;
            if (waiting && (running === want || ++waitTicks > 30)) {   // до хвилини: модель перекладу вантажиться довго
                failed = running !== want;
                waiting = false;
            }
        }
        function toggle(on) {
            if (!available) return;
            want = on; waitTicks = 0; failed = false;
            waiting = Chiaki.settings.setAnyplayTranslator(on);
            if (!waiting) failed = true;
        }
    }
    Timer { interval: 2000; repeat: true; running: ex.visible && !ex.demo; triggeredOnStart: true; onTriggered: tr.refresh() }

    // ── рядки ──
    readonly property var groups: [
        { cap: qsTr("Занурення"),
          hint: qsTr("Ефекти для гри на клавіатурі й миші. З геймпадом вони не діють: він вібрує сам."),
          rows: [
            { name: "immersion", t: qsTr("Усі ефекти занурення"), main: true,
              d: qsTr("Усі ефекти нижче разом. Вимкни, якщо екран блимає або камеру смикає.") },
            { name: "haptic_screen", t: qsTr("Віддача на екрані"),
              d: isMac ? qsTr("Краї екрана темніють, коли в грі трясе (через це екран ніби блимає), а трекпад ледь відчутно клацає.")
                       : qsTr("Краї екрана темніють, коли в грі трясе. Через це екран ніби блимає.") },
            { name: "haptic_strong", t: qsTr("Сильна віддача"), need: "haptic_screen",
              d: qsTr("Краї темніють помітніше й довше. Діє, коли ввімкнена віддача на екрані.") },
            { name: "kick_screen", t: qsTr("Віддача від пострілів і ударів"), need: "haptic_screen",
              d: qsTr("Постріл (ЛКМ) і удар із клавіатури теж дають віддачу на краю екрана, навіть якщо гра не надсилає вібрації.") },
            { name: "tremor", t: qsTr("Тремор камери"),
              d: qsTr("Сильна вібрація (вибух, удар) на мить смикає камеру в грі.") }
          ] },
        { cap: qsTr("Керування"),
          hint: "",
          rows: [
            { name: "auto_vehicle", t: qsTr("Автоматично визначати транспорт"),
              d: qsTr("Клавіші самі перемикаються на «Транспорт», коли сідаєш у машину, і назад на «Пішки».") },
            { name: "aim_slow", t: qsTr("Повільніша миша в прицілі"),
              d: qsTr("Коли пішки тримаєш приціл (ПКМ), миша рухає камеру повільніше: так легше вести ціль.") },
            { name: "invert_y", t: qsTr("Інвертувати мишу по вертикалі"),
              d: qsTr("Миша вгору: камера дивиться вниз, як у льотчиків.") },
            { name: "menu_create", t: qsTr("Меню AnyPlay кнопкою Create"),
              d: qsTr("Утримай Create на геймпаді 1 секунду. Коротке натискання йде в гру, як завжди.") },
            { name: "menu_sticks", t: qsTr("Меню AnyPlay стіками L3 і R3"),
              d: qsTr("Натисни обидва стіки й тримай 1 секунду. Якщо Create на твоєму геймпаді не працює.") }
          ] },
        { cap: qsTr("Під час гри"),
          hint: "",
          rows: [
            { name: "hud_tips", t: qsTr("Спливні підказки"),
              d: qsTr("Короткі написи вгорі й унизу: режим «Транспорт» чи «Пішки», геймпад чи клавіатура, де меню на початку гри.") },
            { name: "show_stats", t: qsTr("Показники в куті"),
              d: qsTr("Кадри за секунду, швидкість зв'язку й втрати вгорі ліворуч.") },
            { name: "key_hints", t: qsTr("Підказки клавіш у грі"), hidden: !showKeyHints || !gtaHere,
              d: qsTr("Коли гра показує кнопку геймпада (наприклад, △ або L2), поруч з'являється клавіша з твоєї розкладки. Лише коли граєш на клавіатурі й миші.") },
            { name: "pad_hints", t: qsTr("Кнопки свого геймпада"), hidden: !showKeyHints || !gtaHere,
              d: qsTr("Граєш на геймпаді Xbox чи Nintendo? У GTA VI поруч із △ буде Y, поруч із □ буде X.") },
            { name: "cinema", t: qsTr("Режим кіно"), hidden: !gtaHere,
              d: qsTr("У кіносценах GTA VI написи AnyPlay самі ховаються, а коли гра триває далі, повертаються.") }
          ] },
        { cap: qsTr("Переклад гри"), tab: qsTr("Переклад"),
          hint: "", hidden: !gtaHere || !(demo || trHere),
          rows: [
            { name: "translator", t: qsTr("Переклад гри українською"), translator: true, d: "" }
          ] }
    ]
    function translatorText() {
        if (demo) return qsTr("Українські титри й голос замість російських титрів GTA VI.");
        if (!tr.available)
            return isMac ? qsTr("Перекладач поки встановлений лише на Mac власника AnyPlay. На цьому комп'ютері його немає.")
                         : qsTr("Перекладач поки працює лише на Mac власника AnyPlay. На цьому комп'ютері його немає.");
        if (tr.waiting)
            return tr.want ? qsTr("Запускаю перекладач, це до хвилини…") : qsTr("Зупиняю перекладач…");
        if (tr.failed)
            return tr.want ? qsTr("Перекладач не запустився. Спробуй ще раз або відкрий «AnyPlay переклад» у Завантаженнях.")
                           : qsTr("Перекладач не зупинився. Спробуй ще раз.");
        return tr.running
            ? qsTr("Працює. Українські титри й голос з'являються через 7–8 секунд після російських. У грі мають бути російські субтитри.")
            : qsTr("Українські титри й голос замість російських титрів GTA VI. У грі мають бути ввімкнені російські субтитри.");
    }

    // ── навігація ↑↓ по рядках ──
    function rowsNow() {
        const out = [];
        for (let i = 0; i < groupsRep.count; i++) {
            const g = groupsRep.itemAt(i);
            if (!g || !g.visible) continue;
            for (let j = 0; j < g.rowRep.count; j++) {
                const r = g.rowRep.itemAt(j);
                if (r && r.visible && r.enabled) out.push(r);
            }
        }
        // дві колонки: порядок за колонками зверху вниз
        return out;
    }
    // вкладки-блоки: ←→ між ними, ↓ у рядки, ↑ з першого рядка — назад на вкладки
    function tabItems() {
        const out = [];
        for (let i = 0; i < tabs.children.length; i++) {
            const c = tabs.children[i];
            if (c.modelData !== undefined && c.visible) out.push(c);
        }
        return out;
    }
    function onTab() { const t = tabItems(); for (let i = 0; i < t.length; i++) if (t[i].activeFocus) return i; return -1; }
    function focusTab() {
        const t = tabItems();
        for (let i = 0; i < t.length; i++) if (t[i].modelData.id === String(section)) { t[i].forceActiveFocus(Qt.TabFocusReason); return; }
        if (t.length) t[0].forceActiveFocus(Qt.TabFocusReason);
    }
    function moveSection(d) {
        const t = tabModel;
        let i = 0;
        for (let k = 0; k < t.length; k++) if (t[k].id === String(section)) i = k;
        const j = i + d;
        if (j < 0 || j >= t.length) return false;
        section = Number(t[j].id);
        focusTab();
        return true;
    }
    function moveRow(d) {
        const f = rowsNow();
        if (tabbed && onTab() >= 0) {
            if (d > 0 && f.length) f[0].forceActiveFocus(Qt.TabFocusReason);
            return;
        }
        let i = -1;
        for (let k = 0; k < f.length; k++) if (f[k].activeFocus) { i = k; break; }
        if (i < 0) { if (tabbed) focusTab(); else if (f.length) f[0].forceActiveFocus(Qt.TabFocusReason); return; }
        if (tabbed && i + d < 0) { focusTab(); return; }
        const j = Math.max(0, Math.min(f.length - 1, i + d));
        f[j].forceActiveFocus(Qt.TabFocusReason);
    }
    Keys.onUpPressed: (e) => { moveRow(-1); e.accepted = true; }
    Keys.onDownPressed: (e) => { moveRow(1); e.accepted = true; }
    Keys.onLeftPressed: (e) => {
        if (tabbed && onTab() >= 0 && moveSection(-1)) { e.accepted = true; return; }
        if (navLeft) { navLeft.forceActiveFocus(Qt.TabFocusReason); e.accepted = true; }
    }
    Keys.onRightPressed: (e) => { e.accepted = tabbed && onTab() >= 0 && moveSection(1); }
    onActiveFocusChanged: if (activeFocus && Window.activeFocusItem === ex) moveRow(0)

    ColumnLayout {
        id: col
        width: ex.w
        spacing: ex.inGame || ex.low ? 10 : 16

        ColumnLayout {   // заголовок лише в головному вікні (у меню паузи назва — пункт ліворуч)
            visible: !ex.inGame
            Layout.fillWidth: true
            spacing: 6
            ApText { role: "h2"; text: qsTr("Налаштування") }
            ApText {
                Layout.fillWidth: true
                role: "hint"
                text: qsTr("Додаткові можливості AnyPlay для комп'ютера. Усе це є і в меню гри (клавіша `), пункт «Налаштування».")
            }
        }

        ApTabs {
            id: tabs
            visible: ex.tabbed
            compact: true
            model: ex.tabModel
            current: String(ex.section)
            onActivated: (id) => { ex.section = Number(id); ex.focusTab(); }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: ex.cols
            columnSpacing: 28
            rowSpacing: ex.inGame || ex.low ? 14 : 22
            Repeater {
                id: groupsRep
                model: ex.groups
                ColumnLayout {
                    id: grp
                    required property var modelData
                    property alias rowRep: rowRep
                    Layout.fillWidth: true
                    Layout.preferredWidth: (ex.w - 28 * (ex.cols - 1)) / ex.cols
                    Layout.alignment: Qt.AlignTop
                    required property int index
                    visible: !grp.modelData.hidden && (!ex.tabbed || grp.index === ex.section)
                    spacing: 0
                    ApText { visible: !ex.tabbed; role: "cap"; text: grp.modelData.cap; Layout.bottomMargin: grp.modelData.hint ? 2 : 6 }
                    ApText {
                        visible: grp.modelData.hint !== ""
                        Layout.fillWidth: true
                        Layout.bottomMargin: 6
                        role: "small"
                        text: grp.modelData.hint
                    }
                    Repeater {
                        id: rowRep
                        model: grp.modelData.rows
                        SwitchRow {
                            required property var modelData
                            visible: !modelData.hidden
                            Layout.fillWidth: true
                            main: modelData.main === true
                            title: modelData.t
                            sub: modelData.translator ? ex.translatorText() : modelData.d
                            enabled: modelData.translator ? (ex.demo || tr.available) && !tr.waiting
                                   : !modelData.need || ex.val(modelData.need)
                            on: { ex.opts; ex.demoVals; tr.running; Chiaki.settings.anyplayHapticScreen; Chiaki.settings.anyplayInvertY; Chiaki.cloud.showStats;
                                  return modelData.name === "immersion" ? ex.immersion
                                       : modelData.translator && tr.waiting ? tr.want : ex.val(modelData.name); }
                            onToggle: (v) => modelData.name === "immersion" ? ex.setImmersion(v) : ex.set(modelData.name, v)
                        }
                    }
                }
            }
        }
    }

    // рядок: назва й пояснення ліворуч, перемикач праворуч (усі перемикачі в одну лінію по правому краю)
    component SwitchRow: Item {
        id: r
        property string title
        property string sub
        property bool on: false
        property bool main: false
        signal toggle(bool v)
        implicitHeight: Math.max(sw.height, txt.implicitHeight) + (ex.inGame ? 20 : ex.low ? 10 : 24)
        opacity: enabled ? 1 : 0.45
        activeFocusOnTab: true
        Keys.onReturnPressed: r.toggle(!r.on)
        Keys.onEnterPressed: r.toggle(!r.on)
        Keys.onSpacePressed: r.toggle(!r.on)
        Rectangle {   // наведення й фокус
            anchors { fill: parent; topMargin: 2; bottomMargin: 2 }
            radius: ap.radiusSmall
            color: r.main ? "#1fffffff" : ap.glass
            opacity: r.main || mouse.containsMouse || r.activeFocus ? 1 : 0
            border.width: r.activeFocus ? 2 : 0
            border.color: ap.cyan
            Behavior on opacity { NumberAnimation { duration: ap.tHover } }
        }
        Column {
            id: txt
            anchors { left: parent.left; leftMargin: 14; right: sw.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 3
            Text {
                width: parent.width
                text: r.title
                wrapMode: Text.WordWrap
                font.family: r.main ? ap.display : ap.body
                font.weight: r.main ? Font.DemiBold : Font.Medium
                font.capitalization: r.main ? Font.AllUppercase : Font.MixedCase
                font.letterSpacing: r.main ? 1.4 : 0
                font.pixelSize: r.main ? ap.fsBody + 1 : ap.fsBody
                color: ap.ink
            }
            Text {
                visible: r.sub !== ""
                width: parent.width
                text: r.sub
                wrapMode: Text.WordWrap
                font.family: ap.body
                font.pixelSize: ap.fsSub
                color: ap.faint
            }
        }
        ApSwitch {
            id: sw
            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
            activeFocusOnTab: false
            checked: r.on
            onToggled: (v) => r.toggle(v)
        }
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: ap.hair }
        MouseArea {
            id: mouse
            anchors { fill: parent; rightMargin: sw.width + 14 }   // перемикач ловить клік сам
            hoverEnabled: true
            cursorShape: r.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: r.toggle(!r.on)
        }
    }
}
