// AnyPlay 164: аватар акаунта — кругла картинка з сервера (вже кругла, з прозорими кутами)
// або перша літера імені на заході сонця, поки картинки немає чи вона вантажиться.
import QtQuick

Rectangle {
    id: av
    property string source: ""
    property string name: ""
    property real size: 40
    property bool ring: false          // блакитне кільце (поточний акаунт)
    AnyPlayStyle { id: ap }
    width: size; height: size; radius: size / 2
    gradient: Gradient { GradientStop { position: 0; color: ap.accentA } GradientStop { position: 1; color: ap.accentB } }
    border.width: ring ? 2 : 0
    border.color: ap.cyan
    Text {
        anchors.centerIn: parent
        visible: img.status !== Image.Ready
        text: (av.name || "?").charAt(0).toUpperCase()
        font.family: ap.display; font.weight: Font.DemiBold; font.pixelSize: Math.round(av.size * 0.46)
        color: ap.inkAccent
    }
    Image {
        id: img
        anchors.fill: parent
        anchors.margins: av.ring ? 2 : 0
        source: av.source
        sourceSize.width: 256; sourceSize.height: 256
        fillMode: Image.PreserveAspectCrop
        smooth: true; mipmap: true
        asynchronous: true
        visible: status === Image.Ready
    }
}
