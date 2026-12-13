// AnyPlay «Підказки клавіш»: гра показує кнопку геймпада («ПОДНЯТЬ (L2)(R2)», «△ ПРИСЕДАНИЯ»), а поруч,
// ліворуч від підказки, з'являється клавіша з поточної розкладки AnyPlay («ПКМ», «ЛКМ», «E»).
// Значки розпізнає програма в кадрі гри (Chiaki.window.keyHints, див. anyplaykeyhints.h); тут лише малювання.
// Працює в GTA VI, коли граєш на клавіатурі й миші, перемикач «Підказки клавіш у грі» увімкнено і меню закрите.
import QtQuick

import org.streetpea.chiaking

Item {
    id: root
    anchors.fill: parent
    // вимкнено ззовні (меню відкрите, завантаження тощо)
    property bool hidden: false

    AnyPlayStyle { id: ap }

    property var opts: Chiaki.settings.anyplayOptions()
    Connections { target: Chiaki.settings; function onAnyplayOptionsChanged() { root.opts = Chiaki.settings.anyplayOptions(); } }
    // типово увімкнено (поки налаштування ще не записане — теж)
    readonly property bool enabledByUser: root.opts["key_hints"] !== false
    // розпізнавання потрібне й автоматиці транспорту (180: підказка «ПОДНЯТЬ (L2)(R2)» — міні-гра, не машина),
    // тож кадр переглядається, навіть коли самі клавіші вимкнено, якщо увімкнено «Автоматично визначати транспорт»
    // значки знає лише для GTA VI: в інших іграх кадр не переглядаємо (розкладку міняють у меню, тож перевіряємо після нього)
    property bool gta6: Chiaki.settings.anyplayLayout() === "gta6"
    onHiddenChanged: gta6 = Chiaki.settings.anyplayLayout() === "gta6"
    readonly property bool scan: gta6 && (enabledByUser || root.opts["auto_vehicle"] !== false)
        && !hidden && !!Chiaki.session && !Chiaki.session.gamepadMode && Chiaki.window.hasVideo
    onScanChanged: Chiaki.window.setKeyHintsActive(scan)
    Component.onCompleted: Chiaki.window.setKeyHintsActive(scan)
    Component.onDestruction: Chiaki.window.setKeyHintsActive(false)

    visible: scan && enabledByUser && Chiaki.window.keyHints.length > 0

    Repeater {
        model: root.visible ? Chiaki.window.keyHints : []
        Row {
            id: hintRow
            required property var modelData
            // висота клавіші — як значок гри, щоб читалось однаково
            readonly property real capH: Math.max(20, Math.round(modelData.h * root.height * 0.92))
            spacing: Math.round(capH * 0.18)
            x: Math.round(modelData.x * root.width - width - capH * 0.4)
            y: Math.round(modelData.y * root.height - capH / 2)
            Behavior on x { NumberAnimation { duration: 90 } }
            Behavior on y { NumberAnimation { duration: 90 } }
            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity { NumberAnimation { duration: 140 } }

            Repeater {
                model: hintRow.modelData.keys
                Rectangle {
                    required property string modelData
                    height: hintRow.capH
                    width: Math.max(height, keyText.implicitWidth + height * 0.55)
                    radius: Math.round(height * 0.24)
                    color: "#e6120c1c"
                    border.width: Math.max(1.5, height * 0.07)
                    border.color: "#f2ffffff"
                    Rectangle {   // рожево-помаранчева смужка знизу: видно, що це підказка AnyPlay, а не гри
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: parent.border.width + 1 }
                        height: Math.max(2, Math.round(parent.height * 0.08))
                        radius: height / 2
                        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: ap.accentA } GradientStop { position: 1; color: ap.accentB } }
                    }
                    Text {
                        id: keyText
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -Math.round(parent.height * 0.03)
                        text: modelData
                        color: "white"
                        style: Text.Outline
                        styleColor: "black"
                        font.family: ap.display
                        font.weight: Font.Bold
                        font.capitalization: Font.AllUppercase
                        font.pixelSize: Math.round(hintRow.capH * (modelData.length > 3 ? 0.46 : 0.56))
                    }
                }
            }
        }
    }
}
