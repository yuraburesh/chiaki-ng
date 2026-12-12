// AnyPlay 172: своя карта GTA VI поверх гри, з меню паузи: пункт «Карта GTA VI» (раніше, у 171, тут був сайт gta6map.io).
// Сторінка карти лежить на сервері AnyPlay: <сервер>/app/map/ (код у репозиторії anyplay-bot, webapp/map). Підкладка —
// GTA VI Map Tiles з map.gtadb.org (CC BY 4.0, підпис авторів на самій сторінці), позначки власні: власник додає їх у CRM.
// Пункт є лише тоді, коли клієнт обрав розкладку «GTA VI» (Chiaki.settings.anyplayLayout() === "gta6").
// - Сторінку створюють, коли карту вперше відкрили, і далі лише ховають: друге відкриття миттєве, карта на тому ж місці.
//   Схована сторінка «заморожена» (lifecycleState Frozen): не їсть процесор, поки йде гра.
// - Свій постійний профіль браузера (anyplay-map): карта пам'ятає місце, фільтри й знайдені позначки.
// - Ходити можна лише сторінкою карти; інші посилання (автори підкладки, ліцензія) відкриваються в браузері.
// - Esc або «← Меню» — назад у меню паузи; «Повернутись у гру» — одразу в гру.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

import org.streetpea.chiaking

Item {
    id: mp
    property var cloud: Chiaki.cloud
    property var web: null
    property string failure: ""
    readonly property bool available: !!cloud && cloud.webEngine === true && web !== null
    signal backToMenu()
    signal backToGame()
    AnyPlayStyle { id: ap }

    readonly property string server: (cloud && cloud.server) ? String(cloud.server).replace(/\/+$/, "") : "https://34-123-25-16.sslip.io"
    function siteUrl() {
        const lang = Chiaki.i18n ? String(Chiaki.i18n.language) : "uk";
        return server + "/app/map/?embed=desktop&lang=" + encodeURIComponent(lang || "uk");
    }
    function reload() { failure = ""; if (web) web.reload(); }

    Rectangle { anchors.fill: parent; color: "#120b22" }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }   // гра під картою не отримує клаців

    Shortcut {
        sequences: [StandardKey.Cancel]
        enabled: mp.visible
        context: Qt.WindowShortcut
        onActivated: mp.backToMenu()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 54
            color: "#1b1230"
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 12
                ApButton { small: true; ghost: true; text: qsTr("← Меню"); onClicked: mp.backToMenu() }
                ApText { role: "eyebrow"; text: qsTr("Карта GTA VI"); wrapMode: Text.NoWrap }
                ApText {
                    Layout.fillWidth: true
                    role: "small"
                    color: ap.faint
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    text: mp.web && mp.web.loading ? qsTr("завантажую…") : qsTr("Гра на приставці йде далі. Esc: назад у меню.")
                }
                ApButton { visible: mp.available; small: true; ghost: true; text: qsTr("Оновити"); onClicked: mp.reload() }
                ApButton { small: true; text: qsTr("Повернутись у гру"); onClicked: mp.backToGame() }
            }
            Rectangle {   // тонка смужка завантаження
                anchors.left: parent.left; anchors.bottom: parent.bottom
                height: 2
                visible: !!mp.web && mp.web.loading
                width: parent.width * (mp.web ? mp.web.loadProgress : 0) / 100
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: ap.accentA } GradientStop { position: 1; color: ap.accentB } }
            }
        }
        Item {
            id: holder
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 40, 560)
                visible: !mp.available || mp.failure !== ""
                spacing: 12
                ApText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    role: "lead"
                    text: mp.failure !== "" ? mp.failure
                        : qsTr("У цій збірці програми немає вбудованого браузера. Карту можна відкрити в звичайному браузері.")
                }
                Flow {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 10
                    ApButton { visible: mp.failure !== ""; text: qsTr("Спробувати ще раз"); onClicked: mp.reload() }
                    ApButton { ghost: true; text: qsTr("Відкрити в браузері"); onClicked: Qt.openUrlExternally(mp.siteUrl()) }
                }
            }

            readonly property string viewSource: "
                import QtQuick
                import QtWebEngine
                WebEngineView {
                    id: v
                    signal failed(string text)
                    profile: WebEngineProfile { storageName: 'anyplay-map'; offTheRecord: false }
                    settings.localStorageEnabled: true
                    settings.javascriptCanOpenWindows: true
                    backgroundColor: '#120b22'
                    property string mapHost: ''
                    function hostOf(u) { return String(u).replace(/^https?:\\/\\//, '').split(/[\\/?#:]/)[0].toLowerCase(); }
                    function isMapUrl(u) { return hostOf(u) === mapHost && String(u).indexOf('/app/map/') >= 0; }
                    function start(address) { mapHost = hostOf(address); v.url = address; }
                    onContextMenuRequested: (request) => request.accepted = true
                    onNavigationRequested: (request) => {
                        // сама сторінка — лише карта AnyPlay; посилання на авторів підкладки й ліцензію — у браузері
                        if (!request.isMainFrame || v.isMapUrl(request.url)) { request.accept(); return; }
                        request.reject();
                        Qt.openUrlExternally(request.url);
                    }
                    onNewWindowRequested: (request) => {
                        if (v.isMapUrl(request.requestedUrl)) v.url = request.requestedUrl;
                        else Qt.openUrlExternally(request.requestedUrl);
                    }
                    onLoadingChanged: (info) => {
                        if (info.status === 3 && info.errorCode !== -3)
                            v.failed(qsTr('Не вдалося відкрити карту: немає зв\\'язку з сервером AnyPlay.'));
                    }
                    // схована карта не працює у фоні й не забирає процесор у гри
                    onVisibleChanged: {
                        try { v.lifecycleState = v.visible ? WebEngineView.LifecycleState.Active : WebEngineView.LifecycleState.Frozen; } catch (e) {}
                    }
                }"

            function create() {
                if (!mp.cloud || mp.cloud.webEngine !== true || mp.web)
                    return;
                try {
                    mp.web = Qt.createQmlObject(viewSource, holder, "anyplayMap");
                } catch (error) {
                    console.error("AnyPlay map: WebEngine view failed: " + error);
                    return;
                }
                mp.web.anchors.fill = holder;
                mp.web.failed.connect((t) => mp.failure = t);
                mp.web.visible = Qt.binding(() => mp.visible && mp.failure === "");
                mp.web.start(mp.siteUrl());
            }
            Component.onCompleted: create()
        }
    }
}
