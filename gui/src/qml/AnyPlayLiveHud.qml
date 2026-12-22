// AnyPlay 116: трансляція для друзів під час гри — лише в чорних смугах над і під кадром (або тонко біля краю, коли
// смуг немає), у стилі AnyPlayHud. Гру не перекриває і нічого не робить, поки трансляція вимкнена.
//   Угорі праворуч: «ЕФІР 3 глядачі», хто говорить; пауза — золотим. Поки керує друг — замість цього блакитне
//   «КЕРУЄ ДРУГ Андрій | Забрати: F8».
//   Праворуч посередині: до 6 останніх повідомлень чату, як на Twitch (там у грі немає ні карти, ні підказок), кожне
//   ~20 с, далі згасає; коли чат виведено на екран усім — хвилину. Відкрито чат збоку (AnyPlayLiveSide) — тут порожньо.
//   Згорнуто (меню → «Друзі й трансляція» → «Голос і чат» → «Чат під час гри»): лише «ЧАТ 2 нових».
// Легко для гри: жодних шарів і шейдерів, анімації opacity / transform, один таймер раз на секунду, лише поки є рядки.
// Події для короткої підказки вгорі (пауза, керування повернулось) — сигналом notice (StreamView показує в anyplayHud).
import QtQuick
import QtCore

Item {
    id: lh
    property var api: null                 // AnyPlayLiveApi
    property bool fits: true               // відео вписане з чорними смугами
    property real k: 1
    property bool hidden: false            // відкрите меню: ховаємо все
    property bool sideOpen: false          // 192: увесь чат відкрито збоку
    signal notice(string label, string text, int ms)
    AnyPlayStyle { id: ap }

    readonly property bool active: !!api && api.available && (api.on || api.friendControls || talk)
    // 14.12: підтримка AnyPlay пише чи говорить під час гри (адмін дивиться гру): плашка «Підтримка» і чат
    readonly property bool talk: !!api && api.adminTalk === true && !api.on && !api.friendControls

    // ── налаштування «Чат під час гри» (те саме, що в AnyPlayLivePanel; перечитуємо, коли закрилось меню) ──
    Settings { id: prefs; category: "anyplay" }
    property bool chatInGame: true
    function readPrefs() { const v = prefs.value("liveChatInGame", true); chatInGame = v === true || v === "true"; }
    onHiddenChanged: if (!hidden) readPrefs()
    Component.onCompleted: { readPrefs(); markSeen(); }

    // ── геометрія смуг (як у AnyPlayHud) ──
    readonly property real band: fits ? Math.max(0, (height - width * 9 / 16) / 2) : 0
    readonly property real lineH0: 26
    readonly property bool inBand: band >= lineH0 * (11 / 15) + 6
    readonly property real s: inBand ? Math.min(k, (band - 8) / lineH0) : k
    readonly property real lineH: Math.round(lineH0 * s)
    readonly property int maxLines: 6
    readonly property real margin: 14 * s

    // ── нові повідомлення чату ──
    property var seen: ({})
    function markSeen() {
        const c = api ? api.chat : [];
        for (let i = 0; i < c.length; i++) seen[c[i].id] = true;
    }
    ListModel { id: lines }
    Connections {
        target: lh.api
        ignoreUnknownSignals: true
        function onChatChanged() {
            const c = lh.api.chat;
            const now = Date.now();
            for (let i = 0; i < c.length; i++) {
                const m = c[i];
                if (lh.seen[m.id]) continue;
                lh.seen[m.id] = true;
                if (m.mine && !lh.api.chatScreen) continue;
                if (lh.sideOpen) continue;
                lines.append({ mid: String(m.id), name: m.name || "", text: m.text || "", system: !!m.system, image: m.image || "",
                               until: now + (lh.api.chatScreen && !m.system ? 60000 : m.system ? 6000 : 20000) });
            }
            while (lines.count > lh.maxLines) lines.remove(0);
            if (lh.sideOpen) lh.api.markRead();
            else if (lines.count) { lh.fresh = true; freshTimer.restart(); }
        }
        function onStateChanged() {
            const st = lh.api.state;
            // ефір сам не стає на паузу: лише чекає, коли зник інтернет чи гра перепідключається
            if (st === "reconnecting")
                lh.notice(qsTr("Трансляція"), lh.api.reason || qsTr("Немає зв'язку, ефір повернеться сам"), 4000);
            else if (st === "on" && lh.prevState === "reconnecting")
                lh.notice(qsTr("Трансляція"), qsTr("Знову в ефірі"), 2500);
            else if (st === "error" && lh.api.reason)
                lh.notice(qsTr("Трансляція"), lh.api.reason, 6000);
            lh.prevState = st;
        }
        function onMessage(text) { lh.notice(qsTr("Трансляція"), text, 5000); }
        function onFriendControlsChanged() {
            if (lh.api.friendControls)
                lh.notice(qsTr("Керування"), qsTr("Керує %1").arg(lh.api.controlBy), 3000);
            else
                lh.notice(qsTr("Керування"), qsTr("Знову в тебе"), 2500);
        }
    }
    property string prevState: ""
    property bool fresh: false             // щойно прийшло нове повідомлення (для згорнутого чату поверх гри)
    Timer { id: freshTimer; interval: 6000; onTriggered: lh.fresh = false }
    Timer {
        interval: 1000; repeat: true
        running: lines.count > 0
        onTriggered: {
            const now = Date.now();
            for (let i = lines.count - 1; i >= 0; i--)
                if (lines.get(i).until < now) lines.remove(i);
        }
    }

    // ── угорі праворуч: ефір або «керує друг» ──
    AnyPlayHud {
        id: onAir
        edge: "top"; align: "right"
        fits: lh.fits
        k: lh.k
        hidden: lh.hidden
        active: lh.active
        readonly property var speakers: lh.api ? lh.api.viewers.filter(v => v.speaking && !v.muted) : []
        toneGradient: !lh.api || (!lh.api.friendControls && lh.api.state !== "reconnecting")
        tone: lh.api && lh.api.friendControls ? ap.cyan : ap.gold
        textColor: lh.api && lh.api.friendControls ? ap.cyan : lh.api && lh.api.state === "reconnecting" ? ap.gold : ap.ink
        label: lh.api && lh.api.friendControls ? qsTr("Керує друг") : lh.talk ? qsTr("Підтримка") : lh.api && lh.api.paused ? qsTr("Пауза") : qsTr("Ефір")
        text: !lh.api ? "" : lh.api.friendControls ? lh.api.controlBy
            : lh.talk ? qsTr("AnyPlay на зв'язку")
            : lh.api.state === "reconnecting" ? qsTr("чекаю на зв'язок")
            : lh.api.state === "starting" || lh.api.state === "checking" ? qsTr("підключаю…")
            : qsTr("%1 %2").arg(lh.api.viewers.length).arg(lh.api.viewers.length === 1 ? qsTr("глядач") : lh.api.viewers.length >= 2 && lh.api.viewers.length <= 4 ? qsTr("глядачі") : qsTr("глядачів"))
              + (lh.api.likes > 0 ? "  ♥ " + lh.api.count(lh.api.likes) : "")
        detail: !lh.api ? "" : lh.api.friendControls
            ? (lh.api.takeBackKey ? qsTr("Забрати: %1").arg(lh.api.takeBackKey) : qsTr("Забрати: ` і Enter"))
            : lh.talk ? (speakers.length ? qsTr("говорить") : "")
            : lh.api.recording ? qsTr("● запис %1").arg(lh.api.clock(lh.api.recordSeconds))
            : speakers.length ? qsTr("говорить %1").arg(speakers.map(v => v.name).join(", "))
            : lh.api.speaking && lh.api.mic ? qsTr("тебе чути") : ""
    }

    // ── 190: емодзі глядачів злітають угору біля правого краю (легко: лише y й opacity, до 24 одночасно) ──
    Item {
        id: fly
        anchors.fill: parent
        visible: lh.active && !lh.hidden
        property int live: 0
        Connections {
            target: lh.api
            ignoreUnknownSignals: true
            function onReaction(emoji, count, name) {
                for (let i = 0; i < Math.min(count, 8); i++) {
                    if (fly.live >= 24) return;
                    fly.live++;
                    flyOne.createObject(fly, { emoji: emoji, delay: i * 130 });
                }
            }
        }
        Component {
            id: flyOne
            Item {
                id: e
                property string emoji
                property int delay: 0
                width: Math.round(38 * lh.k); height: width
                readonly property string src: lh.api ? lh.api.emojiSrc(emoji) : ""
                Image { anchors.fill: parent; visible: e.src !== ""; source: e.src; sourceSize.width: 128; sourceSize.height: 128; smooth: true; mipmap: true }
                Text { anchors.centerIn: parent; visible: e.src === ""; text: e.emoji; font.pixelSize: Math.round(34 * lh.k) }
                x: fly.width - Math.round((60 + Math.random() * 110) * lh.k)
                y: fly.height - lh.band - Math.round(60 * lh.k)
                opacity: 0
                SequentialAnimation {
                    running: true
                    PauseAnimation { duration: e.delay }
                    ParallelAnimation {
                        NumberAnimation { target: e; property: "y"; to: e.y - fly.height * 0.38; duration: 1700; easing.type: Easing.OutCubic }
                        NumberAnimation { target: e; property: "x"; to: e.x + (Math.random() * 60 - 30) * lh.k; duration: 1700 }
                        SequentialAnimation {
                            NumberAnimation { target: e; property: "opacity"; to: 1; duration: 180 }
                            PauseAnimation { duration: 800 }
                            NumberAnimation { target: e; property: "opacity"; to: 0; duration: 720 }
                        }
                    }
                    ScriptAction { script: { fly.live--; e.destroy(); } }
                }
            }
        }
    }

    // ── праворуч посередині: останні повідомлення ──
    onSideOpenChanged: if (sideOpen) { lines.clear(); if (api) api.markRead(); }
    Column {
        id: feed
        visible: lh.active && lh.chatInGame && !lh.sideOpen
        width: Math.round(Math.min(Math.max(lh.width * 0.27, 250 * lh.k), 460 * lh.k))
        x: lh.width - width - 14 * lh.k
        y: lh.band + (lh.height - 2 * lh.band) * 0.70 - height
        spacing: Math.round(5 * lh.k)
        opacity: lh.hidden ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 160 } }
        add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
        Repeater {
            model: lines
            ChatLine { }
        }
    }
    // згорнуто: «ЧАТ 2 нових» (у смузі — поки є непрочитані; поверх гри — 6 с після нового)
    AnyPlayHud {
        id: collapsed
        edge: "bottom"; align: "left"
        fits: lh.fits
        k: lh.k
        hidden: lh.hidden
        active: lh.active && !lh.chatInGame && !lh.sideOpen && !!lh.api && lh.api.unread > 0 && (lh.inBand || lh.fresh)
        label: qsTr("Чат")
        text: lh.api ? qsTr("%1 нових").arg(lh.api.unread) : ""
        detail: qsTr("прочитати: `")
    }

    // рядок чату: темне скло, ім'я своїм кольором, текст до 3 рядків; системні — блідим
    function hueHex(name) {
        let h = 0;
        for (const c of String(name)) h = (h * 31 + c.codePointAt(0)) % 360;
        const c2 = Qt.hsla(h / 360, 0.85, 0.78, 1);
        return "#" + [c2.r, c2.g, c2.b].map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("");
    }
    function esc(t) { return String(t || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
    component ChatLine: Item {
        id: cl
        required property string name
        required property string text
        required property bool system
        required property string image
        readonly property bool showImg: image !== ""   // 14.12: картинка від глядача (наводка) — під рядком
        readonly property real pad: 11 * lh.k
        width: Math.ceil(Math.max(msg.width, showImg ? pic.width : 0) + 2 * pad)
        height: Math.ceil(msg.implicitHeight + 10 * lh.k + (showImg ? pic.height + 5 * lh.k : 0))
        x: feed.width - width
        Rectangle {
            anchors.fill: parent
            radius: 10 * lh.k
            color: "#c4120a24"
        }
        Text {
            id: msg
            x: cl.pad; y: 5 * lh.k
            width: Math.min(implicitWidth, feed.width - 2 * cl.pad)
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            textFormat: Text.StyledText
            text: cl.system ? lh.esc(cl.text) : "<b><font color=\"" + lh.hueHex(cl.name) + "\">" + lh.esc(cl.name || qsTr("Я")) + "</font></b>: " + lh.esc(cl.text)
            font.family: ap.body; font.pixelSize: Math.round(16 * lh.k)
            font.italic: cl.system
            color: cl.system ? ap.mute : ap.ink
        }
        Image {
            id: pic
            visible: cl.showImg
            x: cl.pad; y: msg.y + msg.implicitHeight + 5 * lh.k
            source: cl.image
            height: cl.showImg ? Math.round(130 * lh.k) : 0
            width: Math.min(feed.width - 2 * cl.pad, status === Image.Ready && sourceSize.height > 0 ? height * sourceSize.width / sourceSize.height : height * 16 / 9)
            fillMode: Image.PreserveAspectFit
            horizontalAlignment: Image.AlignLeft
            asynchronous: true
            cache: true
        }
    }
}
