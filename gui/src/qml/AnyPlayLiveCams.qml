// AnyPlay 189: обличчя у кружечках поверх гри під час трансляції. Своя камера ведучого (меню «Друзі й трансляція» →
// «Моя камера») і камери глядачів, яким ведучий дозволив їх вмикати. Кожен кружечок — маленька сторінка livecam.html
// у вбудованому браузері з прозорим тлом (відео йде через Cloudflare, як голос), поверх неї MouseArea: кружечок можна
// взяти й перетягнути куди завгодно, місце запам'ятовується. Мишку й клавіші сторінка не отримує, гру не заважає.
// Без вбудованого браузера (збірка без WebEngine) нічого не показує.
import QtQuick
import QtCore

import org.streetpea.chiaking

Item {
    id: lc
    property var api: null                  // AnyPlayLiveApi
    property bool hidden: false             // відкрите меню
    readonly property var cloud: Chiaki.cloud
    readonly property bool web: !!cloud && cloud.webEngine === true
    readonly property real size: Math.round(Math.max(84, Math.min(150, width * 0.085)))

    Settings { id: prefs; category: "anyplay" }
    property bool camOn: false
    property var pos: ({})                  // ключ → [частка ширини, частка висоти]
    function readPrefs() {
        const c = prefs.value("liveCamOn", false);
        camOn = c === true || c === "true";
        try { pos = JSON.parse(String(prefs.value("liveCamPos", "{}"))) || {}; } catch (e) { pos = {}; }
    }
    function savePos(key, fx, fy) {
        const p = Object.assign({}, pos); p[key] = [fx, fy]; pos = p;
        prefs.setValue("liveCamPos", JSON.stringify(p));
    }
    onHiddenChanged: if (!hidden) readPrefs()
    Component.onCompleted: { readPrefs(); sync(); }

    // хто зараз у кружечках: я (якщо ввімкнув камеру) і глядачі з камерами
    readonly property var wanted: {
        const out = [];
        if (!api || !web || !api.on) return out;
        if (camOn && api.camPageUrl !== "") out.push({ key: "me", url: api.camPageUrl, me: true });
        const cs = api.cams;
        for (let i = 0; i < cs.length; i++) {
            const u = api.camViewUrl(cs[i].memberId);
            if (u !== "") out.push({ key: "m" + cs[i].memberId, url: u, me: false });
        }
        return out;
    }
    onWantedChanged: sync()
    // ListModel, а не масив: кружечки, що лишаються, не перестворюються (відео не блимає)
    ListModel { id: bubbles }
    function sync() {
        const keys = {};
        for (let i = 0; i < wanted.length; i++) keys[wanted[i].key] = wanted[i];
        for (let i = bubbles.count - 1; i >= 0; i--) {
            const b = bubbles.get(i), w = keys[b.key];
            if (!w || w.url !== b.url) bubbles.remove(i);
        }
        for (let i = 0; i < wanted.length; i++) {
            let have = false;
            for (let j = 0; j < bubbles.count; j++) if (bubbles.get(j).key === wanted[i].key) { have = true; break; }
            if (!have) bubbles.append({ key: wanted[i].key, url: wanted[i].url, me: wanted[i].me, slot: bubbles.count });
        }
    }

    // місце за замовчуванням: я — праворуч унизу, далі ліворуч унизу, ліворуч угорі, праворуч під «Ефіром»
    function slotXY(i, me) {
        const m = Math.round(16 * Math.max(1, width / 1600)), s = size, top = Math.round(Math.max(70, height * 0.1));
        const slots = [[width - s - m, height - s - m * 3], [m, height - s - m * 3], [m, top], [width - s - m, top + 50], [(width - s) / 2, height - s - m * 3]];
        return slots[me ? 0 : (1 + i) % slots.length];
    }

    Repeater {
        model: bubbles
        delegate: Item {
            id: bub
            required property string key
            required property string url
            required property bool me
            required property int slot
            width: lc.size
            height: lc.size
            opacity: lc.hidden ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 160 } }
            function place() {
                if (dragArea.drag.active) return;
                const p = lc.pos[key];
                const d = lc.slotXY(slot, me);
                const fx = p ? p[0] * Math.max(0, lc.width - width) : d[0], fy = p ? p[1] * Math.max(0, lc.height - height) : d[1];
                x = Math.max(0, Math.min(lc.width - width, fx));
                y = Math.max(0, Math.min(lc.height - height, fy));
            }
            Component.onCompleted: { place(); holder.create(); }
            Connections { target: lc; function onWidthChanged() { bub.place(); } function onHeightChanged() { bub.place(); } function onSizeChanged() { bub.place(); } }

            Rectangle {   // поки сторінка вантажиться: темний кружечок з рамкою
                anchors.fill: parent
                radius: width / 2
                color: "#1b1230"
                visible: !holder.view || holder.view.loading
            }
            Item {
                id: holder
                anchors.fill: parent
                property var view: null
                readonly property string code: "
                    import QtQuick
                    import QtWebEngine
                    WebEngineView {
                        id: v
                        property var cloud
                        property bool camera: false
                        anchors.fill: parent
                        backgroundColor: 'transparent'
                        focus: false
                        activeFocusOnPress: false
                        profile: WebEngineProfile { offTheRecord: true }
                        settings.playbackRequiresUserGesture: false
                        settings.javascriptCanOpenWindows: false
                        onContextMenuRequested: (request) => request.accepted = true
                        onNavigationRequested: (request) => { if (v.cloud.isOwnUrl(request.url)) request.accept(); else request.reject(); }
                "
                readonly property string permNew: "
                        onPermissionRequested: (p) => {
                            const cam = p.permissionType === WebEnginePermission.PermissionType.MediaVideoCapture;
                            if (cam && v.camera && v.cloud.isOwnUrl(p.origin)) p.grant(); else p.deny();
                        }
                    }"
                readonly property string permOld: "
                        onFeaturePermissionRequested: (origin, feature) => {
                            v.grantFeaturePermission(origin, feature, feature === WebEngineView.MediaVideoCapture && v.camera && v.cloud.isOwnUrl(origin));
                        }
                    }"
                function create() {
                    if (view || !lc.web) return;
                    const variants = [code + permNew, code + permOld];
                    for (let i = 0; i < variants.length && !view; i++) {
                        try { view = Qt.createQmlObject(variants[i], holder, "anyplayLiveCam"); }
                        catch (e) { if (i === variants.length - 1) console.error("AnyPlay live cam: WebEngine view failed: " + e); }
                    }
                    if (!view) return;
                    view.cloud = lc.cloud;
                    view.camera = bub.me;
                    view.url = bub.url;
                }
                Component.onDestruction: { if (view) { view.url = "about:blank"; view.destroy(); view = null; } }
            }
            Rectangle {   // рамка кружечка поверх сторінки (видно, навіть поки камера вмикається)
                anchors.fill: parent
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: "#d9ffffff"
            }
            MouseArea {   // перетягування: сторінка під ним мишку не отримує
                id: dragArea
                anchors.fill: parent
                enabled: !lc.hidden
                cursorShape: dragArea.drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                drag.target: bub
                drag.minimumX: 0; drag.maximumX: lc.width - bub.width
                drag.minimumY: 0; drag.maximumY: lc.height - bub.height
                drag.threshold: 2
                onReleased: {
                    const fx = lc.width > bub.width ? bub.x / (lc.width - bub.width) : 0;
                    const fy = lc.height > bub.height ? bub.y / (lc.height - bub.height) : 0;
                    lc.savePos(bub.key, Math.round(fx * 1e4) / 1e4, Math.round(fy * 1e4) / 1e4);
                }
            }
        }
    }
}
