// AnyPlay: як керувати самою приставкою — меню PS, вихід з гри, запуск іншої гри.
// 117: усе на одній сторінці без прокрутки (головне вікно від 1280×800, меню гри від 1280×720): компактні скляні плитки
// до трьох у ряд, назва з об'ємними клавішами праворуч, під нею коротке пояснення (той самий зміст, менше слів).
// compact (меню гри) — те саме, щільніше. Клавіші справжні (з урахуванням змін клієнта).
// 118: для GTA VI з клавіатури ще ряд: «коротко і тримай» на літерах хрестовини і що ввімкнути в налаштуваннях самої гри
// (назви пунктів у лапках такі, як їх показує приставка: меню GTA VI на ній російською).
// input4: «Завести без ключа» (V: стіки назустріч, миша шукає точку дотику) і «Комбінації з гри» (△ двічі тощо);
// «Закрити гру» і «Пауза» в одній плитці, щоб усе далі вміщалось без прокрутки (12 плиток).
// 196: у GTA VI плитки поділено на вкладки (topic), щоб кожна вміщалась без прокрутки й на 1280x720. "settings" — картка «Найкращі налаштування GTA VI»: що змінити в налаштуваннях самої гри (6 плиток із
// готовими значеннями). Поради звірені з кількома довідниками; пункти, назв яких російською ще не бачили, — англійською.
import QtQuick
import QtQuick.Layouts

import org.streetpea.chiaking

GridLayout {
    id: guide
    property bool compact: false      // у меню гри: щільніше
    property string menuKey: qsTr("клавіша ` (під Esc)")
    property string topic: "console"  // "console" — приставка, "game" — фішки керування в GTA VI (клавіатура), "settings" — налаштування GTA VI
    // вкладки над плитками (ставить сторінка) і пояснення до налаштувань
    readonly property var topicModel: [{ id: "console", text: qsTr("Приставка") }].concat(pad ? [] : [{ id: "game", text: qsTr("Керування в GTA VI") }]).concat([{ id: "settings", text: qsTr("Налаштування GTA VI") }])
    onPadChanged: if (pad && topic === "game") topic = "console"
    readonly property string settingsHint: qsTr("Відкрий у грі паузу (%1) і зайди в налаштування. Це дві хвилини, гра все запам'ятає. У дужках назви пунктів англійською: у твоїй грі вони можуть бути іншою мовою.").arg(pad ? "OPTIONS" : opt)
    columns: 1
    columnSpacing: compact ? 10 : 12
    rowSpacing: compact ? 8 : 10

    function keyOf(id, fallback) {
        const profiles = Chiaki.settings.anyplayProfiles();
        for (let i = 0; i < profiles.length; i++) {
            if (profiles[i].id !== "global")
                continue;
            const list = profiles[i].bindings;
            for (let j = 0; j < list.length; j++) {
                if (list[j].id === id) {
                    if (Qt.platform.os === "osx" && list[j].key === "Home")   // клієнт сам призначив Home: на MacBook це Fn + ←
                        return "Fn + ←";
                    return list[j].keyName || fallback;
                }
            }
        }
        return fallback;
    }
    // клавіша дії з режиму «Пішки» ("" — у цій розкладці такої дії немає)
    function footKey(id) {
        const profiles = Chiaki.settings.anyplayProfiles();
        for (let i = 0; i < profiles.length; i++) {
            if (profiles[i].id !== "foot")
                continue;
            const list = profiles[i].bindings;
            for (let j = 0; j < list.length; j++)
                if (list[j].id === id)
                    return list[j].key ? list[j].keyName : "";
        }
        return "";
    }
    // клавіша дії з режиму «Транспорт» ("" — нема)
    function vehKey(id) {
        const profiles = Chiaki.settings.anyplayProfiles();
        for (let i = 0; i < profiles.length; i++) {
            if (profiles[i].id !== "vehicle")
                continue;
            const list = profiles[i].bindings;
            for (let j = 0; j < list.length; j++)
                if (list[j].id === id)
                    return list[j].key ? list[j].keyName : "";
        }
        return "";
    }
    // ручний перемикач «пішки ↔ транспорт» (дія з "profile": "toggle"; 115: U)
    function toggleKeyName() {
        const profiles = Chiaki.settings.anyplayProfiles();
        for (let i = 0; i < profiles.length; i++) {
            if (profiles[i].id !== "global")
                continue;
            const list = profiles[i].bindings;
            for (let j = 0; j < list.length; j++)
                if (list[j].profile === "toggle")
                    return list[j].key ? list[j].keyName : "";
        }
        return "";
    }
    // 113: плавні стіки з клавіатури (клавіші зі спільних, див. anyplaystick.h)
    function globalKey(id) {
        const profiles = Chiaki.settings.anyplayProfiles();
        for (let i = 0; i < profiles.length; i++) {
            if (profiles[i].id !== "global")
                continue;
            const list = profiles[i].bindings;
            for (let j = 0; j < list.length; j++)
                if (list[j].id === id)
                    return list[j].key ? list[j].keyName : "";
        }
        return "";
    }
    readonly property string hotwireKey: globalKey("hotwire")
    readonly property string preciseKey: globalKey("precise")
    readonly property string holdKey: globalKey("hold_stick")
    readonly property string toggleKey: toggleKeyName()
    readonly property string enterKey: footKey("vehicle")
    // 115: F (△) режим не перемикає, лише дія в грі; режим міняє автоматика за курками, вручну — U
    readonly property var modeRow: toggleKey ? [{
        title: qsTr("Пішки і транспорт"),
        text: (enterKey ? qsTr("Режими «Транспорт» і «Пішки» програма вмикає сама, а %1 — лише дія △ у грі. ").arg(enterKey)
                        : qsTr("«Транспорт» чи «Пішки» програма вмикає сама. "))
            + qsTr("Програма помилилась? %1 перемикає режим, а F1, F2, F3 обирають потрібний.").arg(toggleKey),
        keys: [toggleKey]
    }] : []
    // input4: заведення без ключа в GTA VI — стіки зводять назустріч і шукають точку дотику, а не крутять по колу
    readonly property string lockKeys: [footKey("lock_r_ccw"), footKey("lock_r_cw")].filter((k) => k).join(qsTr(" і "))
    readonly property var lockRow: modeRow.concat(hotwireKey ? [{
        title: qsTr("Завести без ключа (GTA VI)"),
        text: qsTr("Тримай %1: стіки до упору назустріч. Мишею вгору-вниз шукай точку, де півкола заповнюються (точніше — коліщатком і ↑ ↓).").arg(hotwireKey)
            + (lockKeys ? qsTr(" Відмичка на дверях: %1.").arg(lockKeys) : ""),
        keys: [hotwireKey, qsTr("миша")]
    }] : []).concat(preciseKey && holdKey ? [{
        // 118: точний рух і «утримати камеру» в одній плитці, щоб з порадами для GTA VI все вміщалось без прокрутки
        title: qsTr("Точний рух і камера"),
        text: qsTr("Тримай %1: клавіші руху плавно ведуть лівий стік (після короткого натискання %1 — до наступного натискання). %2: правий стік утримує напрям, заданий мишею; повторне %2 відпускає.").arg(preciseKey).arg(holdKey),
        keys: [preciseKey, holdKey]
    }] : preciseKey ? [{
        title: qsTr("Точний рух стіком"),
        text: qsTr("Тримай %1: клавіші руху плавно крутять лівий стік і лишають його там, де ти їх відпустив. Коротко %1: режим діє до наступного натискання.").arg(preciseKey),
        keys: [preciseKey]
    }] : holdKey ? [{
        title: qsTr("Утримати камеру"),
        text: qsTr("%1: правий стік утримує напрям, заданий мишею, і не повертається в центр. Повторне %1 відпускає.").arg(holdKey),
        keys: [holdKey]
    }] : [])
    // 118: GTA VI — хрестовина на літерах (коротко / тримай)
    readonly property bool gta6: Chiaki.cloud.gta6 === true   // 189: за грою на приставці (невідомо — за обраною)
    readonly property var gtaRows: {
        if (!gta6)
            return [];
        const t = footKey("phone"), x = footKey("radio"), z = footKey("minimap"), g = footKey("detonate");
        const out = [];
        if (t && x && z && g)
            out.push({
                title: qsTr("Натиснути чи втримати (GTA VI)"),
                text: qsTr("Як на геймпаді: коротко %1 — телефон, тримай — WAiNK. Так само працюють %2, %3, %4 і все, що на екрані «Клавіші» вказано через «/».").arg(t).arg(x).arg(z).arg(g),
                keys: [t, x, z, g]
            });
        // input4: комбінації самої гри — подвійні натискання окремими клавішами, решта разом, як на геймпаді
        const b2 = vehKey("exit_running"), f2 = vehKey("exit"), n2 = vehKey("radio_toggle");
        if (b2 && f2)
            out.push({
                title: qsTr("Комбінації з гри"),
                text: qsTr("У машині %1 — вийти, не глушачи мотор (△ двічі або %2 двічі). Тримай %2 — зупинитись і вийти.").arg(b2).arg(f2)
                    + (n2 ? qsTr(" %1: радіо (← двічі).").arg(n2) : "")
                    + qsTr(" Пішки %1 + %2: огляд від першої особи.").arg(footKey("aim") || qsTr("ПКМ")).arg(footKey("look_back") || "C"),
                keys: [b2, f2]
            });
        return out;
    }
    // геймпад: під час гри — якщо зараз керують ним; поза грою — якщо він підключений
    property bool pad: Chiaki.session ? !!Chiaki.session.gamepadMode : Chiaki.controllers.length > 0
    readonly property string ps: keyOf("ps", "P")
    readonly property string opt: keyOf("pause", "Esc")
    readonly property string cross: keyOf("select", "Enter")
    readonly property string moon: keyOf("back", "Backspace")
    readonly property string hold: qsTr("тримати 1 с")
    readonly property var padRows: [
        { title: qsTr("Швидке меню приставки"), text: qsTr("Коротко натисни PS — унизу з'явиться панель PS5 зі звуком, друзями й іграми. Повторне натискання PS її ховає."), keys: ["PS"] },
        { title: qsTr("Головний екран приставки"), text: qsTr("Утримуй PS секунду: відкриється список ігор. Гра не закривається, у неї можна повернутись."), keys: ["PS", hold] },
        { title: qsTr("Рух по меню"), text: qsTr("Хрестовина або лівий стік рухають вибір, ✕ підтверджує, ○ назад (на Xbox це A і B)."), keys: ["✕", "○"] },
        { title: qsTr("Запустити гру"), text: qsTr("На головному екрані обери гру хрестовиною й натисни ✕. Перший запуск може тривати до хвилини."), keys: ["✕"] },
        { title: qsTr("Перейти в іншу гру"), text: qsTr("Утримуй PS, обери гру й натисни ✕. Коли приставка спитає, чи закрити попередню, погодься."), keys: ["PS", "✕"] },
        { title: qsTr("Закрити гру"), text: qsTr("На головному екрані виділи гру, натисни OPTIONS (на Xbox це Menu) і обери «Закрити гру»."), keys: ["OPTIONS"] },
        { title: qsTr("Пауза і меню гри"), text: qsTr("OPTIONS відкриває паузу самої гри: карту, завдання, налаштування."), keys: ["OPTIONS"] },
        { title: qsTr("Меню AnyPlay і вихід"), text: qsTr("Утримуй Create (ліворуч від тачпада) секунду — відкриється меню: бронь, картинка, клавіші й «Вийти з гри». Приставку не вимикай: вона все завершить сама."), keys: ["Create", hold] }
    ]
    readonly property var keyRows: [
        { title: qsTr("Кнопка PS"), text: qsTr("Коротко %1 — унизу з'явиться панель PS5 зі звуком, друзями й іграми. Утримуй %1 секунду — відкриється головний екран, а гра не закриється.").arg(ps), keys: [ps, hold] },
        { title: qsTr("Рух по меню"), text: qsTr("Стрілки переміщують вибір, %1 підтверджує (кнопка ✕), %2 — назад (кнопка ○).").arg(cross).arg(moon), keys: ["↑↓←→", cross, moon] },
        { title: qsTr("Запустити чи змінити гру"), text: qsTr("Утримуй %1, обери гру стрілками й натисни %2 (перший запуск триває до хвилини). Якщо PS5 запитає, чи закрити попередню гру, погодься.").arg(ps).arg(cross), keys: [ps, cross] },
        { title: qsTr("Пауза й закриття гри"), text: qsTr("Під час гри %1 працює як OPTIONS: пауза, карта, налаштування. Щоб закрити гру, на головному екрані наведи на неї, натисни %1 і вибери «Закрити гру».").arg(opt), keys: [opt] },
        { title: qsTr("Меню AnyPlay і вихід"), text: qsTr("Як відкрити: %1. Тут бронь, картинка, клавіші й «Вийти з гри». Приставку не вимикай: вона все завершить сама.").arg(menuKey), keys: ["`"] }
    ]
    readonly property string on: qsTr("увімкнути")
    readonly property var settingRows: [
        { title: qsTr("Чітка картинка в русі"), value: "0",
          text: qsTr("Розмиття в русі (Motion Blur) постав на 0. Через інтернет воно робить картинку мильною, коли їдеш чи крутиш камеру.") },
        { title: qsTr("Спокійна камера"), value: qsTr("вимкнути"),
          text: qsTr("Вимкни тряску камери (Camera Shake), а хитання під час ходьби (Camera Bob) постав від 0 до 5. Легше цілитись, і очі менше втомлюються.") },
        { title: qsTr("Зручні субтитри"), value: on,
          text: qsTr("Субтитри (Subtitles) для всіх розмов, з іменами тих, хто говорить (Speaker Names). Розмір середній або більший, з темним тлом.") },
        { title: qsTr("Голоси чути краще"), value: "10 / 7",
          text: qsTr("Гучність голосів (Dialogue) постав на 10, а музику й звуки (Music, SFX) на 7 або 8. Музика більше не глушить розмови.") },
        { title: qsTr("Легші міні-ігри"), value: on,
          text: qsTr("У налаштуваннях гри (розділ «Игровой процесс») увімкни «Упрощенные мини-игры» (легші заведення й відмичка) і «Помощь с нажатиями» (утримання замість частого □).") },
        pad ? { title: qsTr("Допомога з прицілом"), value: "4",
                text: qsTr("Допомогу з прицілом (Aim Assist) постав на 4: приціл м'яко тягнеться до ворога, а камерою керуєш ти.") }
            : { title: qsTr("Приціл і курки"), value: on,
                text: qsTr("Там само для «Прицеливание» і «Взаимодействие» вибери «Удерживать», а в розділі «Бои» — «Автонаведение». Адаптивні курки не вимикай: за ними програма визначає, що ти в машині.") }
    ]
    readonly property var rows: topic === "settings" ? settingRows : pad ? padRows
        : topic === "game" ? lockRow.concat(gtaRows) : gta6 ? keyRows : keyRows.concat(lockRow)

    Repeater {
        model: guide.rows
        Item {
            id: tile
            required property var modelData
            Layout.fillWidth: true
            Layout.fillHeight: true      // плитки одного ряду на одній висоті
            Layout.preferredWidth: 1
            implicitHeight: tCol.implicitHeight + (guide.compact ? 18 : 22)
            Rectangle {   // скляна плитка: наведення підсвічує край
                anchors.fill: parent
                radius: ap.radius + 2
                color: ap.card
                border.width: 1
                border.color: tileMouse.containsMouse ? ap.edgeHi : ap.cardEdge
                Behavior on border.color { ColorAnimation { duration: ap.tHover } }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                    height: Math.min(34, parent.height * 0.5); radius: parent.radius - 1
                    gradient: Gradient { GradientStop { position: 0; color: ap.cardTop } GradientStop { position: 1; color: "#00ffffff" } }
                }
                MouseArea { id: tileMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
            }
            Column {
                id: tCol
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: guide.compact ? 14 : 16; rightMargin: guide.compact ? 12 : 14; topMargin: guide.compact ? 9 : 11 }
                spacing: guide.compact ? 4 : 5
                Item {   // назва ліворуч (у вузькій плитці у два рядки), клавіші праворуч
                    width: parent.width
                    height: Math.max(tTitle.implicitHeight, tKeys.implicitHeight)
                    Text {
                        id: tTitle
                        anchors { left: parent.left; right: tKeys.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: tile.modelData.title
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        font.family: ap.body; font.weight: Font.DemiBold; font.pixelSize: guide.compact ? 14 : 15
                        color: ap.ink
                    }
                    Row {
                        id: tKeys
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 5
                        Repeater {
                            model: tile.modelData.keys || []
                            ApKey { required property string modelData; text: modelData; size: guide.compact ? 22 : 25; interactive: false }
                        }
                        ApChip { visible: text !== ""; text: tile.modelData.value || ""; kind: "ok" }
                    }
                }
                Text {
                    width: parent.width
                    text: tile.modelData.text
                    wrapMode: Text.WordWrap
                    lineHeight: 1.05
                    font.family: ap.body; font.pixelSize: guide.compact ? 13 : 13.5
                    color: ap.mute          // довідку читають уважно: текст світлий
                }
            }
        }
    }
    AnyPlayStyle { id: ap }
}
