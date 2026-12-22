// AnyPlay: PS5 спала — будимо її й чекаємо, доки вона відгукнеться. Вигляд — ApConnect (192).
import QtQuick
import QtQuick.Controls

import org.streetpea.chiaking

Item {
    id: view
    readonly property bool apConnecting: true     // наступну сторінку підключення показати без переходу
    property bool allowClose: false
    property bool failed: false

    function stop() {
        if (!allowClose)
            return;
        Chiaki.stopAutoConnect();
        root.showMainView();
    }

    function cancel() {
        if (!allowClose || page.cancelling)
            return;
        page.cancelling = true;
        cancelTimer.start();
    }

    StackView.onActivated: page.forceActiveFocus(Qt.TabFocusReason)

    Shortcut {
        sequence: "Ctrl+Q"
        onActivated: view.failed ? view.stop() : view.cancel()
    }

    ApConnect {
        id: page
        anchors.fill: parent
        focus: true
        since: root.connectSince
        slowAfter: 35
        mode: view.failed ? "error" : "loading"
        step: 1
        canCancel: view.allowClose
        title: view.failed ? qsTr("PS5 не прокинулась") : qsTr("Вмикаємо PS5")
        text: view.failed ? qsTr("Приставка не відповіла вчасно. Спробуй підключитись ще раз. Якщо не допоможе, напиши нам у «Підтримку».")
                          : qsTr("Приставка прокидається зі сну, зазвичай це до пів хвилини")
        onCancel: view.cancel()
        onHome: view.stop()
    }

    Timer {
        interval: 1500
        running: true
        onTriggered: view.allowClose = true
    }

    Timer {
        id: cancelTimer
        interval: 400
        onTriggered: view.stop()
    }

    Timer {
        id: failTimer
        interval: 10000
        onTriggered: view.stop()
    }

    Connections {
        target: Chiaki

        function onWakeupStartFailed() {
            if (page.cancelling)
                return;
            view.allowClose = true;
            view.failed = true;
            failTimer.start();
        }
    }
}
