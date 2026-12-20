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
    // значки знає лише для GTA VI: в інших іграх кадр не переглядаємо. 189: за тим, що справді запущено на приставці
    // (Chiaki.cloud.gta6; поки невідомо — за обраною грою)
    readonly property bool gta6: Chiaki.cloud.gta6 === true
    readonly property bool scan: gta6 && (enabledByUser || root.opts["auto_vehicle"] !== false)
        && !hidden && !!Chiaki.session && !Chiaki.session.gamepadMode && Chiaki.window.hasVideo
    onScanChanged: Chiaki.window.setKeyHintsActive(scan)
    Component.onCompleted: { Chiaki.window.setKeyHintsActive(scan); sync(); }
    Component.onDestruction: Chiaki.window.setKeyHintsActive(false)

    visible: scan && enabledByUser && Chiaki.window.keyHints.length > 0

    // 20.12: рядки оновлюються на місці, а не створюються наново при кожному знімку — без блимання,
    // підказка біля предмета плавно їде за камерою
    ListModel { id: hintModel }
    function sync() {
        const list = root.visible ? Chiaki.window.keyHints : [];
        const seen = {};
        const rows = [];
        for (let i = 0; i < list.length; i++) {
            const base = list[i].buttons.join("+");
            seen[base] = (seen[base] || 0) + 1;
            rows.push({ uid: base + "#" + seen[base], hx: list[i].x, hy: list[i].y, hh: list[i].h, keysText: list[i].keys.join("\n") });
        }
        for (let i = hintModel.count - 1; i >= 0; i--)
            if (!rows.some(r => r.uid === hintModel.get(i).uid))
                hintModel.remove(i);
        for (const r of rows) {
            let at = -1;
            for (let i = 0; i < hintModel.count && at < 0; i++)
                if (hintModel.get(i).uid === r.uid)
                    at = i;
            if (at < 0)
                hintModel.append(r);
            else
                hintModel.set(at, r);
        }
    }
    Connections { target: Chiaki.window; function onKeyHintsChanged() { root.sync(); } }
    onVisibleChanged: sync()

    Repeater {
        model: hintModel
        Row {
            id: hintRow
            required property real hx
            required property real hy
            required property real hh
            required property string keysText
            // висота клавіші — як значок гри, щоб читалось однаково
            readonly property real capH: Math.max(20, Math.round(hh * root.height))
            readonly property var keys: keysText.split("\n")
            // один розмір літер і одна ширина клавіш у рядку: «ПКМ» і «ЛКМ» поруч однакові
            readonly property int fontPx: Math.round(capH * 0.52)
            FontMetrics { id: fm; font.family: ap.display; font.weight: Font.Bold; font.pixelSize: hintRow.fontPx }
            readonly property real capW: {
                let w = 0;
                for (const k of keys)
                    w = Math.max(w, fm.advanceWidth(k.toUpperCase()));
                return Math.max(capH, Math.round(w + capH * 0.62));
            }
            spacing: Math.round(capH * 0.22)
            x: Math.round(hx * root.width - width - capH * 0.4)
            y: Math.round(hy * root.height - capH / 2)
            Behavior on x { NumberAnimation { duration: 90 } }
            Behavior on y { NumberAnimation { duration: 90 } }
            opacity: 0
            Component.onCompleted: opacity = 1
            Behavior on opacity { NumberAnimation { duration: 120 } }

            Repeater {
                model: hintRow.keys
                // 20.12: у стилі значків гри — біла клавіша в чорній обвідці, чорні великі літери,
                // висота точно як у значка кнопки PS поруч
                Rectangle {
                    required property string modelData
                    height: hintRow.capH
                    width: hintRow.capW
                    radius: Math.round(height * 0.3)
                    color: "#f4f4f4"
                    border.width: Math.max(2, Math.round(height * 0.1))
                    border.color: "#0b0b0b"
                    Text {
                        id: keyText
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -Math.round(parent.height * 0.02)
                        text: modelData
                        color: "#0b0b0b"
                        font.family: ap.display
                        font.weight: Font.Bold
                        font.capitalization: Font.AllUppercase
                        font.pixelSize: hintRow.fontPx
                    }
                }
            }
        }
    }
}
