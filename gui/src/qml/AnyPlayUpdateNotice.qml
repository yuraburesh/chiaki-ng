import QtQuick
import QtQuick.Layouts

// 188: повідомлення про оновлення, як смс на телефоні: картка в куті екрана в нашому дизайні.
// Висить, доки людина не натисне «Оновити» / «Перезапустити» або «Пізніше».
//   • нова версія програми (повне оновлення): «Оновити» / «Що нового»
//   • швидке оновлення (вигляд і тексти, вже завантажене): «Перезапустити» — кілька секунд
//   • натиснули на номер версії: «Перевіряємо…», потім «У тебе найновіша версія» (сама зникає)
Item {
    id: notice
    property var updater: null
    property bool blocked: false          // гра на екрані, вхід, обов'язкове оновлення: не показуємо
    signal openFullUpdate()               // «Оновити» (вікно з прогресом показує AnyPlayUpdateDialog)

    AnyPlayStyle { id: ap }

    readonly property var u: updater
    readonly property bool busy: !!u && (u.phase === "downloading" || u.phase === "verifying" || u.phase === "installing")
    property string result: ""            // latest | error — результат перевірки з натиску на версію
    readonly property string mode: {
        if (!u || blocked) return "";
        if (u.supported && u.available && !u.dismissed && !busy) return "full";
        if (u.patchReady && !u.patchDismissed) return "patch";
        if (u.checking) return "checking";
        return result;
    }
    // останній непорожній вміст лишається під час згасання
    property string shown: ""
    onModeChanged: if (mode !== "") shown = mode

    function showResult(kind) { result = kind; resultTimer.restart(); }
    Timer { id: resultTimer; interval: 5000; onTriggered: notice.result = "" }
    Connections {
        target: notice.u
        function onCheckResult(kind) { notice.showResult(kind); }
    }

    width: Math.min(400, parent ? parent.width - 40 : 400)
    height: card.height
    visible: opacity > 0.01
    opacity: mode !== "" ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: ap.tPage } }
    transform: Translate {
        x: notice.mode !== "" ? 0 : 24
        Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }

    readonly property string title: {
        switch (shown) {
        case "full": return u ? qsTr("Вийшла нова версія AnyPlay %1").arg(u.build) : "";
        case "patch": return u ? qsTr("Готове оновлення AnyPlay %1").arg(u.currentBuild + "." + u.patchLevel) : "";
        case "checking": return qsTr("Перевіряємо оновлення…");
        case "latest": return qsTr("У тебе найновіша версія");
        case "error": return qsTr("Не вдалося перевірити оновлення");
        }
        return "";
    }
    readonly property string body: {
        if (!u) return "";
        switch (shown) {
        case "full":
            if (u.notes !== "") return u.notes;
            return qsTr("Оновлення займе хвилину: AnyPlay закриється і відкриється сам. Вхід і броні збережуться.");
        case "patch":
            return (u.patchNotes !== "" ? u.patchNotes + "\n" : "")
                + qsTr("Вже завантажено. Перезапуск займе кілька секунд.");
        case "checking": return qsTr("Зараз у тебе версія %1.").arg(u.versionText);
        case "latest": return qsTr("Версія %1. Щойно вийде нова, тут з'явиться повідомлення.").arg(u.versionText);
        case "error": return qsTr("Перевір інтернет і натисни на номер версії ще раз.");
        }
        return "";
    }
    readonly property bool sticky: shown === "full" || shown === "patch"

    // тінь
    Rectangle {
        anchors.fill: card
        anchors.topMargin: 6
        anchors.margins: -2
        radius: card.radius + 2
        color: ap.shadow
        opacity: 0.8
    }
    Rectangle {
        id: card
        width: parent.width
        height: col.implicitHeight + 32
        radius: 18
        color: ap.dialog
        border.color: notice.sticky ? Qt.rgba(1, 0.42, 0.42, 0.55) : ap.edgeHi
        Rectangle {   // смужка заходу сонця зліва, як у сповіщеннях програми
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 12 }
            width: 3; radius: 1.5
            visible: notice.sticky
            gradient: Gradient { GradientStop { position: 0; color: ap.accentA } GradientStop { position: 1; color: ap.accentB } }
        }
        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16; leftMargin: 26 }
            spacing: 6
            RowLayout {   // шапка, як у смс: значок, «ANYPLAY», «зараз», хрестик
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    Layout.preferredWidth: 22; Layout.preferredHeight: 22
                    radius: 6
                    clip: true
                    color: "transparent"
                    Image {
                        anchors.fill: parent
                        source: "qrc:/icons/anyplay-icon.png"
                        fillMode: Image.PreserveAspectCrop
                        smooth: true; mipmap: true
                    }
                }
                Text {
                    text: "ANYPLAY"
                    font.family: ap.display; font.weight: Font.DemiBold; font.pixelSize: 12; font.letterSpacing: 2
                    color: ap.faint
                }
                Text {
                    text: notice.shown === "checking" ? "" : qsTr("зараз")
                    font.family: ap.body; font.pixelSize: 12
                    color: ap.faint
                }
                Item { Layout.fillWidth: true }
                Rectangle {   // закрити: те саме, що «Пізніше»
                    visible: notice.sticky
                    Layout.preferredWidth: 26; Layout.preferredHeight: 26
                    radius: 13
                    color: closeArea.containsMouse ? ap.glassHi : "transparent"
                    Text { anchors.centerIn: parent; text: "✕"; color: closeArea.containsMouse ? ap.ink : ap.faint; font.pixelSize: 12 }
                    MouseArea { id: closeArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: notice.later() }
                }
                Item {   // крутилка під час перевірки
                    visible: notice.shown === "checking"
                    Layout.preferredWidth: 18; Layout.preferredHeight: 18
                    Rectangle {
                        anchors.fill: parent
                        radius: 9
                        color: "transparent"
                        border.width: 2; border.color: ap.hair
                    }
                    Rectangle {
                        width: 6; height: 6; radius: 3
                        color: ap.accent
                        x: 6; y: -1
                    }
                    RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: notice.shown === "checking" && notice.visible }
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 2
                text: notice.title
                wrapMode: Text.WordWrap
                font.family: ap.body; font.weight: Font.DemiBold; font.pixelSize: 16
                color: notice.shown === "error" ? ap.bad : notice.shown === "latest" ? ap.ok : ap.ink
            }
            Text {
                Layout.fillWidth: true
                text: notice.body
                wrapMode: Text.WordWrap
                maximumLineCount: 4
                elide: Text.ElideRight
                lineHeight: 1.15
                font.family: ap.body; font.pixelSize: 14
                color: ap.mute
            }
            RowLayout {
                visible: notice.sticky
                Layout.fillWidth: true
                Layout.topMargin: 8
                spacing: 10
                ApButton {
                    id: mainBtn
                    small: true
                    text: notice.shown === "patch" ? qsTr("Перезапустити") : qsTr("Оновити зараз")
                    onClicked: notice.primary()
                }
                ApButton {
                    small: true; ghost: true
                    text: notice.shown === "full" && !!notice.u && notice.u.notes !== "" ? qsTr("Що нового") : qsTr("Пізніше")
                    onClicked: notice.shown === "full" && notice.u.notes !== "" ? notice.u.show() : notice.later()
                }
                Item { Layout.fillWidth: true }
            }
        }
        MouseArea {   // натиск по результату перевірки — сховати одразу
            anchors.fill: parent
            visible: !notice.sticky
            onClicked: { resultTimer.stop(); notice.result = ""; }
        }
    }

    function primary() {
        if (shown === "patch") { u.restartToApply(); return; }
        notice.openFullUpdate();
    }
    function later() {
        if (shown === "patch") u.patchLater(); else u.later();
    }
}
