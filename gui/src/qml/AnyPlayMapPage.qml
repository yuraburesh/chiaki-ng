// AnyPlay 171: інтерактивна карта GTA VI (сайт gta6map.io) поверх гри, з меню паузи: пункт «Карта GTA VI».
// Пункт є лише тоді, коли клієнт обрав розкладку «GTA VI» (Chiaki.settings.anyplayLayout() === "gta6").
// - Сторінку створюють, коли карту вперше відкрили, і далі лише ховають: друге відкриття миттєве, карта на тому ж місці.
//   Схована сторінка «заморожена» (lifecycleState Frozen): не їсть процесор, поки йде гра.
// - Свій постійний профіль браузера (anyplay-map): сайт пам'ятає мову, знайдені позначки, обране й вхід.
// - Ходити можна лише сайтом карти (і його вбудованими частинами, як-от реклама); інші сайти й нові вікна — у браузері.
// - Esc або «← Меню» — назад у меню паузи; «Повернутись у гру» — одразу в гру.
// Позначки й тексти — сайту gta6map.io (неофіційний фанатський сайт), ми їх не копіюємо; підпис про це внизу.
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

    // Мова сайту за мовою програми. Української на сайті немає — тоді російська (на сайті є перемикач мови).
    function siteUrl() {
        const lang = Chiaki.i18n ? String(Chiaki.i18n.language) : "uk";
        const known = ["ru", "pl", "de", "es", "pt", "it", "fr", "ja", "ko"];
        const code = lang === "uk" ? "ru" : (known.indexOf(lang) >= 0 ? lang : "");
        return "https://gta6map.io/" + code;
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
                    function isMapUrl(u) {
                        const h = String(u).replace(/^https?:\\/\\//, '').split(/[\\/?#:]/)[0].toLowerCase();
                        return h === 'gta6map.io' || h.endsWith('.gta6map.io');
                    }
                    // 163: сторінки малює процесор — розмиття під шарами смикає прокрутку, вимикаємо його
                    function start(address) {
                        const s = WebEngine.script();
                        s.name = 'anyplay-map-css';
                        s.sourceCode = `(function(){function add(){try{var st=document.createElement('style');st.textContent='*,*::before,*::after{-webkit-backdrop-filter:none!important;backdrop-filter:none!important}';(document.head||document.documentElement).appendChild(st);}catch(e){}}if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',add);else add();})();`;
                        s.injectionPoint = WebEngineScript.DocumentReady;
                        s.worldId = WebEngineScript.MainWorld;
                        s.runsOnSubFrames = false;
                        v.userScripts.insert(s);
                        v.url = address;
                    }
                    onContextMenuRequested: (request) => request.accepted = true
                    onNavigationRequested: (request) => {
                        // вбудовані частини сторінки (реклама, вхід) — як є; сама сторінка — лише сайт карти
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
                            v.failed(qsTr('Не вдалося відкрити карту: немає зв\\'язку з сайтом gta6map.io.'));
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
                // мова сторінки, щоб сайт не пропонував перейти на англійську
                const lang = Chiaki.i18n ? String(Chiaki.i18n.language) : "uk";
                try { mp.web.profile.httpAcceptLanguage = lang === "uk" ? "uk,ru;q=0.9" : lang + ",en;q=0.8"; } catch (e) {}
                mp.web.start(mp.siteUrl());
            }
            Component.onCompleted: create()
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 24
            color: "#1b1230"
            ApText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left; anchors.leftMargin: 14
                anchors.right: parent.right; anchors.rightMargin: 14
                role: "small"; color: ap.faint
                elide: Text.ElideRight; wrapMode: Text.NoWrap
                text: qsTr("Карта: gta6map.io, неофіційний фанатський сайт. Позначки й описи належать його авторам.")
            }
        }
    }
}
