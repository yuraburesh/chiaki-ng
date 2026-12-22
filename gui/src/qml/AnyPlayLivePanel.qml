// AnyPlay 116–118: меню гри → «Друзі й трансляція». Три розділи:
//   Трансляція     — почати (звук гри, «Відео для всіх браузерів»), що піде глядачам і скільки вихідного інтернету треба,
//                    стан (в ефірі, чекаю зв'язок), глядачі, «Посилання для всіх» (копіювати, QR), окремо Telegram і друзі
//   Голос і чат    — мікрофон для глядачів і гучність голосів, чат (пишеш тут, у грі повідомлення видно в чорних смугах)
//   Допомога друга — «Передати керування» (друг керує через трансляцію) і «Передати повністю» (друг грає зі своєї програми)
// Поки керує друг — угорі кожного розділу велика картка «Керує Андрій» з «Забрати керування» (фокус одразу на ній).
// Дані й дії — лише через AnyPlayLiveApi (api). Нічого важкого: звичайні рядки, без шарів і шейдерів; анімації —
// opacity / transform. Сторінку створює меню у фоні, коли на пункт уперше зайшли (див. AnyPlayStreamMenu).
// Навігація як у «Зображенні»: ↑↓ по елементах, ←→ по вкладках, ← з вмісту — на пункт меню ліворуч (navLeft).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtCore

import org.streetpea.chiaking

FocusScope {
    id: lp
    property var api: null                   // AnyPlayLiveApi
    property Item navLeft: null
    property string section: "live"          // live | chat | help
    property bool kbd: true
    property bool demo: false
    property var cloud: Chiaki.cloud
    AnyPlayStyle { id: ap }

    implicitHeight: col.implicitHeight
    readonly property real w: Math.min(width, 1400)
    readonly property bool wide: w >= 760
    readonly property real gap: 28
    readonly property real colW: wide ? Math.floor((w - gap) / 2) : w
    // 190.1: в ефірі глядачам (ім'я і три кнопки) ширша колонка, посиланню вужча
    readonly property real leftW: Math.floor((w - gap) * 0.62)
    readonly property real rightW: w - gap - leftW
    readonly property real setupL: Math.floor((w - gap) * 0.56)   // «Хто бачить»: три кнопки в рядок
    readonly property real qrSize: w >= 1000 ? 124 : 100
    readonly property real vbW: w >= 1000 ? 132 : 118          // ширина кнопок у рядку глядача
    // стовпчик «Без камери» лише тоді, коли хоч хтось з глядачів має камеру (інакше більше місця імені)
    readonly property bool camCol: !!api && api.canCams && api.viewers.some(v => v.cam === true || v.camBlocked === true)
    readonly property int viewersShown: 4
    property bool allViewers: false
    // розміри тексту на цій сторінці: трохи більші за типові, бо меню читають здалеку (Юрій 20.12: «дуже маленький»)
    readonly property int fsBody: 17
    readonly property int fsSub: 15
    readonly property int fsCap: 14
    readonly property int fsLead: 18
    // звук гри до старту (кнопка «Почати трансляцію» бере його); в ефірі — одразу в api
    property bool startAudio: api ? api.gameAudio : true
    function toggleAudio() { if (api && api.on) api.setGameAudio(!api.gameAudio); else startAudio = !startAudio; }
    readonly property Item firstControl: api && api.friendControls ? takeBtn : lp

    readonly property var sections: [{ id: "live", text: qsTr("Трансляція") },
                                     { id: "setup", text: qsTr("Налаштування") },
                                     { id: "chat", text: qsTr("Голос і чат"), badge: api ? api.unread : 0 },
                                     { id: "help", text: qsTr("Допомога друга") }]

    // чат під час гри (у чорних смугах): спільне налаштування з AnyPlayLiveHud (той самий ключ, читаємо методом value)
    Settings { id: prefs; category: "anyplay" }
    property bool chatInGame: true
    function readPrefs() { const v = prefs.value("liveChatInGame", true); chatInGame = v === true || v === "true";
                           const c = prefs.value("liveCamOn", false); camOn = c === true || c === "true";
                           const d = prefs.value("liveSideChat", false); sideChat = d === true || d === "true"; }
    // 192: увесь чат збоку від гри (AnyPlayLiveSide у StreamView перечитує це, коли меню закривається; у грі — клавіша 9)
    property bool sideChat: false
    function setSideChat(on) { sideChat = on; prefs.setValue("liveSideChat", on); if (typeof prefs.sync === "function") prefs.sync(); }
    // 190: своя камера ведучого (кружечок поверх гри, AnyPlayLiveCams); спільне з ним налаштування liveCamOn
    property bool camOn: false
    function setCamOn(on) { if (on && api) api.checkCamera(); camOn = on; prefs.setValue("liveCamOn", on); if (typeof prefs.sync === "function") prefs.sync(); }
    function setChatInGame(on) { chatInGame = on; prefs.setValue("liveChatInGame", on); if (typeof prefs.sync === "function") prefs.sync(); }

    // коротке повідомлення внизу сторінки («Посилання скопійовано»)
    property string note: ""
    function say(t) { note = t; noteTimer.restart(); }
    Timer { id: noteTimer; interval: 3500; onTriggered: lp.note = "" }

    // підтвердження «Передати повністю» тим самим натиском удруге (без вікон поверх меню)
    property var confirmId: null
    // перший натиск «Передати» ще й готує передачу (prepareHandover: друг заздалегідь отримує ключі приставки, тож
    // після «Так, передати» підключиться одразу); не підтвердили за 8 с — підготовку скасовуємо
    Timer {
        id: confirmTimer; interval: 8000
        onTriggered: lp.dropConfirm()
    }
    function dropConfirm() {
        confirmTimer.stop();
        if (confirmId !== null && api && api.handoff === "preparing") api.cancelHandoff();
        confirmId = null;
    }

    Connections { target: lp.api; ignoreUnknownSignals: true; function onMessage(text) { lp.say(text); } }

    // «Відео для всіх браузерів» діє з наступного підключення гри: гравець сам натискає «Перепідключити гру зараз»
    // (без його згоди гру не перепідключаємо). Ефір і посилання лишаються, глядачі зачекають кілька секунд.
    signal exitGame()
    function reconnectGame() {
        if (lp.demo) { say(qsTr("Під час справжньої гри тут вона перепідключилась би на кілька секунд у форматі H.264 (прогрес не зникає).")); return; }
        api.holdForReconnect(180);
        if (lp.cloud) lp.cloud.reconnectOnce = true;
        lp.exitGame();
    }
    onVisibleChanged: {
        if (visible) { readPrefs(); if (api) api.loadConfig(); if (section === "chat" && api) api.markRead(); }
        else { dropConfirm(); note = ""; }
    }
    onSectionChanged: { dropConfirm(); if (section === "chat" && api) api.markRead(); }
    Component.onCompleted: readPrefs()

    function tr2(n) { return n === 1 ? qsTr("глядач") : (n >= 2 && n <= 4) ? qsTr("глядачі") : qsTr("глядачів"); }
    function timeOf(ts) { return lp.cloud && typeof lp.cloud.formatTime === "function" ? lp.cloud.formatTime(ts) : ""; }
    // друзі, яких ще немає серед глядачів (кого запросити)
    function notWatching() {
        if (!api) return [];
        const ids = {};
        for (let i = 0; i < api.viewers.length; i++) ids[api.viewers[i].id] = true;
        return api.friends.filter(f => !ids[f.id]);
    }
    // кому можна дати керування: друзі серед глядачів (гості за посиланням — лише дивляться)
    // кому передати гру повністю: друзі серед глядачів (C++ «Трансляції» передає учаснику кімнати), а якщо друзів
    // програма не знає — усі глядачі, крім гостей за посиланням
    function handoffTo() { return helpers(); }
    function helpers() { return (api ? api.viewers : []).filter(v => v.friend !== false); }
    function sendChat() {
        const t = chatField.text.trim();
        if (!t) return;
        if (api.sendChat(t)) chatField.text = "";
    }

    // ── навігація з клавіатури й геймпада (як у AnyPlayImage) ──
    function tabItems() {
        const out = [];
        for (let i = 0; i < tabs.children.length; i++) {
            const c = tabs.children[i];
            if (c.modelData !== undefined && c.visible) out.push(c);
        }
        return out;
    }
    function tabItem(id) {
        const t = tabItems();
        for (let i = 0; i < t.length; i++) if (t[i].modelData.id === id) return t[i];
        return t.length ? t[0] : null;
    }
    function focusables() {
        const out = [];
        function walk(it) {
            if (!it || !it.visible || it.enabled === false || it === tabs) return;
            if (it.activeFocusOnTab && it !== lp) out.push(it);
            const ch = it.children;
            for (let i = 0; i < ch.length; i++) walk(ch[i]);
        }
        walk(body);
        return out;
    }
    function current() { return Window.activeFocusItem; }
    function isTab(it) { return it && it.parent === tabs; }
    function focusTab() { const t = tabItem(section); if (t) t.forceActiveFocus(Qt.TabFocusReason); }
    function moveSection(d) {
        let i = 0;
        for (let k = 0; k < sections.length; k++) if (sections[k].id === section) i = k;
        i = Math.max(0, Math.min(sections.length - 1, i + d));
        if (sections[i].id !== section) { section = sections[i].id; focusTab(); return true; }
        return false;
    }
    function moveRow(d) {
        const cur = current();
        const f = focusables();
        if (isTab(cur)) { if (d > 0 && f.length) f[0].forceActiveFocus(Qt.TabFocusReason); return; }
        let i = -1;
        for (let k = 0; k < f.length; k++) if (f[k] === cur || f[k].activeFocus) { i = k; break; }
        if (i < 0) { if (f.length) f[0].forceActiveFocus(Qt.TabFocusReason); return; }
        const j = i + d;
        if (j < 0) { focusTab(); return; }
        if (j < f.length) f[j].forceActiveFocus(Qt.TabFocusReason);
    }
    function moveCol(d) {
        if (isTab(current())) {
            if (moveSection(d)) return true;
            if (d < 0 && navLeft) { navLeft.forceActiveFocus(Qt.TabFocusReason); return true; }
            return false;
        }
        if (d < 0 && navLeft) { navLeft.forceActiveFocus(Qt.TabFocusReason); return true; }
        return false;
    }
    Keys.onUpPressed: (e) => { kbd = true; moveRow(-1); e.accepted = true; }
    Keys.onDownPressed: (e) => { kbd = true; moveRow(1); e.accepted = true; }
    Keys.onLeftPressed: (e) => { kbd = true; e.accepted = moveCol(-1); }
    Keys.onRightPressed: (e) => { kbd = true; e.accepted = moveCol(1); }
    Keys.onReturnPressed: (e) => { if (current() === lp) { focusTab(); e.accepted = true; } }
    onActiveFocusChanged: if (activeFocus && Window.activeFocusItem === lp) focusTab()

    ColumnLayout {
        id: col
        width: lp.w
        spacing: 0

        Item {
            id: body
            Layout.fillWidth: true
            implicitHeight: bodyCol.implicitHeight
            ColumnLayout {
                id: bodyCol
                width: parent.width
                spacing: 0

                ApTabs {
                    id: tabs
                    Layout.bottomMargin: 12
                    model: lp.sections
                    current: lp.section
                    compact: true
                    onActivated: (id) => { lp.section = id; lp.focusTab(); }
                    onClickedTab: lp.kbd = false
                }

                // ═════ керує друг: над усіма розділами ═════
                Item {
                    id: ctlCard
                    visible: !!lp.api && lp.api.friendControls
                    Layout.fillWidth: true
                    Layout.bottomMargin: 14
                    implicitHeight: ctlRow.implicitHeight + 28
                    Rectangle {
                        anchors.fill: parent
                        radius: ap.cardRadius
                        color: "#1f7fe6ff"
                        border.width: 1; border.color: "#997fe6ff"
                        Rectangle { x: 0; y: 10; width: 3; height: parent.height - 20; radius: 1.5; color: ap.cyan }
                    }
                    RowLayout {
                        id: ctlRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 20; rightMargin: 16 }
                        spacing: 16
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            ApText { role: "cap"; color: ap.cyan; text: qsTr("Керує друг: %1").arg(lp.api ? lp.api.controlBy : "") }
                            ApText {
                                Layout.fillWidth: true
                                role: "small"; color: ap.mute
                                text: lp.api && lp.api.takeBackKey
                                    ? qsTr("Твої клавіші й геймпад зараз не діють. Забрати керування можна тут або просто в грі: %1.").arg(lp.api.takeBackKey)
                                    : qsTr("Твої клавіші й геймпад зараз не діють. Забрати керування: меню ` і Enter.")
                            }
                        }
                        ApButton {
                            id: takeBtn
                            focusPolicy: Qt.StrongFocus
                            text: qsTr("Забрати керування")
                            onClicked: { lp.api.takeControl(); lp.say(qsTr("Керування знову в тебе")); }
                        }
                    }
                }

                // ═════ ТРАНСЛЯЦІЯ ═════
                // 190.1: усе на один екран без прокрутки (Юрій 20.12): угорі стан і кнопки ведучого в один рядок,
                // нижче дві колонки (глядачі | посилання й запрошення). Хто бачить і правила — у вкладці «Налаштування».
                ColumnLayout {
                    visible: lp.section === "live"
                    Layout.fillWidth: true
                    spacing: 0

                    // модуля трансляції немає в цій збірці: чесно пояснюємо й нічого не вмикаємо
                    ApText {
                        visible: !!lp.api && !lp.api.supported
                        Layout.fillWidth: true; Layout.maximumWidth: 760
                        role: "lead"
                        text: lp.api ? lp.api.unsupportedText : ""
                    }
                    ApText {
                        visible: !!lp.api && !lp.api.supported
                        Layout.fillWidth: true; Layout.maximumWidth: 760
                        Layout.topMargin: 10
                        size: lp.fsSub
                        role: "small"
                        text: qsTr("Голосовий чат і «Допомога друга» працюють разом з трансляцією, тож у цій збірці їх теж немає. Друзі, подарунки й перегляд трансляцій друзів доступні в головному вікні на вкладці «Друзі».")
                    }

                    // вимкнено: що це, скільки інтернету треба, як почати
                    GridLayout {
                        visible: !!lp.api && lp.api.supported && !lp.api.on
                        Layout.fillWidth: true
                        columns: lp.wide ? 2 : 1
                        columnSpacing: lp.gap
                        rowSpacing: 14
                        ColumnLayout {
                            Layout.preferredWidth: lp.colW
                            Layout.maximumWidth: lp.colW
                            Layout.alignment: Qt.AlignTop
                            spacing: 10
                            ApText {
                                Layout.fillWidth: true
                                size: lp.fsLead
                                role: "lead"
                                text: qsTr("Друзі дивляться твою гру в браузері на будь-якому пристрої: телефоні, комп'ютері чи телевізорі, без програми й Telegram. До %1 глядачів.").arg(lp.api ? lp.api.maxViewers : 5)
                            }
                            ApText {
                                Layout.fillWidth: true
                                size: lp.fsSub
                                role: "small"
                                text: qsTr("Твоїй грі це не заважає: програма пересилає глядачам ті самі кадри й звук, що приходять з приставки, без перекодування.")
                            }
                            ApText {
                                visible: !!lp.api && lp.api.canAudience
                                Layout.fillWidth: true
                                size: lp.fsSub
                                role: "small"
                                text: qsTr("Хто бачить ефір, чи можна глядачам говорити, писати й вмикати камери: вкладка «Налаштування».")
                            }
                            Feature { visible: !lp.api || !lp.api.canAudience; Layout.topMargin: 6; title: qsTr("Відео твоєї гри"); sub: qsTr("та сама якість і кадри, що в тебе; звук гри — за бажанням") }
                            Feature { visible: !lp.api || !lp.api.canAudience; title: qsTr("Голос, як у Discord"); sub: qsTr("ти говориш, друзі коментують і підказують") }
                            Feature { visible: !lp.api || !lp.api.canAudience; title: qsTr("Чат"); sub: qsTr("повідомлення з'являються в чорній смузі під картинкою й не закривають гру"); hairline: false }
                        }
                        ColumnLayout {
                            Layout.preferredWidth: lp.colW
                            Layout.maximumWidth: lp.colW
                            Layout.alignment: Qt.AlignTop
                            spacing: 0
                            Cap { text: qsTr("Що піде глядачам") }
                            ApText {
                                Layout.fillWidth: true
                                size: lp.fsBody
                                text: lp.api && lp.api.gameText ? qsTr("Гра зараз: %1").arg(lp.api.gameText) : qsTr("Гра зараз: чекаю на картинку…")
                            }
                            ApText {
                                visible: !!lp.api && lp.api.needKbps > 0
                                Layout.fillWidth: true
                                Layout.topMargin: 6
                                size: lp.fsSub
                                role: "small"
                                text: lp.api ? qsTr("Потрібна швидкість відправлення від %1 Мбіт/с.").arg(lp.api.mbps(lp.api.needKbps))
                                               + (lp.api.uplinkKbps > 0 ? " " + qsTr("Остання перевірка: %1 Мбіт/с.").arg(lp.api.mbps(lp.api.uplinkKbps)) : "") : ""
                            }
                            SoundOpt { Layout.topMargin: 10 }
                            ApButton {
                                id: startBtn
                                Layout.topMargin: 16
                                Layout.fillWidth: true
                                solo: true
                                enabled: !!lp.api && lp.api.featLive
                                focusPolicy: Qt.StrongFocus
                                text: lp.api && lp.api.state === "error" ? qsTr("Спробувати ще раз") : qsTr("Почати трансляцію")
                                onClicked: lp.api.start(lp.startAudio)
                            }
                            ApText {   // не вийшло (наприклад, бракує вихідного інтернету): чесна причина й що робити
                                visible: !!lp.api && lp.api.state === "error" && lp.api.reason !== ""
                                Layout.fillWidth: true
                                Layout.topMargin: 10
                                size: lp.fsSub
                                role: "small"; color: ap.gold
                                text: lp.api ? lp.api.reason : ""
                            }
                            ApText {
                                visible: !!lp.api && lp.api.featLive && lp.api.state !== "error"
                                Layout.fillWidth: true
                                Layout.topMargin: 10
                                size: lp.fsSub
                                role: "small"
                                text: qsTr("Перед стартом програма кілька секунд перевіряє швидкість відправлення і, якщо її бракує, скаже про це одразу.")
                            }
                            ApText {   // власник вимкнув трансляції в CRM або ще не вписав ключі
                                visible: !!lp.api && !lp.api.featLive
                                Layout.fillWidth: true
                                Layout.topMargin: 10
                                size: lp.fsSub
                                role: "small"; color: ap.gold
                                text: qsTr("Трансляції зараз вимкнені: їх вмикає власник AnyPlay.")
                            }
                        }
                    }

                    // ── увімкнено: стан ──
                    Flow {
                        visible: !!lp.api && lp.api.on
                        Layout.fillWidth: true
                        Layout.bottomMargin: 12
                        spacing: 8
                        Chip {
                            kind: !lp.api ? "" : lp.api.state === "reconnecting" ? "wait" : lp.api.state === "on" ? "live" : ""
                            text: !lp.api ? "" : lp.api.paused ? qsTr("Пауза") : lp.api.state === "reconnecting" ? qsTr("Чекаю на зв'язок")
                                : lp.api.state === "checking" ? qsTr("Перевіряю інтернет…")
                                : lp.api.state === "starting" ? qsTr("Підключаю…") : qsTr("В ефірі")
                        }
                        Chip {
                            visible: !!lp.api && lp.api.sendText !== ""
                            kind: lp.api && lp.api.viewersLag ? "wait" : ""
                            text: lp.api ? lp.api.sendText : ""
                        }
                        Chip {
                            text: lp.api ? qsTr("%1 з %2 %3").arg(lp.api.viewers.length).arg(lp.api.maxViewers).arg(lp.tr2(lp.api.maxViewers)) : ""
                        }
                        Chip {
                            visible: !!lp.api && lp.api.canPause
                            text: lp.api ? "❤️ " + qsTr("%1 %2, усього %3").arg(lp.api.count(lp.api.likes)).arg(lp.api.likesWord(lp.api.likes)).arg(lp.api.count(lp.api.ownerLikes)) : ""
                        }
                    }
                    ApText {
                        visible: !!lp.api && lp.api.on && (lp.api.reason !== "" || lp.api.viewersLag)
                        Layout.fillWidth: true; Layout.maximumWidth: 900
                        Layout.bottomMargin: 12
                        size: lp.fsSub
                        role: "small"
                        color: ap.gold
                        text: !lp.api ? "" : lp.api.reason !== "" ? lp.api.reason
                            : qsTr("Швидкості відправлення не вистачає, тож у глядачів картинка часом завмирає на мить. На твою гру це не впливає, ефір не зупиняється.")
                    }

                    // ── увімкнено: кнопки ведучого в один рядок, однакової ширини ──
                    GridLayout {
                        id: hostBar
                        visible: !!lp.api && lp.api.on
                        readonly property bool camBtn: !!lp.api && lp.api.canCams && !!lp.cloud && lp.cloud.webEngine === true
                        readonly property int n: 1 + ((!!lp.api && lp.api.canPause) ? 1 : 0) + ((!!lp.api && lp.api.recordSupported) ? 1 : 0) + (camBtn ? 1 : 0)
                        readonly property int cols: lp.w >= 640 ? n : 2
                        readonly property real cellW: Math.floor((lp.w - (cols - 1) * 10) / cols)
                        Layout.fillWidth: true
                        Layout.bottomMargin: 18
                        columns: cols
                        columnSpacing: 10
                        rowSpacing: 10
                        ApButton {
                            visible: !!lp.api && lp.api.canPause
                            Layout.preferredWidth: hostBar.cellW
                            small: true; ghost: !(lp.api && lp.api.paused)
                            focusPolicy: Qt.StrongFocus
                            text: lp.api && lp.api.paused ? qsTr("Продовжити ефір") : qsTr("Пауза ефіру")
                            onClicked: { const on = !lp.api.paused; lp.api.setPaused(on);
                                         lp.say(on ? qsTr("Ефір на паузі: глядачі бачать «Пауза», гру й голос не чути.") : qsTr("Ефір продовжується.")); }
                        }
                        ApButton {
                            visible: !!lp.api && lp.api.recordSupported
                            Layout.preferredWidth: hostBar.cellW
                            small: true; ghost: !(lp.api && lp.api.recording)
                            danger: !!lp.api && lp.api.recording
                            focusPolicy: Qt.StrongFocus
                            text: lp.api && lp.api.recording ? qsTr("Стоп запис %1").arg(lp.api.clock(lp.api.recordSeconds)) : qsTr("Записати гру")
                            onClicked: { if (lp.api.recording) { lp.api.stopRecording(); lp.say(qsTr("Запис збережено в теці «Фільми», AnyPlay.")); }
                                         else { lp.api.startRecording(); lp.say(qsTr("Запис іде у файл на цьому комп'ютері (тека «Фільми», AnyPlay).")); } }
                        }
                        ApButton {
                            visible: hostBar.camBtn
                            Layout.preferredWidth: hostBar.cellW
                            small: true; ghost: !lp.camOn
                            focusPolicy: Qt.StrongFocus
                            text: lp.camOn ? qsTr("Вимкнути камеру") : qsTr("Моя камера")
                            onClicked: { lp.setCamOn(!lp.camOn);
                                         lp.say(lp.camOn ? qsTr("Камера ввімкнена: твоє обличчя в кружечку бачать глядачі, кружечок у грі можна перетягнути.") : qsTr("Камеру вимкнено.")); }
                        }
                        ApButton {
                            Layout.preferredWidth: hostBar.cellW
                            small: true; danger: true
                            focusPolicy: Qt.StrongFocus
                            text: qsTr("Зупинити ефір")
                            onClicked: { lp.api.stop(); lp.say(qsTr("Трансляцію зупинено. Глядачі побачать, що ефір закінчився.")); }
                        }
                    }

                    RowLayout {   // запис щойно зупинили: де файл
                        visible: !!lp.api && lp.api.on && !lp.api.recording && lp.api.recordFile !== ""
                        Layout.fillWidth: true
                        Layout.topMargin: -6
                        Layout.bottomMargin: 14
                        spacing: 12
                        ApText { size: lp.fsSub; role: "small"; text: qsTr("Запис збережено в теці «Фільми», AnyPlay.") }
                        ApButton { small: true; ghost: true; solo: true; focusPolicy: Qt.StrongFocus; text: qsTr("Показати в теці"); onClicked: lp.api.showRecording() }
                        Item { Layout.fillWidth: true; Layout.preferredHeight: 1 }
                    }

                    // ── увімкнено: ліворуч глядачі, праворуч посилання й запрошення ──
                    GridLayout {
                        visible: !!lp.api && lp.api.on
                        Layout.fillWidth: true
                        columns: lp.wide ? 2 : 1
                        columnSpacing: lp.gap
                        rowSpacing: 18
                        ColumnLayout {
                            Layout.preferredWidth: lp.wide ? lp.leftW : lp.w
                            Layout.maximumWidth: Layout.preferredWidth
                            Layout.alignment: Qt.AlignTop
                            spacing: 0
                            Cap { text: qsTr("Глядачі") }
                            ApText {
                                visible: !!lp.api && lp.api.viewers.length === 0
                                Layout.fillWidth: true
                                size: lp.fsSub
                                role: "small"
                                text: qsTr("Поки нікого. Надішли посилання праворуч.")
                            }
                            Repeater {
                                model: lp.api ? (lp.allViewers ? lp.api.viewers : lp.api.viewers.slice(0, lp.viewersShown)) : []
                                ViewerRow { required property var modelData; v: modelData }
                            }
                            ApButton {
                                visible: !!lp.api && lp.api.viewers.length > lp.viewersShown
                                Layout.topMargin: 8
                                small: true; ghost: true; solo: true
                                focusPolicy: Qt.StrongFocus
                                text: lp.allViewers ? qsTr("Згорнути") : qsTr("Ще %1").arg(lp.api ? lp.api.viewers.length - lp.viewersShown : 0)
                                onClicked: lp.allViewers = !lp.allViewers
                            }
                        }
                        ColumnLayout {
                            Layout.preferredWidth: lp.wide ? lp.rightW : lp.w
                            Layout.maximumWidth: Layout.preferredWidth
                            Layout.alignment: Qt.AlignTop
                            spacing: 0
                            Cap { text: qsTr("Посилання для всіх") }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 14
                                // QR для телефона чи телевізора: сервер картинки не дає, малюємо самі з посилання для браузера
                                AnyPlayQr {
                                    visible: !!lp.api && lp.api.qr === "" && valid
                                    Layout.preferredWidth: lp.qrSize; Layout.preferredHeight: lp.qrSize
                                    Layout.alignment: Qt.AlignTop
                                    text: lp.api ? lp.api.qrText : ""
                                }
                                Rectangle {
                                    visible: !!lp.api && lp.api.qr !== ""
                                    Layout.preferredWidth: lp.qrSize; Layout.preferredHeight: lp.qrSize
                                    Layout.alignment: Qt.AlignTop
                                    radius: ap.radiusSmall
                                    color: "#ffffff"
                                    Image { anchors.fill: parent; anchors.margins: 5; source: parent.visible ? lp.api.qr : ""; fillMode: Image.PreserveAspectFit; smooth: false; asynchronous: true }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignTop
                                    spacing: 8
                                    Text {   // код кімнати: друг може ввести його на сторінці трансляції чи в боті
                                        visible: !!lp.api && lp.api.code !== ""
                                        text: qsTr("код %1").arg(lp.api ? lp.api.code : "")
                                        font.family: ap.display; font.weight: Font.Medium; font.pixelSize: 20; font.letterSpacing: 3
                                        color: ap.gold
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: lp.api ? lp.api.qrText.replace(/^https?:\/\//, "") : ""
                                        elide: Text.ElideMiddle
                                        font.family: ap.body; font.pixelSize: lp.fsSub
                                        color: ap.mute
                                    }
                                    ApText {
                                        Layout.fillWidth: true
                                        size: lp.fsSub
                                        role: "small"
                                        text: qsTr("Відкривається в будь-якому браузері, без програми й Telegram.")
                                    }
                                }
                            }
                            GridLayout {   // копіювати, Telegram і запрошення друзям: однакові кнопки сіткою по 2
                                id: shareGrid
                                readonly property real cellW: Math.floor((parent.width - 10) / 2)
                                Layout.fillWidth: true
                                Layout.topMargin: 14
                                columns: 2
                                columnSpacing: 10
                                rowSpacing: 10
                                ApButton {
                                    Layout.preferredWidth: shareGrid.cellW
                                    small: true
                                    focusPolicy: Qt.StrongFocus
                                    text: qsTr("Копіювати")
                                    onClicked: { lp.api.copyWebLink(); lp.say(qsTr("Посилання скопійовано. Воно відкривається в будь-якому браузері: на телефоні, комп'ютері чи телевізорі, без програми й без входу.")); }
                                }
                                ApButton {
                                    Layout.preferredWidth: shareGrid.cellW
                                    small: true; ghost: true
                                    focusPolicy: Qt.StrongFocus
                                    text: qsTr("У Telegram")
                                    onClicked: {
                                        lp.cloud.openExternal("https://t.me/share/url?url=" + encodeURIComponent(lp.api.watchUrl)
                                                              + "&text=" + encodeURIComponent(qsTr("Дивись, як я граю в AnyPlay")));
                                        lp.say(qsTr("Telegram відкрито: обери друга. Гра тут триває."));
                                    }
                                }
                            }
                            Cap {
                                visible: inviteRep.count > 0
                                Layout.topMargin: 18
                                text: qsTr("Запросити друзів")
                            }
                            GridLayout {
                                id: inviteGrid
                                readonly property real cellW: Math.floor((parent.width - 10) / 2)
                                visible: inviteRep.count > 0
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 10
                                rowSpacing: 10
                                Repeater {   // друзям — запрошення в бот, з кнопкою «Дивитись»
                                    id: inviteRep
                                    model: lp.api && lp.api.canInvite ? lp.notWatching().slice(0, 6) : []
                                    ApButton {
                                        required property var modelData
                                        Layout.preferredWidth: inviteGrid.cellW
                                        small: true; ghost: true
                                        focusPolicy: Qt.StrongFocus
                                        text: "+ " + modelData.name
                                        onClicked: { lp.api.invite(modelData.id); lp.say(qsTr("Запрошення надіслано в бот: %1").arg(modelData.name)); }
                                    }
                                }
                            }
                        }
                    }
                }

                // ═════ НАЛАШТУВАННЯ ЕФІРУ: хто бачить, що можуть глядачі, звук і формат відео ═════
                GridLayout {
                    visible: lp.section === "setup"
                    Layout.fillWidth: true
                    columns: lp.wide ? 2 : 1
                    columnSpacing: lp.gap
                    rowSpacing: 18
                    ColumnLayout {
                        Layout.preferredWidth: lp.wide ? lp.setupL : lp.w
                        Layout.maximumWidth: Layout.preferredWidth
                        Layout.alignment: Qt.AlignTop
                        spacing: 0
                        Audience {}
                        Cap { visible: !!lp.api && lp.api.canAudience; Layout.topMargin: 18; text: qsTr("Звук і відео") }
                        SoundOpt {}
                        CompatOpt {}
                    }
                    ColumnLayout {
                        Layout.preferredWidth: lp.wide ? lp.w - lp.gap - lp.setupL : lp.w
                        Layout.maximumWidth: Layout.preferredWidth
                        Layout.alignment: Qt.AlignTop
                        spacing: 0
                        Rules {}
                        ApText {
                            visible: !!lp.api && !lp.api.canRules && !lp.api.canAudience
                            Layout.fillWidth: true
                            size: lp.fsSub
                            role: "small"
                            text: qsTr("Інших налаштувань у цій версії немає.")
                        }
                    }
                }

                // ═════ ГОЛОС І ЧАТ ═════
                GridLayout {
                    visible: lp.section === "chat"
                    Layout.fillWidth: true
                    columns: lp.wide ? 2 : 1
                    columnSpacing: 28
                    rowSpacing: 14
                    // чат
                    ColumnLayout {
                        Layout.preferredWidth: lp.colW
                        Layout.maximumWidth: lp.colW
                        Layout.alignment: Qt.AlignTop
                        spacing: 6
                        Cap { text: qsTr("Чат") }
                        ApText {
                            visible: !!lp.api && lp.api.chat.length === 0
                            Layout.fillWidth: true
                            role: "small"; size: lp.fsSub
                            text: lp.api && lp.api.on ? qsTr("Тут пишуть глядачі. Під час гри їхні останні повідомлення видно праворуч.")
                                                      : qsTr("Чат з'явиться, коли почнеш трансляцію.")
                        }
                        Column {   // останні повідомлення (до 6; давніші — у глядачів на сторінці трансляції)
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: lp.api ? lp.api.chat.slice(-6) : []
                                ChatBubble { required property var modelData; m: modelData; width: parent.width }
                            }
                        }
                        RowLayout {
                            visible: !!lp.api && lp.api.on
                            Layout.fillWidth: true
                            Layout.topMargin: 4
                            spacing: 8
                            ApField {
                                id: chatField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Написати глядачам…")
                                maximumLength: 300
                                activeFocusOnTab: true
                                onAccepted: lp.sendChat()
                            }
                            ApButton {
                                small: true
                                focusPolicy: Qt.StrongFocus
                                enabled: chatField.text.trim() !== ""
                                text: qsTr("Надіслати")
                                onClicked: lp.sendChat()
                            }
                        }
                    }
                    // голос
                    ColumnLayout {
                        Layout.preferredWidth: lp.colW
                        Layout.maximumWidth: lp.colW
                        Layout.alignment: Qt.AlignTop
                        spacing: 0
                        Cap { text: qsTr("Голос") }
                        ApOpt {
                            textSize: lp.fsBody; subSize: lp.fsSub
                            radio: false
                            enabled: !!lp.api && lp.api.micReady
                            text: qsTr("Мікрофон для глядачів")
                            sub: !lp.api || !lp.api.micReady ? qsTr("мікрофона немає або система не дала дозволу")
                                : lp.api.mic ? (lp.api.speaking ? qsTr("тебе чути зараз") : qsTr("глядачі тебе чують"))
                                : qsTr("вимкнено")
                            checked: !!lp.api && lp.api.mic
                            onClicked: lp.api.setMic(!lp.api.mic)
                            ApSwitch { activeFocusOnTab: false; checked: !!lp.api && lp.api.mic; onToggled: lp.api.setMic(!lp.api.mic) }
                        }
                        VolumeRow {
                            visible: !!lp.api && lp.api.mic && lp.api.hasMicVolume
                            maxValue: 200   // 100 — як є, до 200 — підсилити тихий мікрофон
                            label: qsTr("Гучність мікрофона")
                            value: lp.api ? lp.api.micVolume : 100
                            onMoved: (v) => lp.api.setMicVolume(v)
                        }
                        ApOpt {
                            textSize: lp.fsBody; subSize: lp.fsSub
                            radio: false
                            text: qsTr("Голоси глядачів")
                            sub: lp.api && lp.api.voices ? qsTr("чути у твоїх навушниках поверх гри") : qsTr("вимкнено: глядачі тебе чують, а ти їх — ні")
                            checked: !!lp.api && lp.api.voices
                            onClicked: lp.api.setVoices(!lp.api.voices)
                            ApSwitch { activeFocusOnTab: false; checked: !!lp.api && lp.api.voices; onToggled: lp.api.setVoices(!lp.api.voices) }
                        }
                        VolumeRow {
                            visible: !!lp.api && lp.api.voices
                            label: qsTr("Гучність голосів")
                            value: lp.api ? lp.api.voicesVolume : 80
                            onMoved: (v) => lp.api.setVoicesVolume(v)
                        }
                        ApOpt {
                            textSize: lp.fsBody; subSize: lp.fsSub
                            radio: false
                            text: qsTr("Чат під час гри")
                            sub: lp.chatInGame ? qsTr("останні повідомлення праворуч")
                                               : qsTr("лише число нових повідомлень")
                            checked: lp.chatInGame
                            onClicked: lp.setChatInGame(!lp.chatInGame)
                            ApSwitch { activeFocusOnTab: false; checked: lp.chatInGame; onToggled: lp.setChatInGame(!lp.chatInGame) }
                        }
                        ApOpt {
                            textSize: lp.fsBody; subSize: lp.fsSub
                            radio: false
                            text: qsTr("Увесь чат збоку")
                            sub: qsTr("у грі: 9 показати, 0 написати")
                            checked: lp.sideChat
                            onClicked: lp.setSideChat(!lp.sideChat)
                            ApSwitch { activeFocusOnTab: false; checked: lp.sideChat; onToggled: lp.setSideChat(!lp.sideChat) }
                        }
                        ApOpt {
                            visible: !!lp.api && lp.api.canChatScreen
                            textSize: lp.fsBody; subSize: lp.fsSub
                            radio: false
                            text: qsTr("Чат на екрані для всіх")
                            sub: qsTr("видно всім глядачам на картинці")
                            checked: !!lp.api && lp.api.chatScreen
                            onClicked: lp.api.setChatScreen(!lp.api.chatScreen)
                            ApSwitch { activeFocusOnTab: false; checked: !!lp.api && lp.api.chatScreen; onToggled: lp.api.setChatScreen(!lp.api.chatScreen) }
                        }
                    }
                }

                // ═════ ДОПОМОГА ДРУГА ═════
                ColumnLayout {
                    visible: lp.section === "help"
                    Layout.fillWidth: true
                    spacing: 0
                    ApText {
                        Layout.fillWidth: true; Layout.maximumWidth: 900
                        Layout.bottomMargin: 12
                        role: "hint"; size: lp.fsBody
                        text: qsTr("Друг може пройти складну місію за тебе, навіть без власної броні. Час броні не змінюється, керування завжди повертається до тебе, а бронь закінчується для всіх одночасно.")
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: lp.wide ? 2 : 1
                        columnSpacing: 20
                        rowSpacing: 14
                        // передати керування (через трансляцію)
                        HelpCard {
                            visible: !!lp.api && lp.api.featHelper
                            title: qsTr("Передати керування")
                            lead: qsTr("Друг дивиться трансляцію і керує твоєю грою: геймпадом, клавіатурою чи кнопками на телефоні. Без перепідключень, а забрати керування можна будь-коли.")
                            hint: qsTr("Зауваж: у друга затримка 0,3–0,6 с. Для перестрілок і гонок краще «Передати повністю».")
                            ApText {
                                visible: lp.helpers().length === 0
                                Layout.fillWidth: true
                                role: "small"; size: lp.fsSub; color: ap.gold
                                text: lp.api && lp.api.on ? qsTr("Друг має дивитись трансляцію: запроси його в розділі «Трансляція». Керування даємо лише друзям, не гостям за посиланням.")
                                                          : qsTr("Спершу почни трансляцію і запроси друга: передати керування можна, лише коли він дивиться.")
                            }
                            Repeater {
                                model: lp.helpers()
                                ApRow {
                                    required property var modelData
                                    title: modelData.name
                                    subtitle: lp.api.friendControls && lp.api.controlBy === modelData.name ? qsTr("керує зараз") : qsTr("дивиться")
                                    titleSize: lp.fsBody; subSize: lp.fsSub
                                    hairline: true
                                    ApButton {
                                        small: true
                                        ghost: !(lp.api.friendControls && lp.api.controlBy === modelData.name)
                                        focusPolicy: Qt.StrongFocus
                                        text: lp.api.friendControls && lp.api.controlBy === modelData.name ? qsTr("Забрати") : qsTr("Дати керування")
                                        onClicked: {
                                            if (lp.api.friendControls && lp.api.controlBy === modelData.name) { lp.api.takeControl(); lp.say(qsTr("Керування знову в тебе")); }
                                            else { lp.api.giveControl(modelData.id); lp.say(qsTr("Керує %1. Щоб забрати керування, натисни кнопку вгорі або клавішу в грі").arg(modelData.name)); }
                                        }
                                    }
                                }
                            }
                        }
                        // передати повністю (друг підключається своєю програмою)
                        HelpCard {
                            visible: !!lp.api && lp.api.featHandoff
                            title: qsTr("Передати повністю")
                            lead: qsTr("Друг підключається до приставки через свою програму AnyPlay, без затримки. Твоя гра тут м'яко зупиниться, а ти дивитимешся трансляцію друга, якщо він її ввімкне.")
                            hint: qsTr("Другу потрібна програма AnyPlay на комп'ютері чи Android. Повернути гру собі можна будь-коли кнопкою «Повернути собі» в головному вікні на вкладці «Гра» чи «Друзі».")
                            ApText {
                                visible: !!lp.api && lp.api.handoff === "preparing" && lp.confirmId === null
                                Layout.fillWidth: true
                                role: "small"; size: lp.fsSub; color: ap.cyan
                                text: qsTr("Готуємо приставку, грати буде %1. Гра тут зупиниться за кілька секунд.").arg(lp.api ? lp.api.handoffTo : "")
                            }
                            ApButton {
                                visible: !!lp.api && lp.api.handoff === "preparing" && lp.confirmId === null
                                small: true; ghost: true
                                focusPolicy: Qt.StrongFocus
                                text: qsTr("Скасувати")
                                onClicked: lp.api.cancelHandoff()
                            }
                            ApText {
                                visible: !!lp.api && lp.api.handoff === "" && lp.handoffTo().length === 0
                                Layout.fillWidth: true
                                role: "small"; size: lp.fsSub; color: ap.gold
                                text: qsTr("Друг має дивитись твою трансляцію: почни її і запроси друга в розділі «Трансляція».")
                            }
                            Repeater {
                                model: lp.api && (lp.api.handoff === "" || lp.confirmId !== null) ? lp.handoffTo() : []
                                ApRow {
                                    id: fr
                                    required property var modelData
                                    readonly property bool asking: lp.confirmId === modelData.id
                                    title: modelData.name
                                    subtitle: asking ? qsTr("натисни ще раз, щоб передати") : qsTr("дивиться трансляцію")
                                    subColor: asking ? ap.gold : ap.faint
                                    titleSize: lp.fsBody; subSize: lp.fsSub
                                    hairline: true
                                    ApButton {
                                        small: true
                                        ghost: !fr.asking
                                        focusPolicy: Qt.StrongFocus
                                        text: fr.asking ? qsTr("Так, передати") : qsTr("Передати")
                                        onClicked: {
                                            if (lp.confirmId === modelData.id) { confirmTimer.stop(); lp.confirmId = null; lp.api.handoffFull(modelData.id); }
                                            else { lp.confirmId = modelData.id; confirmTimer.restart(); lp.api.prepareHandoff(modelData.id); }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // коротке повідомлення про дію
                Text {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    text: lp.note
                    opacity: lp.note !== "" ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: ap.tPage } }
                    wrapMode: Text.WordWrap
                    font.family: ap.body; font.pixelSize: lp.fsSub; font.weight: Font.Medium
                    color: ap.ok
                }
            }
        }
    }

    // ── підпис розділу (великими літерами), однаковий відступ скрізь ──
    component Cap: ApText {
        role: "cap"
        size: lp.fsCap
        Layout.bottomMargin: 8
    }
    // ── фішка стану трохи більша, ніж типова (читається з дивана) ──
    component Chip: ApChip {
        textSize: lp.fsSub
        implicitHeight: 30
    }

    // ── глядач: ім'я й стан ліворуч, праворуч три кнопки однакової ширини, у всіх рядках на тих самих місцях ──
    component ViewerRow: Item {
        id: vrow
        property var v: ({})
        Layout.fillWidth: true
        implicitHeight: Math.max(54, names.implicitHeight + 16)
        readonly property bool camSlot: lp.camCol
        readonly property bool camOk: camSlot && (v.cam === true || v.camBlocked === true)
        Column {
            id: names
            anchors { left: parent.left; right: btns.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 3
            Text {
                width: parent.width
                text: vrow.v.name || ""
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font.family: ap.body; font.weight: Font.Medium; font.pixelSize: lp.fsBody
                color: ap.ink
            }
            Text {
                width: parent.width
                text: (vrow.v.role === "helper" ? qsTr("керує твоєю грою") : vrow.v.speaking ? qsTr("говорить") : vrow.v.friend === true ? qsTr("друг")
                       : vrow.v.friend === false ? qsTr("за посиланням") : qsTr("дивиться"))
                      + (vrow.v.muted ? qsTr(", без звуку") : "")
                elide: Text.ElideRight
                font.family: ap.body; font.pixelSize: lp.fsSub
                color: vrow.v.role === "helper" ? ap.cyan : vrow.v.speaking ? ap.ok : ap.faint
            }
        }
        Row {
            id: btns
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            ApButton {
                visible: !!lp.api && lp.api.canMute
                width: lp.vbW; solo: true
                small: true; ghost: true
                focusPolicy: Qt.StrongFocus
                text: vrow.v.muted ? qsTr("Чути") : qsTr("Без звуку")
                onClicked: lp.api.muteViewer(vrow.v.id, !vrow.v.muted)
            }
            ApButton {   // місце для камери є в кожному рядку, щоб кнопки стояли рівними стовпчиками
                visible: vrow.camSlot
                opacity: vrow.camOk ? 1 : 0
                enabled: vrow.camOk
                width: lp.vbW; solo: true
                small: true; ghost: true
                focusPolicy: Qt.StrongFocus
                text: vrow.v.camBlocked ? qsTr("Дати камеру") : qsTr("Без камери")
                onClicked: lp.api.blockCam(vrow.v.id, !vrow.v.camBlocked)
            }
            ApButton {
                width: lp.vbW; solo: true
                small: true; ghost: true
                focusPolicy: Qt.StrongFocus
                text: qsTr("Прибрати")
                onClicked: { lp.api.removeViewer(vrow.v.id); lp.say(qsTr("%1 більше не дивиться").arg(vrow.v.name)); }
            }
        }
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: ap.hair }
    }

    // ── повідомлення чату: ім'я кольором акценту, текст; свої праворуч, системні — блідим рядком ──
    component ChatBubble: Item {
        id: cb
        property var m: ({})
        implicitHeight: m.system ? sys.implicitHeight + 2 : bubble.height
        Text {
            id: sys
            visible: !!cb.m.system
            width: parent.width
            text: cb.m.text || ""
            wrapMode: Text.WordWrap
            font.family: ap.body; font.pixelSize: 13; font.italic: true
            color: ap.faint
        }
        Rectangle {
            id: bubble
            visible: !cb.m.system
            readonly property real maxW: cb.width * 0.86
            width: Math.min(maxW, Math.max(nameT.implicitWidth, textT.implicitWidth, cb.m.image ? 320 : 0) + 24)
            height: bubCol.implicitHeight + 14
            x: cb.m.mine ? cb.width - width : 0
            radius: 12
            color: cb.m.mine ? "#33ff6a6a" : ap.glass
            border.width: 1; border.color: cb.m.mine ? "#55ff6a6a" : ap.cardEdge
            Column {
                id: bubCol
                x: 12; y: 7
                width: bubble.width - 24
                spacing: 2
                Text {
                    id: nameT
                    visible: !cb.m.mine
                    text: (cb.m.name || "") + (cb.m.ts ? "  " + lp.timeOf(cb.m.ts) : "")
                    font.family: ap.body; font.pixelSize: 13; font.weight: Font.DemiBold
                    color: ap.accentA
                }
                Image {   // 14.12: картинка від глядача (знімок екрана з наводкою)
                    visible: !!cb.m.image
                    source: cb.m.image || ""
                    width: Math.min(bubble.maxW - 24, 320)
                    height: status === Image.Ready && sourceSize.width > 0 ? width * sourceSize.height / sourceSize.width : (visible ? width * 9 / 16 : 0)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Qt.openUrlExternally(cb.m.image) }
                }
                Text {
                    id: textT
                    visible: text !== ""
                    width: Math.min(implicitWidth, bubble.maxW - 24)
                    text: cb.m.text || ""
                    wrapMode: Text.Wrap
                    font.family: ap.body; font.pixelSize: lp.fsSub + 1
                    color: ap.ink
                }
            }
        }
    }

    // ── гучність: підпис, повзунок, відсотки ──
    component VolumeRow: RowLayout {
        id: vr
        property string label
        property int value: 100
        property int maxValue: 100
        signal moved(int v)
        Layout.fillWidth: true
        Layout.leftMargin: 14
        Layout.topMargin: 2
        Layout.bottomMargin: 6
        spacing: 12
        ApText { role: "small"; size: lp.fsSub; text: vr.label }
        Slider {
            id: vs
            Layout.fillWidth: true
            from: 0; to: vr.maxValue; stepSize: 5
            value: vr.value
            focusPolicy: Qt.StrongFocus
            activeFocusOnTab: true
            onMoved: vr.moved(Math.round(value))
            background: Rectangle {
                x: vs.leftPadding
                y: vs.topPadding + vs.availableHeight / 2 - height / 2
                width: vs.availableWidth
                height: 2
                color: "#40ffffff"
                Rectangle { width: vs.visualPosition * parent.width; height: parent.height; color: ap.ink }
            }
            handle: Rectangle {
                x: vs.leftPadding + vs.visualPosition * (vs.availableWidth - width)
                y: vs.topPadding + vs.availableHeight / 2 - height / 2
                width: 14; height: 14; radius: 7
                color: ap.ink
                border.width: vs.visualFocus ? 2 : 0
                border.color: ap.cyan
            }
        }
        ApChip { text: Math.round(vs.value) + "%" }
    }

    // ── звук гри для глядачів: до ефіру — для старту, в ефірі — одразу ──
    component SoundOpt: ApOpt {
        id: so
        radio: false
        textSize: lp.fsBody; subSize: lp.fsSub
        readonly property bool on: lp.api && lp.api.on ? lp.api.gameAudio : lp.startAudio
        text: qsTr("Звук гри")
        sub: on ? qsTr("глядачі чують гру і твій голос") : qsTr("глядачі чують лише твій голос")
        checked: on
        onClicked: lp.toggleAudio()
        ApSwitch { activeFocusOnTab: false; checked: so.on; onToggled: lp.toggleAudio() }
    }

    // ── 159: хто бачить трансляцію: усі друзі, вибрані друзі або всі з посиланням ──
    // Друзям, яким видно ефір, він сам з'являється в програмі (вкладка «Друзі», «Дивитись») і приходить повідомленням у боті.
    // 190.1: три варіанти — кнопки однакової ширини в один рядок, друзі — сіткою по 3.
    component Audience: ColumnLayout {
        id: au
        visible: !!lp.api && lp.api.canAudience
        Layout.fillWidth: true
        spacing: 0
        readonly property string acc: lp.api ? lp.api.access : "friends"
        readonly property var ids: lp.api ? lp.api.allowedFriends : []
        // «вибрані» — коли список не порожній, або людина щойно обрала цей варіант (ще нікого не позначила)
        property bool picking: false
        readonly property bool chosen: acc === "friends" && (ids.length > 0 || picking)
        readonly property real cellW: Math.floor((width - 20) / 3)
        function has(id) { for (let i = 0; i < ids.length; i++) if (Number(ids[i]) === Number(id)) return true; return false; }
        function toggle(id) {
            const out = [];
            for (let i = 0; i < ids.length; i++) if (Number(ids[i]) !== Number(id)) out.push(Number(ids[i]));
            if (!has(id)) out.push(Number(id));
            lp.api.setAudience("friends", out);
            if (!out.length) picking = true;
        }
        Cap { text: qsTr("Хто бачить") }
        GridLayout {
            Layout.fillWidth: true
            columns: 3
            columnSpacing: 10
            ApButton { Layout.preferredWidth: au.cellW; small: true; ghost: !(au.acc === "friends" && !au.chosen); focusPolicy: Qt.StrongFocus; text: qsTr("Усі друзі")
                       onClicked: { au.picking = false; lp.api.setAudience("friends", []); } }
            ApButton { Layout.preferredWidth: au.cellW; small: true; ghost: !au.chosen; focusPolicy: Qt.StrongFocus; text: qsTr("Вибрані")
                       onClicked: { au.picking = true; if (au.acc !== "friends") lp.api.setAudience("friends", au.ids); } }
            ApButton { Layout.preferredWidth: au.cellW; small: true; ghost: au.acc !== "link"; focusPolicy: Qt.StrongFocus; text: qsTr("Посилання")
                       onClicked: { au.picking = false; lp.api.setAudience("link", []); } }
        }
        ApText {
            Layout.fillWidth: true
            Layout.topMargin: 10
            size: lp.fsSub
            role: "small"
            text: au.acc === "link" ? qsTr("Бачить кожен, у кого є посилання: воно відкривається в будь-якому браузері.")
                : au.chosen ? qsTr("Познач, кому показувати ефір:")
                : qsTr("Ефір з'явиться в усіх друзів у програмі, а сповіщення прийде в боті.")
        }
        GridLayout {
            visible: au.chosen
            Layout.fillWidth: true
            Layout.topMargin: 10
            columns: 3
            columnSpacing: 10
            rowSpacing: 10
            Repeater {
                model: au.chosen && lp.api ? lp.api.friends : []
                ApButton {
                    required property var modelData
                    Layout.preferredWidth: au.cellW
                    small: true
                    ghost: !au.has(modelData.id)
                    focusPolicy: Qt.StrongFocus
                    text: (au.has(modelData.id) ? "✓ " : "+ ") + modelData.name
                    onClicked: au.toggle(modelData.id)
                }
            }
        }
        ApText {
            visible: au.chosen && !!lp.api && lp.api.friends.length === 0
            Layout.fillWidth: true
            Layout.topMargin: 6
            size: lp.fsSub
            role: "small"
            text: qsTr("Друзів ще немає: додай їх у головному вікні, вкладка «Друзі».")
        }
    }

    // ── 186: ефір для всіх у AnyPlay і що можуть глядачі (до старту й під час ефіру) ──
    // «Для всіх у AnyPlay»: у кожного, хто відкрив програму, на головній з'являється тиха плашка «В ефірі … Дивитись».
    component Rules: ColumnLayout {
        id: ru
        visible: !!lp.api && lp.api.canRules
        Layout.fillWidth: true
        spacing: 0
        Cap { text: qsTr("Що можуть глядачі") }
        ApOpt {
            radio: false
            textSize: lp.fsBody; subSize: lp.fsSub
            text: qsTr("Для всіх у AnyPlay")
            sub: lp.api && lp.api.publicLive ? qsTr("ефір бачать на головній усі в AnyPlay") : qsTr("вимкнено: лише ті, кого ти обрав")
            checked: !!lp.api && lp.api.publicLive
            onClicked: lp.api.setPublicLive(!lp.api.publicLive)
            ApSwitch { activeFocusOnTab: false; checked: !!lp.api && lp.api.publicLive; onToggled: lp.api.setPublicLive(!lp.api.publicLive) }
        }
        ApOpt {
            radio: false
            textSize: lp.fsBody; subSize: lp.fsSub
            text: qsTr("Говорити")
            sub: lp.api && lp.api.allowMic ? qsTr("глядачі вмикають мікрофон і говорять з тобою") : qsTr("вимкнено: чути лише тебе")
            checked: !!lp.api && lp.api.allowMic
            onClicked: lp.api.setAllowMic(!lp.api.allowMic)
            ApSwitch { activeFocusOnTab: false; checked: !!lp.api && lp.api.allowMic; onToggled: lp.api.setAllowMic(!lp.api.allowMic) }
        }
        ApOpt {
            radio: false
            textSize: lp.fsBody; subSize: lp.fsSub
            text: qsTr("Писати в чат")
            sub: lp.api && lp.api.allowChat ? qsTr("повідомлення й картинки від глядачів") : qsTr("вимкнено: пишеш лише ти")
            checked: !!lp.api && lp.api.allowChat
            onClicked: lp.api.setAllowChat(!lp.api.allowChat)
            ApSwitch { activeFocusOnTab: false; checked: !!lp.api && lp.api.allowChat; onToggled: lp.api.setAllowChat(!lp.api.allowChat) }
        }
        ApOpt {
            visible: !!lp.api && lp.api.canCams
            radio: false
            textSize: lp.fsBody; subSize: lp.fsSub
            text: qsTr("Вмикати камери")
            sub: lp.api && lp.api.allowCam ? qsTr("обличчя друзів у кружечках поверх гри") : qsTr("вимкнено: камера лише в тебе")
            checked: !!lp.api && lp.api.allowCam
            onClicked: lp.api.setAllowCam(!lp.api.allowCam)
            ApSwitch { activeFocusOnTab: false; checked: !!lp.api && lp.api.allowCam; onToggled: lp.api.setAllowCam(!lp.api.allowCam) }
        }
    }

    // ── «Відео для всіх браузерів»: гра в H.264, щоб відео відкривалось будь-де (діє з наступного підключення гри) ──
    component CompatOpt: ColumnLayout {
        visible: !!lp.api && lp.api.canCompat
        Layout.fillWidth: true
        spacing: 0
        ApOpt {
            radio: false
            textSize: lp.fsBody; subSize: lp.fsSub
            text: qsTr("Відео для всіх браузерів")
            sub: lp.api && lp.api.compatVideo
                ? qsTr("гра йде у форматі H.264: відео відкривається будь-де, але в тебе картинка трохи менш чітка за тієї самої швидкості")
                : qsTr("вимкнено: формат від приставки без змін, у тебе найчіткіша картинка")
            checked: !!lp.api && lp.api.compatVideo
            onClicked: lp.api.setCompatVideo(!lp.api.compatVideo)
            ApSwitch { activeFocusOnTab: false; checked: !!lp.api && lp.api.compatVideo; onToggled: lp.api.setCompatVideo(!lp.api.compatVideo) }
        }
        ApText {
            visible: !!lp.api && lp.api.compatPending
            Layout.fillWidth: true
            Layout.topMargin: 6
            role: "small"; color: ap.gold
            text: qsTr("Почне діяти після перепідключення гри (5–10 секунд, прогрес не зникне). Ефір і посилання збережуться, глядачі зачекають.")
        }
        ApButton {
            visible: !!lp.api && lp.api.compatPending
            Layout.topMargin: 8
            small: true; ghost: true
            focusPolicy: Qt.StrongFocus
            text: qsTr("Перепідключити гру зараз")
            onClicked: lp.reconnectGame()
        }
    }

    // ── що вміє трансляція (коли ще не почали): рядок з назвою і підписом ──
    component Feature: ApRow {
        property string sub
        title: ""
        subtitle: sub
        titleSize: ap.fsBody
    }

    // ── картка варіанта допомоги: назва, пояснення, чесна примітка, далі вміст (друзі з кнопками) ──
    component HelpCard: ApCard {
        id: hc
        property string lead
        property string hint
        Layout.preferredWidth: lp.wide ? Math.floor((lp.w - 20) / 2) : lp.w
        Layout.maximumWidth: Layout.preferredWidth
        Layout.alignment: Qt.AlignTop
        padding: 18
        spacing: 8
        ApText { Layout.fillWidth: true; role: "body"; size: lp.fsBody - 1; text: hc.lead }
        ApText { Layout.fillWidth: true; role: "small"; size: lp.fsSub - 1; text: hc.hint }
    }
}
