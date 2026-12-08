// AnyPlay: поле вводу (дизайн 112) — скло, тонкий край, фокус блакитною рамкою.
import QtQuick
import QtQuick.Controls

TextField {
    id: f
    AnyPlayStyle { id: ap }
    color: ap.ink
    // 167: власна підказка замість вбудованої. Стиль Material при фокусі «піднімає» підказку на рамку поля —
    // вона налазила на край і її погано видно. Вбудовану робимо прозорою, свою ховаємо, щойно є текст.
    placeholderTextColor: "transparent"
    selectionColor: "#668fe3ff"
    selectedTextColor: ap.ink
    font.family: ap.body
    font.pixelSize: ap.fsBody
    leftPadding: 14; rightPadding: 14
    topPadding: 12; bottomPadding: 12
    Text {
        x: f.leftPadding
        y: f.topPadding
        width: f.width - f.leftPadding - f.rightPadding
        height: f.height - f.topPadding - f.bottomPadding
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: f.horizontalAlignment === TextInput.AlignHCenter ? Text.AlignHCenter : Text.AlignLeft
        visible: f.length === 0 && f.preeditText.length === 0
        text: f.placeholderText
        color: ap.faint
        font: f.font
        elide: Text.ElideRight
    }
    background: Rectangle {
        implicitWidth: 200
        implicitHeight: 46
        radius: ap.radius
        color: f.activeFocus ? "#1fffffff" : (f.hovered ? ap.glassHi : ap.glass)
        border.width: f.activeFocus ? 2 : 1
        border.color: f.activeFocus ? ap.cyan : (f.hovered ? ap.edgeHi : ap.edge)
    }
}
