// AnyPlay 159: вікно підтвердження в єдиному дизайні (замість сірого вікна оригінального chiaki-ng).
// Той самий інтерфейс, що й раніше: title, text, callback, rejectCallback, restoreFocusItem, open(), accept(), reject().
// Enter або ✕ на геймпаді — «Так», Esc або ○ — «Ні». Клік повз вікно нічого не робить (питання треба відповісти).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Popup {
    id: dialog
    property string title: ""
    property string text: ""
    property var callback
    property var rejectCallback
    property bool newDialogOpen: false
    property Item restoreFocusItem
    // небезпечна дія (вийти, видалити, завершити): «Так» червоним контуром
    readonly property bool danger: /вийти|видалити|завершити|скасувати|зупинити/i.test(title + " " + text)

    signal accepted()
    signal rejected()

    AnyPlayStyle { id: ap }

    // 169: Overlay.overlay ще не готовий, коли вікно створюється, і тоді діалог ліпився в лівий верхній кут
    // без затемнення. Прив'язуємось до головного елемента (як RemindDialog) і самі ставимо по центру.
    parent: root
    width: Math.min(root.width - 40, 480)
    x: Math.round((root.width - width) / 2)
    y: Math.round((root.height - height) / 2)
    modal: true
    focus: true
    closePolicy: Popup.NoAutoClose
    padding: 0

    Overlay.modal: Rectangle { color: ap.veil }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: ap.tPage }
        NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: ap.tPage; easing.type: Easing.OutCubic }
    }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: ap.tPress } }

    function accept() { newDialogOpen = true; close(); restoreFocus(); accepted(); if (callback) callback(); }
    function reject() {
        close();
        if (rejectCallback) { newDialogOpen = true; restoreFocus(); rejected(); rejectCallback(); }
        else rejected();
    }
    function restoreFocus() { if (restoreFocusItem) restoreFocusItem.forceActiveFocus(Qt.TabFocusReason); }

    onOpened: { newDialogOpen = false; (dialog.danger ? noButton : yesButton).forceActiveFocus(Qt.TabFocusReason); }
    onClosed: if (!newDialogOpen) restoreFocus()

    background: Rectangle {
        radius: ap.cardRadius
        color: ap.dialog
        border.color: ap.edge
        Rectangle {   // світла смужка вгорі (об'єм, як у скляних панелях)
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
            height: 1; color: ap.cardTop
        }
    }

    contentItem: FocusScope {
        implicitHeight: col.implicitHeight + 64
        focus: true
        Keys.onEscapePressed: dialog.reject()
        Keys.onBackPressed: dialog.reject()

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 32 }
            spacing: 12

            ApText {
                Layout.fillWidth: true
                role: "h2"
                text: dialog.title
                wrapMode: Text.WordWrap
            }
            ApText {
                Layout.fillWidth: true
                visible: dialog.text !== ""
                role: "lead"
                text: dialog.text
                wrapMode: Text.WordWrap
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 12
                spacing: 12
                Item { Layout.fillWidth: true }
                ApButton {
                    id: noButton
                    ghost: true
                    text: qsTr("Ні")
                    minWidth: 120
                    KeyNavigation.right: yesButton
                    onClicked: dialog.reject()
                }
                ApButton {
                    id: yesButton
                    danger: dialog.danger
                    text: qsTr("Так")
                    minWidth: 120
                    KeyNavigation.left: noButton
                    onClicked: dialog.accept()
                }
            }
        }
    }
}
