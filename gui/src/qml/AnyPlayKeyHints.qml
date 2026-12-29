// AnyPlay «Підказки клавіш»: гра показує кнопку геймпада («ПОДНЯТЬ (L2)(R2)», «△ ПРИСЕДАНИЯ»), а поруч,
// ліворуч від підказки, з'являється клавіша з поточної розкладки AnyPlay («ПКМ», «ЛКМ», «E»).
// Значки розпізнає програма в кадрі гри (Chiaki.window.keyHints, див. anyplaykeyhints.h); тут лише малювання.
// Працює в GTA VI, коли граєш на клавіатурі й миші, перемикач «Підказки клавіш у грі» увімкнено і меню закрите.
// 196: з геймпадом Xbox чи Nintendo на тому самому місці — напис його кнопки (Y біля △), перемикач «Кнопки свого геймпада».
// Той самий перегляд кадру дає «Режим кіно» (Chiaki.window.gtaCinema): з watchCinema він іде й тоді, коли підказки не потрібні.
import QtQuick

import org.streetpea.chiaking

Item {
    id: root
    anchors.fill: parent
    // вимкнено ззовні (меню відкрите, завантаження тощо)
    property bool hidden: false
    // 196: на екрані є що сховати в кіносцені (показники в куті)
    property bool watchCinema: false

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
    readonly property bool pad: !!Chiaki.session && Chiaki.session.gamepadMode === true
    // геймпад, на якому кнопки підписані інакше, ніж у грі (Xbox, Nintendo); на DualSense підписи не потрібні
    readonly property bool padLabels: pad && Chiaki.session.padLabels === true && root.opts["pad_hints"] !== false
    readonly property bool fast: pad ? padLabels : enabledByUser || root.opts["auto_vehicle"] !== false
    readonly property bool cinema: watchCinema && root.opts["cinema"] !== false
    readonly property bool scan: gta6 && (fast || cinema) && !hidden && !!Chiaki.session && Chiaki.window.hasVideo
    function apply() { Chiaki.window.setKeyHintsActive(scan, scan && !fast); }
    onScanChanged: apply()
    onFastChanged: apply()
    Component.onCompleted: { apply(); sync(); }
    Component.onDestruction: Chiaki.window.setKeyHintsActive(false)

    visible: scan && (pad ? padLabels : enabledByUser) && Chiaki.window.keyHints.length > 0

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
            rows.push({ uid: base + "#" + seen[base], hx: list[i].x, hy: list[i].y, hh: list[i].h, hr: list[i].right >= 0 ? list[i].right : -1, off: list[i].dim === true, isPad: list[i].pad === true, keysText: list[i].keys.map(g => [].concat(g).join("\t")).join("\n") });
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
            required property real hr    // ≥ 0: край значка, праворуч від якого стати (ліворуч нема місця)
            required property bool off   // гра показує кнопку сірою: дія зараз недоступна, тож і клавіша бліда
            required property bool isPad  // напис кнопки геймпада: літера в колі, як на самому геймпаді
            required property string keysText
            // висота клавіші — як значок гри, щоб читалось однаково
            readonly property real capH: Math.max(20, Math.round(hh * root.height))
            // групи: для кожної кнопки гри — усі клавіші, якими її можна натиснути («CTRL / BACKSPACE»)
            readonly property var groups: keysText.split("\n").map(g => g.split("\t"))
            // один розмір літер і одна ширина клавіш у рядку: «ПКМ» і «ЛКМ» поруч однакові
            readonly property int fontPx: Math.round(capH * 0.52)
            FontMetrics { id: fm; font.family: ap.display; font.weight: Font.Bold; font.pixelSize: hintRow.fontPx }
            function needW(k) { return Math.max(capH, Math.round(fm.advanceWidth(k.toUpperCase()) + capH * 0.62)); }
            // короткі клавіші (ПКМ, CTRL, H) — однієї ширини; довга (BACKSPACE) — своєї, щоб інші не роздувались
            readonly property real capW: {
                let w = capH;
                for (const g of groups)
                    for (const k of g)
                        if (needW(k) <= capH * 2.4)
                            w = Math.max(w, needW(k));
                return w;
            }
            spacing: Math.round(capH * 0.45)   // між групами (різні кнопки гри) — ширше, ніж між клавішами однієї кнопки
            x: hr >= 0 ? Math.round(hr * root.width + capH * 0.4) : Math.round(hx * root.width - width - capH * 0.4)
            y: Math.round(hy * root.height - capH / 2)
            Behavior on x { NumberAnimation { duration: 90 } }
            Behavior on y { NumberAnimation { duration: 90 } }
            opacity: shown ? (off ? 0.45 : 1) : 0
            property bool shown: false
            Component.onCompleted: shown = true
            Behavior on opacity { NumberAnimation { duration: 120 } }

            Repeater {
                model: hintRow.groups
                Row {
                    id: group
                    required property var modelData
                    spacing: Math.round(hintRow.capH * 0.16)
                    Repeater {
                        model: group.modelData
                        Row {
                            id: alt
                            required property string modelData
                            required property int index
                            spacing: group.spacing
                            Text {   // «або» між клавішами однієї кнопки, як текст підказки гри
                                visible: alt.index > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "/"
                                color: "white"
                                style: Text.Outline
                                styleColor: "black"
                                font.family: ap.display
                                font.weight: Font.Bold
                                font.pixelSize: hintRow.fontPx
                            }
                            // 20.12: у стилі значків гри — біла клавіша в чорній обвідці, чорні великі літери,
                            // висота точно як у значка кнопки PS поруч, однакова ширина в рядку
                            Rectangle {
                                height: hintRow.capH
                                width: hintRow.isPad && alt.modelData.length === 1 ? height : Math.max(hintRow.capW, hintRow.needW(alt.modelData))
                                radius: hintRow.isPad ? height / 2 : Math.round(height * 0.3)
                                color: "#f4f4f4"
                                border.width: Math.max(2, Math.round(height * 0.1))
                                border.color: "#0b0b0b"
                                Text {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: -Math.round(parent.height * 0.02)
                                    text: alt.modelData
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
        }
    }
}
