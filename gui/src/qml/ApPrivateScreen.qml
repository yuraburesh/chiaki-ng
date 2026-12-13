// AnyPlay 13.12: екран оплати. Поки він видно, адмін у режимі «Екран програми» бачить лише гру, а не вікно програми.
import QtQuick

import org.streetpea.chiaking

QtObject {
    property bool active: false
    readonly property string key: "pay" + Math.random()
    function apply(on) {
        if (Chiaki.window && typeof Chiaki.window.setPreviewPrivate === "function")
            Chiaki.window.setPreviewPrivate(key, on);
    }
    onActiveChanged: apply(active)
    Component.onCompleted: apply(active)
    Component.onDestruction: apply(false)
}
