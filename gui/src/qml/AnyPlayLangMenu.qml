// AnyPlay 166: вибір мови програми (список). «Як на пристрої» — мова системи, далі за країною, інакше англійська.
import QtQuick
import QtQuick.Controls

Popup {
    id: menu
    property var i18n: Chiaki.i18n
    width: 240
    padding: 8
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
    AnyPlayStyle { id: ap }
    background: Rectangle { radius: ap.cardRadius; color: ap.dialog; border.color: ap.edge }
    contentItem: Column {
        spacing: 2
        Repeater {
            model: [{ code: "auto", name: qsTr("Як на пристрої") }].concat(menu.i18n ? menu.i18n.languages : [])
            Rectangle {
                id: row
                required property var modelData
                readonly property bool cur: menu.i18n && menu.i18n.choice === modelData.code
                width: menu.availableWidth
                height: 40
                radius: ap.radius
                color: cur ? "#2e1a3a" : (ma.containsMouse ? ap.glassHi : "transparent")
                Text {
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.name
                    color: ap.ink
                    font.family: ap.body; font.pixelSize: 14; font.weight: row.cur ? Font.DemiBold : Font.Normal
                }
                Text {
                    visible: row.cur
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    text: "✓"; color: ap.cyan; font.pixelSize: 14
                }
                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { menu.close(); menu.i18n.setChoice(row.modelData.code); }
                }
            }
        }
    }
}
