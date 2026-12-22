// AnyPlay 192: екран підключення до PS5 (дизайн 112). Один вигляд для всіх трьох сторінок, які людина бачить поспіль:
// AutoConnectView (PS5 прокидається), PsnView (шукаємо приставку через інтернет) і StreamView (з'єднання й перша картинка),
// тож підключення виглядає одним вікном, а не трьома різними.
// mode: loading — кільце, три кроки і «Скасувати»; error — що сталося простими словами і «На головний екран»;
//       note — спокійне повідомлення без кроків (відео вимкнено в налаштуваннях).
// step — поточний крок 1..3; since — коли людина натиснула «Грати» (мс), щоб між сторінками нічого не починалось спочатку.
import QtQuick

import org.streetpea.chiaking

FocusScope {
    id: page
    property string mode: "loading"
    property int step: 1
    property string title: ""
    property string text: ""
    property string details: ""              // дрібно під помилкою: технічна причина для підтримки
    property string extra: ""                // ще один рядок під порадою (хрестовина й тачпад, вимкнений звук)
    property bool steps: true                // показувати три кроки (на прив'язці PS5 їх немає)
    property bool canCancel: true            // «Скасувати» вже можна натиснути
    property bool cancelling: false
    property real since: Date.now()
    property int slowAfter: 20               // через стільки секунд пояснюємо, що ще працюємо
    signal cancel()
    signal home()
    AnyPlayStyle { id: ap }

    readonly property bool loading: mode === "loading"
    readonly property bool failed: mode === "error"
    readonly property real k: Math.max(0.62, Math.min(1.5, Math.min(width / 1280, height / 800)))
    property int secs: 0
    readonly property bool slow: loading && !cancelling && secs >= slowAfter
    readonly property var stepNames: [qsTr("Приставка"), qsTr("З'єднання"), qsTr("Картинка")]

    function doCancel() { if (loading && canCancel && !cancelling) page.cancel(); }
    // кнопка бере фокус лише на помилці: під час завантаження Enter, яким натиснули «Грати», не має скасувати підключення
    onFailedChanged: if (failed) homeButton.forceActiveFocus(Qt.TabFocusReason)
    Keys.onEscapePressed: failed ? page.home() : page.doCancel()

    Timer {
        interval: 500; repeat: true; triggeredOnStart: true
        running: page.visible && page.loading
        onTriggered: page.secs = Math.max(0, Math.floor((Date.now() - page.since) / 1000))
    }

    ApBackground { anchors.fill: parent }
    MouseArea {   // права кнопка миші теж скасовує (так було завжди)
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: page.doCancel()
    }

    // знак AnyPlay там само, де на всіх сторінках
    Row {
        x: Math.round(48 * page.k); y: Math.round(28 * page.k)
        spacing: 10 * page.k
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 8 * page.k; height: 30 * page.k; radius: width / 2
            gradient: Gradient { GradientStop { position: 0; color: ap.accentA } GradientStop { position: 1; color: ap.accentB } }
        }
        Text {
            text: "ANYPLAY"
            font.family: ap.display; font.weight: Font.DemiBold; font.pixelSize: 30 * page.k; font.letterSpacing: 3.5 * page.k
            color: ap.ink
        }
    }

    Column {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        // трохи вище центру: унизу порада
        y: Math.round((parent.height - height) / 2 - 8 * page.k)
        width: Math.min(parent.width - 48 * page.k, 720 * page.k)
        spacing: 0

        // ── кільце ──
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 148 * page.k; height: width
            Rectangle {   // м'яке світіння за кільцем
                anchors.centerIn: parent
                width: parent.width * 0.86; height: width; radius: width / 2
                color: page.failed ? "#1fff8f8f" : "#1aff6a8a"
                scale: 1
                SequentialAnimation on scale {
                    running: page.visible && page.loading && !page.cancelling
                    loops: Animation.Infinite
                    NumberAnimation { from: 1; to: 1.12; duration: 1100; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.12; to: 1; duration: 1100; easing.type: Easing.InOutSine }
                }
            }
            Rectangle {   // доріжка
                anchors.fill: parent
                radius: width / 2
                color: "transparent"
                border.width: Math.max(2, 5 * page.k)
                border.color: page.failed ? "#66ff8f8f" : "#1fffffff"
            }
            Canvas {   // дуга заходу сонця з хвостом, що згасає; малюється один раз, далі лише обертається
                id: arc
                anchors.fill: parent
                visible: page.loading
                opacity: page.cancelling ? 0.35 : 1
                onPaint: {
                    const c = getContext("2d");
                    c.reset();
                    const w = Math.max(2, 5 * page.k), r = (width - w) / 2, m = width / 2, n = 72, span = 1.35 * Math.PI;
                    const a = ap.accentA, b = ap.accentB;
                    c.lineWidth = w;
                    for (let i = 0; i < n; i++) {
                        const t = (i + 1) / n;
                        c.strokeStyle = Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, t * t);
                        c.beginPath();
                        c.arc(m, m, r, -Math.PI / 2 - span + span * i / n, -Math.PI / 2 - span + span * (i + 1) / n + 0.004, false);
                        c.stroke();
                    }
                    c.fillStyle = ap.accentB;
                    c.beginPath();
                    c.arc(m, w / 2, w / 2, 0, 2 * Math.PI);
                    c.fill();
                }
                onWidthChanged: requestPaint()
                RotationAnimation on rotation { from: 0; to: 360; duration: 1300; loops: Animation.Infinite; running: page.visible && page.loading }
            }
            Image {
                anchors.centerIn: parent
                width: 62 * page.k; height: width
                sourceSize: Qt.size(width * 2, height * 2)
                source: page.failed ? "qrc:/icons/ap-warning.svg" : page.mode === "note" ? "qrc:/icons/ap-play.svg"
                      : page.step === 1 ? "qrc:/icons/ap-console.svg" : page.step === 2 ? "qrc:/icons/ap-bolt.svg" : "qrc:/icons/ap-gamepad.svg"
            }
        }

        Item { width: 1; height: 26 * page.k }
        ApText {
            width: parent.width
            role: "h2"
            size: 34 * page.k
            text: page.title
            horizontalAlignment: Text.AlignHCenter
        }
        Item { width: 1; height: 8 * page.k }
        ApText {
            width: parent.width
            role: "lead"
            size: 17 * page.k
            text: page.slow ? qsTr("Цього разу трохи довше, ніж зазвичай. Не закривай програму, ми ще підключаємось.") : page.text
            horizontalAlignment: Text.AlignHCenter
            // два рядки місця завжди, щоб кнопки не стрибали, коли текст стає довшим
            height: page.loading ? Math.max(implicitHeight, 52 * page.k) : implicitHeight
        }

        // ── три кроки ──
        Item { width: 1; height: 18 * page.k; visible: stepsRow.visible }
        Row {
            id: stepsRow
            visible: page.loading && page.steps
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 12 * page.k
            Repeater {
                model: 3
                Column {
                    id: seg
                    required property int index
                    readonly property bool done: page.step > index + 1
                    readonly property bool now: page.step === index + 1
                    spacing: 9 * page.k
                    width: 156 * page.k
                    Rectangle {
                        width: parent.width; height: Math.max(3, 5 * page.k); radius: height / 2
                        color: "#1fffffff"
                        clip: true
                        Rectangle {
                            id: fill
                            height: parent.height; radius: parent.radius
                            width: seg.done ? parent.width : seg.now ? parent.width * grow.value : 0
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: ap.accentA }
                                GradientStop { position: 1; color: ap.accentB }
                            }
                        }
                        // поточний крок наповнюється дедалі повільніше й до кінця не доходить, доки крок справді не закінчиться
                        QtObject {
                            id: grow
                            property real value: 0.06
                            property NumberAnimation run: NumberAnimation {
                                target: grow; property: "value"; from: 0.06; to: 0.92; duration: 9000; easing.type: Easing.OutCubic
                                running: seg.now && page.visible && page.loading && !page.cancelling
                            }
                        }
                    }
                    Text {
                        width: parent.width
                        text: page.stepNames[seg.index]
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        font.family: ap.body; font.weight: seg.now ? Font.DemiBold : Font.Medium
                        font.pixelSize: Math.max(11, 14 * page.k)
                        color: seg.now ? ap.ink : seg.done ? ap.mute : ap.faint
                    }
                }
            }
        }

        // ── кнопка: завжди на тому самому місці ──
        Item { width: 1; height: 30 * page.k; visible: buttons.visible }
        Item {
            id: buttons
            visible: page.loading || page.failed
            width: parent.width
            readonly property real bk: Math.max(1, page.k)     // на великому екрані кнопка росте разом з усім іншим
            height: cancelButton.implicitHeight * bk
            ApButton {
                id: cancelButton
                solo: true
                ghost: true
                visible: page.loading
                anchors.horizontalCenter: parent.horizontalCenter
                minWidth: 230
                scale: buttons.bk
                transformOrigin: Item.Top
                text: page.cancelling ? qsTr("Скасовуємо…") : qsTr("Скасувати")
                enabled: page.canCancel && !page.cancelling
                onClicked: page.doCancel()
            }
            ApButton {
                id: homeButton
                solo: true
                visible: page.failed
                anchors.horizontalCenter: parent.horizontalCenter
                minWidth: 230
                scale: buttons.bk
                transformOrigin: Item.Top
                text: qsTr("На головний екран")
                onClicked: page.home()
                Keys.onEscapePressed: page.home()
            }
        }
        Item { width: 1; height: 18 * page.k; visible: detailsText.visible }
        ApText {
            id: detailsText
            visible: page.failed && page.details !== ""
            width: parent.width
            role: "small"
            size: Math.max(11, 13 * page.k)
            text: qsTr("Для підтримки: %1").arg(page.details)
            horizontalAlignment: Text.AlignHCenter
        }
    }

    // ── порада внизу ──
    Column {
        visible: page.loading && page.steps && page.height - (col.y + col.height) > height + 44 * page.k
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 30 * page.k }
        width: Math.min(parent.width - 48 * page.k, 900 * page.k)
        spacing: 6 * page.k
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10 * page.k
            ApKey {
                id: tipKey
                anchors.verticalCenter: parent.verticalCenter
                interactive: false
                size: 26 * page.k
                text: Chiaki.controllers.length ? "Create" : "`"
            }
            ApText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 900 * page.k - tipKey.width - 60 * page.k)
                role: "hint"
                size: Math.max(12, 15 * page.k)
                text: Chiaki.controllers.length ? qsTr("Тримай цю кнопку на геймпаді секунду, щоб відкрити меню гри")
                                                : qsTr("Ця клавіша під Esc відкриває меню гри")
            }
        }
        ApText {
            visible: text !== ""
            width: parent.width
            role: "small"
            size: Math.max(11, 13 * page.k)
            text: page.extra
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
