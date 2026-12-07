// AnyPlay 164: меню акаунтів під аватаром угорі (як у Steam) — перемкнутись, додати акаунт, профіль, вийти.
import QtQuick
import QtQuick.Controls

Popup {
    id: menu
    property var cloud: null
    property bool overGame: false
    signal openProfile()
    signal askLogout()
    signal switched()
    width: 300
    padding: 10
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
    AnyPlayStyle { id: ap }
    background: Rectangle { radius: ap.cardRadius; color: ap.dialog; border.color: ap.edge }
    onOpened: if (cloud) cloud.loadProfile()

    contentItem: Column {
        spacing: 4
        Repeater {
            model: menu.cloud ? menu.cloud.accounts : []
            Rectangle {
                id: row
                required property var modelData
                width: menu.availableWidth
                height: 54
                radius: ap.radius
                color: modelData.current ? "#2e1a3a" : (area.containsMouse ? ap.glassHi : "transparent")
                opacity: !modelData.current && menu.overGame ? 0.5 : 1
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !row.modelData.current && !menu.overGame   // під час гри акаунт не міняють
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { menu.close(); menu.cloud.switchAccount(row.modelData.id); menu.switched(); }
                }
                ApAvatar {
                    id: av
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    size: 36
                    ring: row.modelData.current
                    source: row.modelData.avatar || ""
                    name: row.modelData.name || ""
                }
                Column {
                    anchors { left: av.right; leftMargin: 12; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 1
                    Text { width: parent.width; text: row.modelData.name || "?"; color: ap.ink; font.family: ap.body; font.pixelSize: 14; elide: Text.ElideRight }
                    Text {
                        width: parent.width
                        text: row.modelData.current ? qsTr("зараз тут") : (row.modelData.login ? "@" + row.modelData.login : qsTr("перейти"))
                        color: row.modelData.current ? ap.cyan : ap.mute
                        font.family: ap.body; font.pixelSize: 12; elide: Text.ElideRight
                    }
                }
            }
        }
        Rectangle { width: menu.availableWidth; height: 1; color: ap.edge; visible: menu.cloud && menu.cloud.accounts.length > 0 }
        MenuRow { text: qsTr("Мій профіль"); onClicked: { menu.close(); menu.openProfile(); } }
        MenuRow { text: qsTr("+ Додати акаунт"); enabled: !menu.overGame; onClicked: { menu.close(); menu.cloud.addAccount(); } }
        MenuRow { text: qsTr("Вийти з цього акаунта"); danger: true; enabled: !menu.overGame; onClicked: { menu.close(); menu.askLogout(); } }
    }

    component MenuRow: Rectangle {
        id: mr
        property string text
        property bool danger: false
        signal clicked()
        width: menu.availableWidth
        height: 42
        radius: ap.radius
        color: ma.containsMouse && enabled ? ap.glassHi : "transparent"
        opacity: enabled ? 1 : 0.45
        Text {
            x: 14; anchors.verticalCenter: parent.verticalCenter
            text: mr.text
            color: mr.danger ? ap.bad : ap.ink
            font.family: ap.body; font.pixelSize: 14
        }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; enabled: mr.enabled; cursorShape: Qt.PointingHandCursor; onClicked: mr.clicked() }
    }
}
