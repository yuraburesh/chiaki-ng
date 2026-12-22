// AnyPlay 192: увесь чат трансляції збоку, як на Twitch. Картинка гри на цей час стає вужчою (window.rightInset), тож чат
// її не закриває. Клавіші в грі: 9 — показати чи сховати, 0 — написати (Enter надсилає, Esc повертає в гру); те саме
// вмикається в меню → «Друзі й трансляція» → «Голос і чат». Поки не пишеш, усі клавіші й мишка лишаються грі.
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: sc
    property var api: null           // AnyPlayLiveApi
    property real k: 1
    property bool keys: true         // клавіші 9 і 0 вільні в розкладці гравця
    property bool typing: false
    readonly property Item field: input
    signal done()                    // дописали або передумали: ввід назад грі
    signal closeRequested()
    AnyPlayStyle { id: ap }

    color: ap.bg1
    clip: true
    Rectangle { width: 1; height: parent.height; color: ap.cardEdge }

    function hue(name) {
        let h = 0;
        for (const c of String(name)) h = (h * 31 + c.codePointAt(0)) % 360;
        return Qt.hsla(h / 360, 0.85, 0.78, 1);
    }
    function esc(t) { return String(t || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
    function hex(c) { return "#" + [c.r, c.g, c.b].map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join(""); }
    function send() {
        const t = input.text.trim();
        if (t !== "" && api) api.sendChat(t);
        input.clear();
        sc.done();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 1
        spacing: 0

        Item {
            Layout.fillWidth: true
            implicitHeight: Math.round(46 * sc.k)
            Text {
                anchors.left: parent.left; anchors.leftMargin: 14 * sc.k
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Чат")
                font.family: ap.body; font.weight: Font.DemiBold; font.pixelSize: Math.round(17 * sc.k)
                color: ap.ink
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: 14 * sc.k
                anchors.verticalCenter: parent.verticalCenter
                text: sc.api ? qsTr("Глядачів: %1").arg(sc.api.viewers.length) : ""
                font.family: ap.body; font.pixelSize: Math.round(13 * sc.k)
                color: ap.faint
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: ap.hair }
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: 14 * sc.k
            Layout.rightMargin: 10 * sc.k
            clip: true
            interactive: sc.typing
            spacing: Math.round(7 * sc.k)
            topMargin: 10 * sc.k; bottomMargin: 10 * sc.k
            verticalLayoutDirection: ListView.TopToBottom
            model: sc.api ? sc.api.chat : []
            // щойно з'явився рядок або змінилась висота — завжди найновіше внизу (поки пишеш, можна гортати)
            onCountChanged: Qt.callLater(positionViewAtEnd)
            onHeightChanged: Qt.callLater(positionViewAtEnd)
            onContentHeightChanged: if (!moving && !dragging) Qt.callLater(positionViewAtEnd)
            delegate: Column {
                id: row
                required property var modelData
                readonly property bool sys: modelData.system === true
                width: list.width
                spacing: 4 * sc.k
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    textFormat: Text.StyledText
                    text: row.sys ? sc.esc(row.modelData.text)
                        : "<b><font color=\"" + sc.hex(sc.hue(row.modelData.name)) + "\">" + sc.esc(row.modelData.mine ? qsTr("Я") : row.modelData.name) + "</font></b>: " + sc.esc(row.modelData.text)
                    font.family: ap.body; font.italic: row.sys
                    font.pixelSize: Math.round((row.sys ? 13 : 15) * sc.k)
                    lineHeight: 1.12
                    color: row.sys ? ap.faint : ap.ink
                }
                Image {
                    visible: !!row.modelData.image
                    source: row.modelData.image || ""
                    width: parent.width
                    height: visible ? (status === Image.Ready && sourceSize.width > 0 ? Math.min(width * sourceSize.height / sourceSize.width, 220 * sc.k) : 120 * sc.k) : 0
                    fillMode: Image.PreserveAspectFit; horizontalAlignment: Image.AlignLeft
                    asynchronous: true; cache: true
                }
            }
            Text {
                visible: list.count === 0
                anchors.centerIn: parent
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: qsTr("Повідомлень ще немає.")
                font.family: ap.body; font.pixelSize: Math.round(14 * sc.k)
                color: ap.faint
            }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: ap.hair }
        Item {
            Layout.fillWidth: true
            implicitHeight: Math.round((sc.typing ? 92 : 58) * sc.k)
            Rectangle {
                id: box
                x: 10 * sc.k; y: 9 * sc.k
                width: parent.width - 20 * sc.k; height: Math.round(40 * sc.k)
                radius: 8 * sc.k
                color: ap.glass
                border.width: sc.typing ? 2 : 1
                border.color: sc.typing ? ap.cyan : ap.edge
                TextInput {
                    id: input
                    anchors.fill: parent
                    anchors.leftMargin: 12 * sc.k; anchors.rightMargin: 12 * sc.k
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    enabled: sc.typing
                    maximumLength: 300
                    font.family: ap.body; font.pixelSize: Math.round(15 * sc.k)
                    color: ap.ink; selectionColor: ap.accentA
                    onAccepted: sc.send()
                    Keys.onEscapePressed: { input.clear(); sc.done(); }
                }
                Text {
                    visible: input.text === "" && !input.preeditText
                    anchors.fill: input
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    text: sc.typing || !sc.keys ? qsTr("Написати глядачам…") : qsTr("0: написати, 9: сховати чат")
                    font.family: ap.body; font.pixelSize: Math.round(14 * sc.k)
                    color: ap.faint
                }
            }
            Text {
                visible: sc.typing
                anchors.top: box.bottom; anchors.topMargin: 9 * sc.k
                x: 14 * sc.k; width: parent.width - 28 * sc.k
                elide: Text.ElideRight
                text: qsTr("Enter: надіслати, Esc: назад у гру")
                font.family: ap.body; font.pixelSize: Math.round(13 * sc.k)
                color: ap.mute
            }
        }
    }
}
