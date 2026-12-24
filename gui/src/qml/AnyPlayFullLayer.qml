// AnyPlay 195: повний екран для вбудованих сторінок («Друзі», «Дивитись», CRM, «Відео наживо»). Сторінка просить його
// кнопкою ⛶; раніше програма казала їй «гаразд», але сама не розгорталась, і картинка лишалась такою ж.
// Тут саме веб-вікно переїжджає в чорний шар на все вікно програми, а вікно розгортається на весь екран.
import QtQuick
import QtQuick.Window
import QtQuick.Controls

import org.streetpea.chiaking

Item {
    id: fl
    property var web: null              // WebEngineView з функцією exitFs()
    property Item home: null            // де він живе звичайно
    property bool on: false
    property int prevVisibility: -1
    visible: false

    function rootItem() { let p = fl; while (p.parent) p = p.parent; return p; }
    function leave() { if (web && on) web.exitFs(); on = false; }
    function place(where) {
        if (!web || !where)
            return;
        web.anchors.fill = undefined;
        web.parent = where;
        web.anchors.fill = where;
    }
    function restoreWindow() {
        const w = Chiaki.window;
        if (!w || prevVisibility < 0)
            return;
        if (prevVisibility === Window.Maximized) w.showMaximized();
        else if (prevVisibility !== Window.FullScreen) w.showNormal();
        prevVisibility = -1;
    }
    onOnChanged: {
        if (on) {
            layer.parent = rootItem();
            place(slot);
            const w = Chiaki.window;
            if (w) { prevVisibility = w.visibility; if (prevVisibility !== Window.FullScreen) w.showFullScreen(); }
            exitHint.wake();
        } else {
            place(home);
            layer.parent = fl;
            restoreWindow();
        }
        if (web) web.forceActiveFocus();
    }
    Component.onDestruction: if (on) restoreWindow()

    Rectangle {
        id: layer
        anchors.fill: parent
        z: 1000
        visible: fl.on
        color: "#000000"
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }   // не пускаємо кліки під себе
        Item { id: slot; anchors.fill: parent }
        HoverHandler { onPointChanged: exitHint.wake() }
        ApButton {
            id: exitHint
            anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: 12 }
            z: 2
            small: true; ghost: true; solo: true
            text: qsTr("✕ Вийти з повного екрана")
            opacity: hintTimer.running ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
            function wake() { hintTimer.restart(); }
            onClicked: fl.leave()
            Timer { id: hintTimer; interval: 3000 }
        }
        Shortcut { sequence: "Esc"; enabled: fl.on; onActivated: fl.leave() }
    }
}
