// AnyPlay 171: інтерактивна карта GTA VI (сайт gta6map.io) поверх гри, з меню паузи: пункт «Карта GTA VI».
// 172: сайт без змін, але ним можна керувати клавіатурою й будь-яким джойстиком: у сторінку додається скрипт керування
//   (курсор, рух карти, збільшення, клац). Скрипт береться з сервера AnyPlay (/app/gta6map/control.js, правки без
//   збірок), а якщо сервер не відповів — запасна копія з програми (qrc:/anyplay/anyplay-gta6map-control.js).
//   Скрипт пише в консоль «anyplay:back» (○ / B) і «anyplay:game» (Options): назад у меню або одразу в гру.
// 172: вхід на сайт лишається між запусками (свій постійний профіль); вхід через Google відкривається у вікні
//   програми з тим самим профілем, тож після нього клієнт уже на сайті з входом.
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
    property bool inGame: true   // 173: false — карту відкрито з головного меню програми, гри немає
    // 179: карта прямо в правій частині меню паузи (не на весь екран): своя шапка без «← Меню» і «Повернутись у гру»,
    // замість них «На весь екран»; Esc з карти повертає до списку меню
    property bool compact: false
    signal wantFull()
    signal backToGame()
    // 191 «Маршрут у грі»: у картці місця натиснули «Маршрут у грі» (□) — x, y у координатах карти сайту
    signal routeRequested(real x, real y, string name)
    // поки маршрут налаштовується на справжній грі — лише власнику; потім відкрити всім (швидким оновленням)
    readonly property bool routeOn: inGame && !!cloud && cloud.admin === true
    property string quickHint: ""   // 191: як відкрити карту одразу з гри (у меню паузи: «Y або Create + △»)
    AnyPlayStyle { id: ap }

    // 191: джойстик на карті. Вбудований браузер (Qt WebEngine) сам джойстика не бачить, тож програма передає сторінці
    // стан кнопок і стіків (window.__anyplayPad у скрипті керування): стік і хрестовина рухають карту під прицілом,
    // R2 / L2 — зум, ✕ — відкрити місце і «Знайдено», ○ — назад. Поки так, джойстик не ходить меню програми
    // (anyplayPadPreview), інакше він рухав би і карту, і фокус меню навколо неї.
    readonly property bool padToMap: visible && !!web && web.visible && failure === "" && (!compact || web.activeFocus)
    readonly property var pads: padToMap ? Chiaki.controllers : []
    function sendPad() {
        if (!web) return;
        const o = { buttons: [], lx: 0, ly: 0, rx: 0, ry: 0 };
        const big = (a, b) => Math.abs(b) > Math.abs(a) ? b : a;
        for (let i = 0; i < pads.length; i++) {
            const st = pads[i] ? pads[i].padState : null;
            if (!st || !st.buttons) continue;
            for (const b of st.buttons) if (o.buttons.indexOf(b) < 0) o.buttons.push(b);
            o.lx = big(o.lx, st.lx || 0); o.ly = big(o.ly, st.ly || 0);
            o.rx = big(o.rx, st.rx || 0); o.ry = big(o.ry, st.ry || 0);
        }
        web.runJavaScript("window.__anyplayPad&&window.__anyplayPad(" + JSON.stringify(o) + ")");
    }
    onPadToMapChanged: {
        Chiaki.settings.anyplayPadPreview(padToMap);
        sendPad();   // увімкнули — свіжий стан; вимкнули — нічого не тримається (порожній стан)
    }
    Component.onDestruction: if (padToMap) Chiaki.settings.anyplayPadPreview(false)
    Repeater {
        model: mp.pads
        Item {
            required property var modelData
            Connections { target: modelData; function onPadStateChanged() { mp.sendPad(); } }
        }
    }

    // Мова сайту за мовою програми. Української на сайті немає — тоді російська (на сайті є перемикач мови).
    function siteUrl() {
        const lang = Chiaki.i18n ? String(Chiaki.i18n.language) : "uk";
        const known = ["ru", "pl", "de", "es", "pt", "it", "fr", "ja", "ko"];
        const code = lang === "uk" ? "ru" : (known.indexOf(lang) >= 0 ? lang : "");
        return "https://gta6map.io/" + code;
    }
    function reload() { failure = ""; if (web) { if (web.loadedAt) web.reload(); else web.url = web.homeUrl || siteUrl(); } }
    // 182: клієнт увійшов на карті на іншому пристрої (телефон) — вхід поставлено сюди, перезавантажуємо карту
    Connections {
        target: mp.cloud
        ignoreUnknownSignals: true
        function onMapSessionRestored() { if (mp.web && String(mp.web.url) !== "") mp.web.reload(); }
    }
    readonly property string server: (cloud && cloud.server) ? String(cloud.server).replace(/\/+$/, "") : "https://34-123-25-16.sslip.io"
    property string control: ""   // текст скрипта керування (з сервера або запасний)
    function loadControl(done) {
        const lang = Chiaki.i18n ? String(Chiaki.i18n.language) : "uk";
        const head = "var __apLang='" + lang.replace(/[^a-z]/g, "") + "', __apServer='" + server.replace(/[^A-Za-z0-9:\/._-]/g, "") + "'" + (routeOn ? ", __apRoute=1" : "") + ";\n";
        const fromQrc = () => {
            const q = new XMLHttpRequest();
            q.onreadystatechange = () => { if (q.readyState === XMLHttpRequest.DONE) { mp.control = head + (q.responseText || ""); done(); } };
            q.open("GET", "qrc:/anyplay/anyplay-gta6map-control.js");
            q.send();
        };
        const x = new XMLHttpRequest();
        x.timeout = 4000;
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            if (x.status === 200 && String(x.responseText).indexOf("__anyplayCtl") >= 0) { mp.control = head + x.responseText; done(); }
            else fromQrc();
        };
        x.open("GET", server + "/app/gta6map/control.js?v=" + Math.floor(Date.now() / 3600000));
        x.send();
    }

    Rectangle { anchors.fill: parent; color: "#120b22" }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }   // гра під картою не отримує клаців

    Shortcut {
        sequences: [StandardKey.Cancel]
        enabled: mp.visible && (!mp.compact || (!!mp.web && mp.web.activeFocus))
        context: Qt.WindowShortcut
        onActivated: mp.backToMenu()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            id: bar
            Layout.fillWidth: true
            Layout.preferredHeight: 56
            color: "#1b1230"
            // 174: шапка симетрична: ліворуч «← Меню», праворуч кнопки, посередині назва й підказка точно по центру
            readonly property real side: Math.max(leftBtn.width, rightRow.width)
            ApButton {
                id: leftBtn
                anchors.left: parent.left; anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                // 179: у частині меню паузи ліворуч «Оновити», праворуч «На весь екран», обидві однакової ширини
                width: mp.compact ? Math.max(naturalWidth, fullBtn.naturalWidth) : implicitWidth
                small: true; ghost: true
                text: mp.compact ? qsTr("Оновити") : qsTr("← Меню")
                onClicked: mp.compact ? mp.reload() : mp.backToMenu()
            }
            Column {
                anchors.centerIn: parent
                width: Math.max(0, bar.width - 2 * (bar.side + 32))
                spacing: 2
                ApText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "eyebrow"; text: qsTr("Карта GTA VI"); wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
                ApText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "small"
                    color: ap.faint
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    text: mp.web && mp.web.loading ? qsTr("завантажую…") : mp.compact ? (mp.quickHint ? qsTr("З гри одразу: %1. Клацніть по карті, щоб керувати.").arg(mp.quickHint) : qsTr("Клацніть по карті, щоб керувати нею. Esc: назад до списку.")) : mp.inGame ? qsTr("Гра на приставці йде далі. Esc: назад у меню.") : qsTr("Esc: назад у меню.")
                }
            }
            Row {
                id: rightRow
                anchors.right: parent.right; anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                ApButton { visible: mp.available && !mp.compact; small: true; ghost: true; text: qsTr("Оновити"); onClicked: mp.reload() }
                ApButton { visible: mp.inGame && !mp.compact; small: true; text: qsTr("Повернутись у гру"); onClicked: mp.backToGame() }
                ApButton { id: fullBtn; visible: mp.compact; width: Math.max(naturalWidth, leftBtn.naturalWidth); small: true; text: qsTr("На весь екран"); onClicked: mp.wantFull() }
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
                // 174: дві кнопки поруч, однакової ширини й висоти, рівно по центру
                RowLayout {
                    id: failBtns
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 6
                    spacing: 12
                    readonly property real w: Math.max(retryBtn.implicitWidth, browserBtn.implicitWidth)
                    ApButton { id: retryBtn; visible: mp.failure !== ""; Layout.preferredWidth: failBtns.w; text: qsTr("Спробувати ще раз"); onClicked: mp.reload() }
                    ApButton { id: browserBtn; ghost: true; Layout.preferredWidth: failBtns.w; text: qsTr("Відкрити в браузері"); onClicked: Qt.openUrlExternally(mp.siteUrl()) }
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
                    signal pageSaid(string what)
                    property string controlCode: ''
                    property string homeUrl: ''
                    property double loadedAt: 0
                    property double backAt: 0
                    function isLoginUrl(u) {
                        const h = String(u).replace(/^https?:\\/\\//, '').split(/[\\/?#:]/)[0].toLowerCase();
                        return /(^|\\.)google\\.[a-z.]+$/.test(h) || /(^|\\.)(youtube\\.com|gstatic\\.com|googleusercontent\\.com|googleapis\\.com|firebaseapp\\.com|supabase\\.co|appleid\\.apple\\.com)$/.test(h);
                    }
                    onJavaScriptConsoleMessage: (level, message, line, source) => {
                        const m = String(message);
                        if (m === 'anyplay:back' || m === 'anyplay:game' || m.indexOf('anyplay:route:') === 0) v.pageSaid(m.substring(8));
                    }
                    function addControl() {
                        if (!v.controlCode) return;
                        const c = WebEngine.script();
                        c.name = 'anyplay-map-control';
                        c.sourceCode = v.controlCode;
                        c.injectionPoint = WebEngineScript.DocumentReady;
                        c.worldId = WebEngineScript.MainWorld;
                        c.runsOnSubFrames = false;
                        v.userScripts.insert(c);
                    }
                    function start(address) {
                        const s = WebEngine.script();
                        s.name = 'anyplay-map-css';
                        s.sourceCode = `(function(){if(!/(^|\\\\.)gta6map\\\\.io$/i.test(location.hostname))return;function add(){try{var st=document.createElement('style');st.textContent='*,*::before,*::after{-webkit-backdrop-filter:none!important;backdrop-filter:none!important}';(document.head||document.documentElement).appendChild(st);}catch(e){}}if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',add);else add();})();`;
                        s.injectionPoint = WebEngineScript.DocumentReady;
                        s.worldId = WebEngineScript.MainWorld;
                        s.runsOnSubFrames = false;
                        v.userScripts.insert(s);
                        v.addControl();
                        // 174: карта малюється процесором (вбудований браузер без відеокарти), тож на екранах Retina сайт
                        // малює карту в 1x замість 2x: у 4 рази менше точок, рух і зум плавні. Має бути до скриптів сайту.
                        const d = WebEngine.script();
                        d.name = 'anyplay-map-dpr';
                        d.sourceCode = `try{if(/(^|\\\\.)gta6map\\\\.io$/i.test(location.hostname)&&(window.devicePixelRatio||1)>1)Object.defineProperty(window,'devicePixelRatio',{get:function(){return 1},configurable:true})}catch(e){}`;
                        d.injectionPoint = WebEngineScript.DocumentCreation;
                        d.worldId = WebEngineScript.MainWorld;
                        d.runsOnSubFrames = false;
                        v.userScripts.insert(d);
                        v.homeUrl = address;
                        v.url = address;
                    }
                    onContextMenuRequested: (request) => request.accepted = true
                    onNavigationRequested: (request) => {
                        // вбудовані частини сторінки (реклама, вхід) — як є; сама сторінка — лише сайт карти
                        // 174: переадресації й форми (вхід Google іде через кілька доменів Google) — завжди; у браузер лише клац на чуже посилання
                        if (!request.isMainFrame || v.isMapUrl(request.url) || v.isLoginUrl(request.url)
                            || request.navigationType !== WebEngineNavigationRequest.LinkClickedNavigation) { request.accept(); return; }
                        request.reject();
                        Qt.openUrlExternally(request.url);
                    }
                    // вхід через Google: вікно входу в програмі з тим самим профілем (не в браузері), щоб вхід лишився на сайті
                    property var loginWin: null
                    onNewWindowRequested: (request) => {
                        if (v.isLoginUrl(request.requestedUrl)) {
                            if (!v.loginWin) {
                                v.loginWin = Qt.createQmlObject('import QtQuick; import QtQuick.Window; import QtWebEngine; Window { id: lw; width: 520; height: 680; title: \\'Вхід\\'; color: \\'#120b22\\'; property alias view: w; WebEngineView { id: w; anchors.fill: parent; onWindowCloseRequested: lw.close() } }', v, 'anyplayMapLogin');
                                v.loginWin.view.profile = v.profile;
                            }
                            request.openIn(v.loginWin.view);
                            v.loginWin.show(); v.loginWin.raise(); v.loginWin.requestActivate();
                            return;
                        }
                        if (v.isMapUrl(request.requestedUrl)) v.url = request.requestedUrl;
                        else Qt.openUrlExternally(request.requestedUrl);
                    }
                    onLoadingChanged: (info) => {
                        if (info.status === 2 && v.isMapUrl(info.url)) v.loadedAt = Date.now();
                        if (info.status !== 3 || info.errorCode === -3) return;
                        // 174: помилку показуємо, лише коли карта не відкрилась жодного разу; збій пізніше (вхід, інша сторінка) —
                        // тихо повертаємось на карту, щоб клієнт не бачив порожнього екрана
                        if (!v.loadedAt) v.failed(qsTr('Не вдалося відкрити карту: немає зв\\'язку з сайтом gta6map.io.'));
                        else if (v.homeUrl && Date.now() - v.backAt > 10000) { v.backAt = Date.now(); v.url = v.homeUrl; }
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
                mp.web.pageSaid.connect((w) => {
                    if (w === 'back') mp.backToMenu();
                    else if (w === 'game') mp.backToGame();
                    else if (w.indexOf('route:') === 0 && mp.routeOn) {
                        let r = null;
                        try { r = JSON.parse(w.substring(6)); } catch (e) {}
                        if (r && isFinite(r.x) && isFinite(r.y)) mp.routeRequested(Number(r.x), Number(r.y), String(r.n || "").substring(0, 80));
                    }
                });
                // звичайний Chrome замість «QtWebEngine» у назві браузера: інакше Google не пускає увійти у вбудованому вікні
                // 178: Google не пускає увійти у вбудованому браузері («браузер небезпечний»), тож профіль карти назвається
                // Firefox (так робить qutebrowser на тому ж рушії). Лише один раз, до першої сторінки: зміна назви браузера
                // під час переходу на іншу сторінку валить програму (177 падала при вході через Google)
                const ff = Qt.platform.os === "osx" ? "Macintosh; Intel Mac OS X 10.15" : Qt.platform.os === "linux" ? "X11; Linux x86_64" : "Windows NT 10.0; Win64; x64";
                try { mp.web.profile.httpUserAgent = "Mozilla/5.0 (" + ff + "; rv:146.0) Gecko/20100101 Firefox/146.0"; } catch (e) {}
                // 182: вхід на карту спільний для всіх пристроїв клієнта (забрати з сервера або надіслати туди)
                try { if (mp.cloud.mapSessionAttach) mp.cloud.mapSessionAttach(mp.web.profile); } catch (e) {}
                mp.loadControl(() => { mp.web.controlCode = mp.control; mp.web.start(mp.siteUrl()); });
            }
            // 174: щипок двома пальцями на тачпаді — зум карти біля пальців (вбудований браузер сам щипок карті не передає)
            Item {
                anchors.fill: parent
                z: 5
                visible: !!mp.web && mp.web.visible
                PinchHandler {
                    id: pinch
                    target: null
                    acceptedDevices: PointerDevice.TouchPad
                    property real last: 1
                    onActiveChanged: last = 1
                    onActiveScaleChanged: {
                        if (!mp.web || activeScale <= 0) return;
                        const f = activeScale / last;
                        last = activeScale;
                        const p = centroid.position;
                        // колесо з Ctrl, як у Chrome при щипку: карта (OpenLayers) зумує біля пальців
                        // 177: скрипт карти сам наближає карту біля пальців (window.__anyplayPinch); старий спосіб — запасний
                        mp.web.runJavaScript("(function(f,x,y){if(window.__anyplayPinch){window.__anyplayPinch(f,x,y);return;}var t=document.elementFromPoint(x,y);if(t)t.dispatchEvent(new WheelEvent('wheel',{bubbles:true,cancelable:true,composed:true,clientX:x,clientY:y,deltaY:-Math.log(f)/Math.LN2*300,deltaMode:0,ctrlKey:true,view:window}))})("
                            + f.toFixed(4) + "," + Math.round(p.x) + "," + Math.round(p.y) + ")");
                    }
                }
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
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight; wrapMode: Text.NoWrap
                text: qsTr("Карта: gta6map.io, неофіційний фанатський сайт. Позначки й описи належать його авторам.")
            }
        }
    }
}
