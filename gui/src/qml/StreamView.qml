import QtCore
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Window

import org.streetpea.chiaking

import "controls" as C

Item {
    id: view

    readonly property var hostWindow: view.Window.window
    property bool sessionError: false
    property bool sessionLoading: true
    property list<Item> restoreFocusItems
    readonly property bool useSeparateMenuWindow: Chiaki.window.runtimeRendererBackend === 1
    // AnyPlay: своє меню гри бачать і клієнти, й адмін (в адміна там ще «Розширені налаштування» з усім зі стандартного меню)
    readonly property bool anyplayClientMenu: Chiaki.cloud.loggedIn
    // меню клієнта в стилі паузи GTA: на весь екран поверх гри (гру видно крізь праву частину)
    readonly property int streamMenuHeight: anyplayClientMenu ? Math.max(330, Math.round(view.height)) : 200
    // меню AnyPlay відкривається клавішею ` під Esc (Ctrl+O / Cmd+O теж працює, але не показуємо: Ctrl у GTA — «присісти»)
    readonly property string anyplayMenuKey: Chiaki.controllers.length
        ? qsTr("клавіша ` (під Esc) або %1 на геймпаді").arg(Chiaki.settings.stringForStreamMenuShortcut())
        : qsTr("клавіша ` (під Esc)")
    property string anyplayMenuPage: ""   // з якої сторінки відкрити меню клієнта («extend» — з нагадування про кінець гри)
    readonly property bool streamStatsVisible: Chiaki.settings.showStreamStats && Chiaki.session && !(menuController.open || menuController.closing) && !sessionLoading && !sessionError && !(Chiaki.settings.audioVideoDisabled & 0x02)
    property int separateMenuX: 0
    property int separateMenuY: 0
    property int separateMenuWidth: 0
    property int separateStatsX: 0
    property int separateStatsY: 0
    property int separateStatsWidth: 0
    property int separateStatsHeight: 0
    property int separateDialogX: 0
    property int separateDialogY: 0
    property bool sessionStopDialogActive: false
    property bool sessionPinDialogActive: false

    function grabInput(item) {
        Chiaki.window.grabInput();
        restoreFocusItems.push(hostWindow ? hostWindow.activeFocusItem : null);
        if (item)
            item.forceActiveFocus(Qt.TabFocusReason);
    }

    function releaseInput() {
        Chiaki.window.releaseInput();
        let item = restoreFocusItems.pop();
        if (item && item.visible)
            item.forceActiveFocus(Qt.TabFocusReason);
    }

    function updateSeparateMenuGeometry() {
        if (!hostWindow)
            return;
        const topLeft = view.mapToGlobal(0, 0);
        if (useSeparateMenuWindow) {
            separateMenuX = Math.round(topLeft.x);
            separateMenuY = Math.round(topLeft.y + view.height - streamMenuHeight);
            separateMenuWidth = Math.round(view.width);
            separateStatsX = Math.round(topLeft.x);
            separateStatsY = Math.round(topLeft.y);
            separateStatsWidth = Math.round(view.width);
            separateStatsHeight = Math.round(view.height);
        }
    }

    function updateSeparateDialogGeometry(width, height) {
        if (!useSeparateMenuWindow || !hostWindow)
            return;
        separateDialogX = Math.round(hostWindow.x + (hostWindow.width - width) / 2);
        separateDialogY = Math.round(hostWindow.y + (hostWindow.height - height) / 2);
    }

    function updateOverlayInteractionActive() {
        Chiaki.window.setOverlayInteractionActive(
            menuController.open ||
            menuController.closing ||
            sessionStopDialogActive ||
            separateSessionStopWindow.visible ||
            sessionPinDialogActive ||
            separateSessionPinWindow.visible
        );
    }

    StackView.onActivating: {
        Chiaki.window.keepVideo = true;
        sessionError = false;
        errorTitleLabel.text = "";
        errorTextLabel.text = "";
        sessionLoading = !(Chiaki.window.loadingTransitionComplete || (Chiaki.settings.audioVideoDisabled & 0x02));
        Qt.callLater(syncLoadingGrab);
    }
    StackView.onDeactivated: Chiaki.window.keepVideo = false

    Component.onCompleted: {
        updateSeparateMenuGeometry();
        readSideChat();
        updateOverlayInteractionActive();
        Chiaki.window.setStatsOverlayActive(streamStatsVisible);
    }
    onStreamStatsVisibleChanged: {
        if (Chiaki.window)
            Chiaki.window.setStatsOverlayActive(streamStatsVisible);
    }
    onWidthChanged: updateSeparateMenuGeometry()
    onHeightChanged: updateSeparateMenuGeometry()
    onUseSeparateMenuWindowChanged: updateSeparateMenuGeometry()

    Connections {
        target: view.hostWindow
        function onXChanged() { view.updateSeparateMenuGeometry() }
        function onYChanged() { view.updateSeparateMenuGeometry() }
        function onWidthChanged() { view.updateSeparateMenuGeometry() }
        function onHeightChanged() { view.updateSeparateMenuGeometry() }
        function onVisibilityChanged() { view.updateSeparateMenuGeometry() }
    }

    QtObject {
        id: menuController
        property bool closing: false
        property bool open: false
        // 191: меню відкрили посеред «Маршруту в грі» — маршрут зупиняється, щоб не тиснути кнопки в грі під меню
        onOpenChanged: if (open && Chiaki.window.anyplayRouteBusy()) Chiaki.window.cancelAnyplayRoute()

        property real lastToggleTime: 0
        function toggle() {
            var now = Date.now();
            if (now - lastToggleTime < 200)
                return;
            lastToggleTime = now;
            if (open)
                close();
            else {
                if (useSeparateMenuWindow) {
                    view.updateSeparateMenuGeometry();
                    view.grabInput(null);
                }
                open = true;
            }
            view.updateOverlayInteractionActive();
        }

        function close() {
            if (!open || closing)
                return;
            closing = true;
            open = false;
            view.releaseInput();
            view.updateOverlayInteractionActive();
        }
    }

    // AnyPlay: «віддача на екрані» (краї картинки пульсують разом з вібрацією); під усіма написами й меню
    AnyPlayRumbleEdge { anchors.rightMargin: view.sideW }

    // AnyPlay «Підказки клавіш»: біля підказок гри з кнопками геймпада — клавіша з розкладки (лише клавіатура й миша)
    AnyPlayKeyHints {
        z: 40
        anchors.rightMargin: view.sideW
        hidden: menuController.open || menuController.closing || view.sessionLoading || view.sessionError
        watchCinema: Chiaki.cloud.showStats === true
    }

    // AnyPlay 189: перекладач GTA VI (окрема програма на Mac власника) не перекладає написи інших ігор: на приставці
    // відкрили іншу гру — зупиняємо його, повернулись у GTA VI — запускаємо знову (лише якщо його зупинили ми)
    Connections {
        target: Chiaki.cloud
        property bool pausedByGame: false
        function onGameChanged() {
            const s = Chiaki.settings.anyplayTranslator();
            if (Chiaki.cloud.gameGta6 === 0 && s.running === true) {
                pausedByGame = Chiaki.settings.setAnyplayTranslator(false);
            } else if (Chiaki.cloud.gameGta6 === 1 && pausedByGame) {
                pausedByGame = false;
                if (s.available === true && s.running !== true)
                    Chiaki.settings.setAnyplayTranslator(true);
            }
        }
    }

    // AnyPlay 192: екран підключення в нашому стилі (ApConnect). Продовжує той, що був у PsnView чи AutoConnectView:
    // крок 2 — з'єднання, крок 3 — перша картинка. Він же показує помилку і «відео вимкнено в налаштуваннях».
    readonly property bool videoOff: (Chiaki.settings.audioVideoDisabled & 0x02) !== 0
    property bool loadingGrab: false         // під час завантаження мишка й клавіші — для екрана (щоб працювало «Скасувати»)
    property bool hintAfterLoading: false
    property bool cancelling: false

    function syncLoadingGrab() {
        const want = sessionLoading && !!Chiaki.session;
        if (want === loadingGrab)
            return;
        loadingGrab = want;
        if (want) {
            Chiaki.window.grabInput();
            loadingView.forceActiveFocus(Qt.TabFocusReason);
        } else {
            Chiaki.window.releaseInput();
        }
    }
    onSessionLoadingChanged: {
        Qt.callLater(syncLoadingGrab);
        if (!sessionLoading && hintAfterLoading) {
            hintAfterLoading = false;
            if (!sessionError && Chiaki.session)
                anyplayStartHint.showHint();
        }
    }

    ApConnect {
        id: loadingView
        anchors.fill: parent
        opacity: sessionError || sessionLoading || view.videoOff ? 1.0 : 0.0
        visible: opacity
        since: root.connectSince
        mode: sessionError ? "error" : sessionLoading ? "loading" : "note"
        step: Chiaki.session && Chiaki.session.connected ? 3 : 2
        cancelling: view.cancelling
        title: sessionError ? errorTitleLabel.text
             : sessionLoading ? qsTr("Підключаємось до PS5")
             : (Chiaki.settings.audioVideoDisabled & 0x01) ? qsTr("Звук і відео вимкнено") : qsTr("Відео вимкнено")
        text: sessionError ? errorTextLabel.text
            : sessionLoading ? (step === 3 ? qsTr("Майже готово, запускаємо картинку") : qsTr("Приставку знайдено, встановлюємо з'єднання"))
            : (Chiaki.settings.audioVideoDisabled & 0x01) ? qsTr("Звук і відео вимкнено в налаштуваннях.\nЩоб увімкнути, у вкладці «Загальні» обери «Звук/відео» → «Звук і відео увімкнено».") : qsTr("Відео вимкнено в налаштуваннях.\nЩоб увімкнути, на вкладці «Загальні» встанови «Звук/відео» → «Звук і відео увімкнено».")
        details: errorTitleLabel.details
        extra: [Chiaki.settings.audioVideoDisabled === 0x01 ? qsTr("Звук вимкнено в налаштуваннях\n").trim() : "",
                Chiaki.settings.dpadTouchEnabled && Chiaki.controllers.length > 0 ? qsTr("Натисни %1, щоб перемкнути хрестовину / тачпад").arg(Chiaki.settings.stringForDpadShortcut()) : ""]
               .filter(t => t !== "").join("\n")
        onCancel: {
            view.cancelling = true;
            Chiaki.stopSession(false);
        }
        onHome: root.showMainView()

        Behavior on opacity { NumberAnimation { duration: 250 } }

        // тексти помилки; довго їх не тримаємо: closeTimer сам повертає на головний екран
        QtObject { id: errorTitleLabel; property string text: ""; property string details: "" }
        QtObject { id: errorTextLabel; property string text: "" }
    }

    ColumnLayout {
        id: cantDisplayMessage
        anchors.centerIn: parent
        opacity: Chiaki.window.hasVideo && Chiaki.session && Chiaki.session.cantDisplay ? 1.0 : 0.0
        visible: opacity
        spacing: 30

        Behavior on opacity { NumberAnimation { duration: 250 } }

        onVisibleChanged: {
            if (visible) {
                menuController.close();
                view.grabInput(goToHomeButton);
            } else {
                view.releaseInput();
            }
        }

        Label {
            Layout.alignment: Qt.AlignCenter
            text: qsTr("На екрані вміст, який не можна показати через Remote Play.")
        }

        Button {
            id: goToHomeButton
            Layout.alignment: Qt.AlignCenter
            Layout.preferredHeight: 60
            text: qsTr("На головний екран")
            Material.background: activeFocus ? parent.Material.accent : undefined
            Material.roundedScale: Material.SmallScale
            onClicked: Chiaki.sessionGoHome()
            Keys.onReturnPressed: clicked()
            Keys.onEscapePressed: clicked()
        }
    }

    RoundButton {
        anchors {
            right: parent.right
            top: parent.top
            margins: 40
        }
        icon.source: "qrc:/icons/discover-off-24px.svg"
        icon.width: 50
        icon.height: 50
        padding: 20
        checked: true
        opacity: networkIndicatorTimer.running ? 0.7 : 0.0
        visible: opacity
        Material.background: Material.accent

        Behavior on opacity { NumberAnimation { duration: 400 } }

        Timer {
            id: networkIndicatorTimer
            running: Chiaki.session?.averagePacketLoss > (Chiaki.settings.wifiDroppedNotif * 0.01)
            interval: 400
        }
    }

    Component {
        id: streamStatsContent
        Item {
            id: streamStatsContentRoot
            anchors.fill: parent
            ColumnLayout {
                anchors {
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    rightMargin: 5
                }

                Label {
                    Layout.alignment: Qt.AlignRight
                    text: "Мбіт/с"
                    font.pixelSize: 18
                    visible: Chiaki.session ? true : false

                    Label {
                        anchors {
                            right: parent.left
                            baseline: parent.baseline
                            rightMargin: 5
                        }
                        text: parent.visible ? Chiaki.session.measuredBitrate.toFixed(1) : ""
                        color: Material.accent
                        font.bold: true
                        font.pixelSize: 28
                    }
                }

                Label {
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("середня глибина черги")
                    font.pixelSize: 15
                    opacity: Chiaki.session ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity { NumberAnimation { duration: 250 } }

                    Label {
                        anchors {
                            right: parent.left
                            baseline: parent.baseline
                            rightMargin: 5
                        }
                        text: parent.visible ? Chiaki.window.queueDepthAverage.toFixed(1) : ""
                        font.bold: true
                        color: "#90caf9"
                        font.pixelSize: 18
                    }
                }

                Label {
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("вік кадру в черзі")
                    font.pixelSize: 15
                    opacity: Chiaki.session ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity { NumberAnimation { duration: 250 } }

                    Label {
                        anchors {
                            right: parent.left
                            baseline: parent.baseline
                            rightMargin: 5
                        }
                        text: parent.visible ? qsTr("%1 мс").arg((Chiaki.window.pendingFrameAge * 1000.0).toFixed(0)) : ""
                        font.bold: true
                        color: "#90caf9"
                        font.pixelSize: 18
                    }
                }

                Label {
                    Layout.alignment: Qt.AlignRight
                    id: statsPacketLossLabel
                    text: qsTr("втрати пакетів")
                    font.pixelSize: 15
                    opacity: Chiaki.session ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity { NumberAnimation { duration: 250 } }

                    Label {
                        anchors {
                            right: parent.left
                            baseline: parent.baseline
                            rightMargin: 5
                        }
                        text: parent.visible ? "%1<font size=\"1\">%</font>".arg((((Chiaki.session && isFinite(Chiaki.session.averagePacketLoss)) ? Chiaki.session.averagePacketLoss : 0) * 100).toFixed(1)) : ""
                        font.bold: true
                        color: "#ef9a9a"
                        font.pixelSize: 18
                    }
                }

                Label {
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("пропущені кадри")
                    font.pixelSize: 15
                    opacity: Chiaki.session ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity { NumberAnimation { duration: 250 } }

                    Label {
                        id: statsDroppedFramesLabel
                        anchors {
                            right: parent.left
                            baseline: parent.baseline
                            rightMargin: 5
                        }
                        text: parent.visible ? Chiaki.window.droppedFrames : ""
                        color: "#ef9a9a"
                        font.bold: true
                        font.pixelSize: 18
                    }
                }

                Label {
                    Layout.alignment: Qt.AlignRight
                    text: qsTr("втрачені кадри")
                    font.pixelSize: 15
                    opacity: Chiaki.session ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity { NumberAnimation { duration: 250 } }

                    Label {
                        anchors {
                            right: parent.left
                            baseline: parent.baseline
                            rightMargin: 5
                        }
                        text: parent.visible ? ((Chiaki.session && isFinite(Chiaki.session.framesLost)) ? Chiaki.session.framesLost : 0) : ""
                        color: "#ef9a9a"
                        font.bold: true
                        font.pixelSize: 18
                    }
                }
            }
        }
    }

    // ── AnyPlay: «системний рядок» під час гри (AnyPlayHud) ──
    // Чорні смуги над і під кадром (відео 16:9 вписане у вікно) — місце для службових написів, щоб не писати поверх гри.
    // Спільне для всіх пігулок: масштаб від висоти вікна і чи є смуги (режим «вписати»).
    readonly property real anyplayHudK: Math.max(1, Math.min(2, view.height / 1000))
    readonly property bool anyplayHudFits: Chiaki.window.videoMode === ChiakiWindow.VideoMode.Normal
    readonly property bool anyplayHudHidden: menuController.open || menuController.closing || sessionLoading || sessionError
    // 180: перемикач «Спливні підказки» (Налаштування → Під час гри): режим, геймпад/клавіатура, порада про меню
    function anyplayTips() { return Chiaki.settings.anyplayOption("hud_tips") !== false; }

    // Режим керування («Транспорт», «Пішки»), перемикання геймпад/клавіатура, картинка, зв'язок — угорі по центру.
    // Одна черга: нове повідомлення замінює попереднє, таймер усередині (show(label, text, ms, detail)).
    AnyPlayHud {
        anchors.rightMargin: view.sideW
        id: anyplayHud
        z: 100
        edge: "top"
        fits: view.anyplayHudFits
        k: view.anyplayHudK
        hidden: view.anyplayHudHidden
        // текст режиму з C++: «🚗 Транспорт. F — назад «🚶 Пішки»» → ярлик «РЕЖИМ», «Транспорт», «F — пішки»
        function showMode() {
            if (Chiaki.window.gtaCinema)   // 196 «Режим кіно»: у кіносцені режим не цікавий
                return;
            const raw = Chiaki.session ? Chiaki.session.controlProfile : "";
            if (raw === "")
                return;
            const p = modeParts(raw);
            show(qsTr("Режим"), p.text, raw.length > 14 ? 3200 : 1600, p.detail);
        }
    }

    // AnyPlay input4: злам машини з клавіатури (тримаєш V). Обидва стіки зведені назустріч, миша веде точку дотику:
    // тут видно, де вона зараз (і вібрація від гри, якщо приставка її шле). Уперше за гру — порада про налаштування GTA VI.
    AnyPlayHud {
        anchors.rightMargin: view.sideW
        id: anyplayHotwire
        z: 101
        edge: "bottom"
        fits: view.anyplayHudFits
        k: view.anyplayHudK
        hidden: view.anyplayHudHidden
        readonly property var st: Chiaki.session && Chiaki.session.anyplayMinigame ? Chiaki.session.anyplayMinigame : ({})
        readonly property int angle: st.angle || 0
        readonly property int offset: st.offset || 0
        readonly property int rumble: st.rumble || 0
        property bool tipNow: false
        active: !!st.active
        onActiveChanged: {
            if (active && st.tip) {
                tipNow = true;
                anyplayHotwireTip.restart();
            } else if (!active) {
                tipNow = false;
            }
        }
        label: qsTr("Злам")
        text: (angle === 0 ? qsTr("точка посередині") : angle > 0 ? qsTr("точка %1° вгору").arg(angle) : qsTr("точка %1° вниз").arg(-angle))
              + (offset !== 0 ? qsTr(", правий окремо %1%2°").arg(offset > 0 ? "+" : "−").arg(Math.abs(offset)) : "")
        detail: tipNow ? qsTr("легше: «Упрощенные мини-игры» в налаштуваннях гри")
                : rumble > 0 ? qsTr("вібрація %1%").arg(rumble)
                : qsTr("миша вгору-вниз, коліщатко дрібно; відпустиш — стіки в центр")
    }
    Timer { id: anyplayHotwireTip; interval: 4500; onTriggered: anyplayHotwire.tipNow = false }

    // Маленький індикатор під час гри (вмикається за бажанням у «Якість»): кадри за секунду,
    // швидкість зв'язку, втрати і рівень якості. У верхній смузі ліворуч; пігулку режиму не перекриває:
    // на вузькому вікні спершу ховає рівень якості, а якщо й так тісно — стає під пігулку.
    AnyPlayHud {
        anchors.rightMargin: view.sideW
        id: anyplayStats
        z: 49
        edge: "top"; align: "left"
        fits: view.anyplayHudFits
        k: view.anyplayHudK
        hidden: view.anyplayHudHidden || Chiaki.window.gtaCinema   // 196 «Режим кіно»
        active: Chiaki.cloud.showStats && !!Chiaki.session && Chiaki.window.hasVideo && !sessionLoading && !sessionError
        readonly property int level: Chiaki.cloud.qualityLevel
        readonly property int target: level === 0 ? 30 : 60
        // кадри, що справді дійшли до екрана (якщо їх ще не порахували — ті, що прийшли з приставки)
        readonly property int fps: Chiaki.window.shownFps > 0 ? Math.min(Chiaki.window.shownFps, Chiaki.window.streamFps || Chiaki.window.shownFps) : Chiaki.window.streamFps
        readonly property real loss: Chiaki.session && isFinite(Chiaki.session.averagePacketLoss) ? Chiaki.session.averagePacketLoss * 100 : 0
        readonly property color fpsColor: fps >= target * 0.9 ? statsAp.ok : fps >= target * 0.6 ? statsAp.gold : statsAp.bad
        toneGradient: false
        tone: fpsColor
        // скільки місця лишається ліворуч від пігулки режиму
        readonly property real avail: anyplayHud.active ? (view.width - anyplayHud.width) / 2 - margin * s - 12 * s : view.width
        readonly property real fullW: 2 * padX + 3 * s + 4 * (9 * s) + statsFps.implicitWidth + statsRate.implicitWidth + statsLoss.implicitWidth + statsLevel.implicitWidth
        readonly property bool compact: fullW > avail
        offsetY: compact && fullW - statsLevel.implicitWidth - 9 * s > avail ? height + 6 * s : 0
        AnyPlayStyle { id: statsAp }
        Text {
            id: statsFps
            anchors.verticalCenter: parent.verticalCenter
            font.family: statsAp.body; font.weight: Font.DemiBold; font.pixelSize: 13 * anyplayStats.s
            color: anyplayStats.fpsColor
            text: qsTr("%1 кадр/с").arg(anyplayStats.fps)
        }
        Text {
            id: statsRate
            anchors.verticalCenter: parent.verticalCenter
            font.family: statsAp.body; font.weight: Font.Medium; font.pixelSize: 13 * anyplayStats.s
            color: statsAp.mute
            // перші секунди гри чесного виміру ще немає (measuredBitrateReady): замість «0,1 Мбіт/с» пишемо «вимірюю»
            text: !Chiaki.session ? "" : Chiaki.session.measuredBitrateReady === false ? qsTr("вимірюю…")
                : qsTr("%1 Мбіт/с").arg(Chiaki.session.measuredBitrate.toFixed(1).replace(".", ","))
        }
        Text {
            id: statsLoss
            anchors.verticalCenter: parent.verticalCenter
            font.family: statsAp.body; font.weight: Font.Medium; font.pixelSize: 13 * anyplayStats.s
            color: anyplayStats.loss < 0.5 ? statsAp.mute : anyplayStats.loss < 2 ? statsAp.gold : statsAp.bad
            text: qsTr("втрати %1%").arg(anyplayStats.loss.toFixed(1).replace(".", ","))
        }
        Text {
            id: statsLevel
            anchors.verticalCenter: parent.verticalCenter
            visible: !anyplayStats.compact
            font.family: statsAp.body; font.weight: Font.Medium; font.pixelSize: 13 * anyplayStats.s
            color: statsAp.faint
            text: [qsTr("Економна 540p"), qsTr("Оптимальна 720p"), qsTr("Максимальна 1080p"), qsTr("Ультра 1080p")][Math.max(0, Math.min(3, anyplayStats.level))]
        }
    }

    // Нагадування про кінець гри — один раз, за 10 хвилин, на 40 секунд, у нижній смузі, гру не перекриває.
    // Мишка під час гри йде в гру, тож кнопки тут немає: клавіша меню відкриває меню одразу на «Продовжити гру».
    // Не показуємо адміну і коли наступна бронь клієнта йде одразу, без перерви (сервер каже «continues»).
    AnyPlayHud {
        anchors.rightMargin: view.sideW
        id: anyplayEndBanner
        property int tick: 0
        property int mark: 0                 // 10 — уже нагадали перед цим кінцем, 0 — ще ні
        property double hideAt: 0
        readonly property int secsLeft: { tick; return Chiaki.cloud.endTs - Math.floor(Date.now() / 1000) - Chiaki.cloud.clockSkew; }
        readonly property bool eligible: Chiaki.cloud.loggedIn && !Chiaki.cloud.admin && Chiaki.cloud.state === "play"
                                         && Chiaki.cloud.endTs > 0 && Chiaki.cloud.continues !== true
        readonly property bool shown: { tick; return eligible && mark > 0 && secsLeft > 0 && secsLeft <= 10 * 60 && Date.now() < hideAt; }
        z: 50
        edge: "bottom"
        fits: view.anyplayHudFits
        k: view.anyplayHudK
        hidden: view.anyplayHudHidden
        active: shown
        AnyPlayStyle { id: endAp }
        label: qsTr("Бронь")
        text: qsTr("Лишилось %1 хв").arg(Math.max(1, Math.ceil(secsLeft / 60)))
        textColor: endAp.gold
        toneGradient: false
        tone: endAp.gold
        detail: Chiaki.cloud.guest === true
            ? (Chiaki.controllers.length ? qsTr("Далі гра іншого гравця. Збережись заздалегідь: меню — ` (під Esc) або %1 на геймпаді").arg(Chiaki.settings.stringForStreamMenuShortcut())
                                         : qsTr("Далі — гра іншого гравця. Збережись заздалегідь: меню ` (під Esc)"))
            : (Chiaki.controllers.length ? qsTr("Продовжити бронювання: ` (під Esc) або %1 на геймпаді").arg(Chiaki.settings.stringForStreamMenuShortcut())
                                         : qsTr("Продовжити бронювання: ` (під Esc)"))
        Timer {
            interval: 1000; repeat: true
            running: Chiaki.cloud.state === "play" && !!Chiaki.session
            onTriggered: {
                const b = anyplayEndBanner;
                b.tick++;
                const left = b.secsLeft;
                // гостю ще раз за 2 хвилини: його час може скоротитись раптово, коли хтось купив гру «зараз»
                const m = Chiaki.cloud.guest === true && left <= 2 * 60 ? 2 : left <= 10 * 60 ? 10 : 0;
                if (m === 0)
                    b.mark = 0;            // гру продовжили — наступного разу нагадаємо знову
                else if (m !== b.mark && left > 0) {
                    b.mark = m;
                    b.hideAt = Date.now() + 40000;
                }
            }
        }
    }

    // AnyPlay 116: трансляція для друзів — «ЕФІР 3 глядачі» / «КЕРУЄ ДРУГ» угорі праворуч і чат у нижній смузі.
    // Без модуля трансляції (Chiaki.live) нічого не створюється й не показується.
    AnyPlayLiveApi { id: anyplayLiveApi }
    // 192: увесь чат збоку. Картинку гри звужує вікно (rightInset), а написи поверх гри — anchors.rightMargin: view.sideW
    Settings { id: livePrefs; category: "anyplay" }
    property bool sideChatOn: false
    function readSideChat() { const v = livePrefs.value("liveSideChat", false); sideChatOn = v === true || v === "true"; }
    function setSideChat(on) { sideChatOn = on; livePrefs.setValue("liveSideChat", on); if (typeof livePrefs.sync === "function") livePrefs.sync(); }
    readonly property bool sideChat: sideChatOn && anyplayLiveApi.available && anyplayLiveApi.on && !sessionLoading && !sessionError
    readonly property real sideW: sideChat ? Math.round(Math.min(view.width * 0.25, 380 * anyplayHudK)) : 0
    onSideChatChanged: if (!sideChat) sideTypingEnd()
    onAnyplayHudHiddenChanged: if (!anyplayHudHidden) readSideChat()
    Binding { target: Chiaki.window; property: "rightInset"; value: view.width > 0 ? view.sideW / view.width : 0 }
    Component.onDestruction: {
        Chiaki.window.rightInset = 0;
        if (loadingGrab)
            Chiaki.window.releaseInput();
    }
    function sideTypingStart() {
        const p = sideLoader.item;
        if (!p || p.typing || menuController.open || menuController.closing) return;
        p.typing = true;
        view.grabInput(p.field);
    }
    function sideTypingEnd() {
        const p = sideLoader.item;
        if (!p || !p.typing) return;
        p.typing = false;
        view.releaseInput();
    }
    // поки пишеш, клацання по грі повертає в неї
    MouseArea {
        z: 58
        anchors.fill: parent
        enabled: !!sideLoader.item && sideLoader.item.typing
        visible: enabled
        onPressed: view.sideTypingEnd()
    }
    Loader {
        id: sideLoader
        z: 59
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: view.sideW
        active: view.sideChat
        sourceComponent: AnyPlayLiveSide {
            api: anyplayLiveApi
            k: view.anyplayHudK
            keys: Chiaki.window.liveChatKeysFree()
            onDone: view.sideTypingEnd()
        }
    }
    Loader {
        z: 60
        anchors.fill: parent
        anchors.rightMargin: view.sideW
        active: anyplayLiveApi.available
        sourceComponent: AnyPlayLiveHud {
            api: anyplayLiveApi
            fits: view.anyplayHudFits
            k: view.anyplayHudK
            hidden: view.anyplayHudHidden
            sideOpen: view.sideChat
            onNotice: (label, text, ms) => anyplayHud.show(label, text, ms)
        }
    }
    // 189: обличчя у кружечках поверх гри (своя камера й камери глядачів), кожен можна перетягнути
    Loader {
        z: 61
        anchors.fill: parent
        anchors.rightMargin: view.sideW
        active: anyplayLiveApi.available && anyplayLiveApi.on && anyplayLiveApi.canCams
        sourceComponent: AnyPlayLiveCams {
            api: anyplayLiveApi
            hidden: view.anyplayHudHidden
        }
    }

    Component {
        id: menuContentComponent

        Item {
            id: menuContent
            readonly property bool clientMenu: view.anyplayClientMenu
            property Item initialFocusItem: clientMenu ? clientPanel.firstItem : closeButton
            property bool extOpen: false   // AnyPlay: панель продовження гри
            anchors.fill: parent

            Canvas {
                visible: !menuContent.clientMenu
                anchors.fill: parent
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    let ctx = getContext("2d");
                    let gradient = ctx.createLinearGradient(0, 0, 0, height);
                    gradient.addColorStop(0.0, Qt.rgba(0.0, 0.0, 0.0, 0.0));
                    gradient.addColorStop(0.7, Qt.rgba(0.5, 0.5, 0.5, 0.7));
                    gradient.addColorStop(1.0, Qt.rgba(0.5, 0.5, 0.5, 0.9));
                    ctx.fillStyle = gradient;
                    ctx.fillRect(0, 0, width, height);
                }
            }

            // ── AnyPlay: просте меню гри для клієнта ──
            AnyPlayStreamMenu {
                id: clientPanel
                visible: menuContent.clientMenu
                anchors.fill: parent
                openPage: view.anyplayMenuPage
                onResume: menuController.close()
                onExit: {
                    if (Chiaki.session)
                        Chiaki.window.close();
                    else
                        root.showMainView();
                }
            }

            // ── AnyPlay: продовжити гру, не виходячи з неї ──
            RowLayout {
                visible: menuContent.extOpen && !menuContent.clientMenu
                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    leftMargin: 30
                    rightMargin: 30
                    bottomMargin: 24
                }
                spacing: 20
                ToolButton {
                    id: extBackButton
                    text: "←"
                    font.pixelSize: 40
                    padding: 10
                    down: activeFocus
                    onClicked: { menuContent.extOpen = false; closeButton.forceActiveFocus(); }
                    Keys.onReturnPressed: clicked()
                    Keys.onEscapePressed: clicked()
                }
                ExtendPanel {
                    id: streamExtend
                    Layout.fillWidth: true
                    compact: true
                    visible: menuContent.extOpen && !menuContent.clientMenu
                }
            }

            RowLayout {
                visible: !menuContent.extOpen && !menuContent.clientMenu
                anchors {
                    left: parent.left
                    bottom: parent.bottom
                    leftMargin: 30
                    bottomMargin: 40
                }
                spacing: 0

                ToolButton {
                    id: extendButton
                    visible: Chiaki.cloud.loggedIn && !Chiaki.cloud.admin && Chiaki.cloud.state === "play"
                    Layout.rightMargin: 16
                    text: qsTr("Продовжити")
                    padding: 14
                    font.pixelSize: 20
                    font.bold: true
                    down: activeFocus
                    onClicked: { menuContent.extOpen = true; extBackButton.forceActiveFocus(); }
                    KeyNavigation.right: closeButton
                    Keys.onReturnPressed: clicked()
                    Keys.onEscapePressed: menuController.close()
                    background: Rectangle {
                        radius: 14
                        border.color: extendButton.activeFocus ? "#22e4ff" : "transparent"
                        border.width: 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#ff9a3c" }
                            GradientStop { position: 0.5; color: "#ff2e9a" }
                            GradientStop { position: 1.0; color: "#7b2cff" }
                        }
                    }
                }

                ToolButton {
                    id: closeButton
                    Layout.rightMargin: 20
                    text: "×"
                    padding: 10
                    font.pixelSize: 50
                    down: activeFocus
                    onClicked: {
                        if (Chiaki.session)
                            Chiaki.window.close();
                        else
                            root.showMainView();
                    }
                    KeyNavigation.right: volumeSlider
                    KeyNavigation.left: extendButton.visible ? extendButton : null
                    Keys.onReturnPressed: clicked()
                    Keys.onEscapePressed: menuController.close()
                }

            ToolSeparator {
                Layout.leftMargin: -10
                Layout.rightMargin: 10
            }

            Slider {
                id: volumeSlider
                Layout.rightMargin: 20
                orientation: Qt.Vertical
                from: 0
                to: 128
                Layout.preferredHeight: 100
                padding: 10
                stepSize: 1
                value: Chiaki.settings.audioVolume
                onMoved: Chiaki.settings.audioVolume = value
                KeyNavigation.left: closeButton
                KeyNavigation.right: muteButton
                Keys.onEscapePressed: menuController.close()
                Label {
                    anchors {
                        top: parent.bottom
                        horizontalCenter: parent.horizontalCenter
                        leftMargin: 10
                    }
                    text: {
                        ((parent.value / 128.0) * 100).toFixed(0) + qsTr("% гучність")
                    }
                }
            }

            ToolSeparator {
                Layout.leftMargin: -10
                Layout.rightMargin: -10
            }

            ToolButton {
                id: muteButton
                Layout.rightMargin: 20
                text: qsTr("Мікрофон")
                padding: 10
                checkable: true
                enabled: Chiaki.session && Chiaki.session.connected
                checked: Chiaki.session && !Chiaki.session.muted
                onToggled: Chiaki.session.muted = !Chiaki.session.muted
                KeyNavigation.left: volumeSlider
                KeyNavigation.right: zoomButton
                Keys.onReturnPressed: toggled()
                Keys.onEscapePressed: menuController.close()
            }

            ToolButton {
                id: zoomButton
                text: qsTr("Наблизити")
                padding: 10
                checkable: true
                checked: Chiaki.window.videoMode == ChiakiWindow.VideoMode.Zoom
                onToggled: Chiaki.window.videoMode = Chiaki.window.videoMode == ChiakiWindow.VideoMode.Zoom ? ChiakiWindow.VideoMode.Normal : ChiakiWindow.VideoMode.Zoom
                KeyNavigation.left: muteButton
                KeyNavigation.right: {
                    if(Chiaki.window.videoMode == ChiakiWindow.VideoMode.Zoom)
                        zoomFactor
                    else
                        stretchButton
                }
                Keys.onReturnPressed: toggled()
                Keys.onEscapePressed: menuController.close()
            }

            Slider {
                id: zoomFactor
                orientation: Qt.Vertical
                from: -1
                to: 4
                Layout.preferredHeight: 100
                stepSize: 0.01
                visible: Chiaki.window.videoMode == ChiakiWindow.VideoMode.Zoom
                value: Chiaki.window.ZoomFactor
                onMoved: {
                    Chiaki.window.ZoomFactor = value
                    Chiaki.settings.sZoomFactor = value
                }
                Label {
                    anchors {
                        top: parent.bottom
                        horizontalCenter: parent.horizontalCenter
                        leftMargin: 10
                    }
                    text: {
                        if(parent.value === -1)
                            qsTr("Без чорних смуг")
                        else if(parent.value >= 0)
                            qsTr((parent.value + 1).toFixed(2)) + qsTr(" x")
                        else
                            qsTr(parent.value.toFixed(2)) + qsTr(" x")
                    }

                }
            }

            ToolSeparator {
                Layout.leftMargin: -10
                Layout.rightMargin: -10
            }

            ToolButton {
                id: stretchButton
                Layout.rightMargin: 50
                text: qsTr("Розтягнути")
                padding: 10
                checkable: true
                checked: Chiaki.window.videoMode == ChiakiWindow.VideoMode.Stretch
                onToggled: Chiaki.window.videoMode = Chiaki.window.videoMode == ChiakiWindow.VideoMode.Stretch ? ChiakiWindow.VideoMode.Normal : ChiakiWindow.VideoMode.Stretch
                KeyNavigation.left: {
                    if(Chiaki.window.videoMode == ChiakiWindow.VideoMode.Zoom)
                        zoomFactor
                    else
                        zoomButton
                }
                KeyNavigation.right: defaultButton
                Keys.onReturnPressed: toggled()
                Keys.onEscapePressed: menuController.close()
            }

            ToolButton {
                id: defaultButton
                text: qsTr("За замовчуванням")
                padding: 10
                checkable: true
                checked: Chiaki.window.videoPreset == ChiakiWindow.VideoPreset.Default
                onToggled: {
                    Chiaki.window.videoPreset = ChiakiWindow.VideoPreset.Default
                    Chiaki.settings.videoPreset = ChiakiWindow.VideoPreset.Default
                }
                KeyNavigation.left: stretchButton
                KeyNavigation.right: highQualityButton
                Keys.onReturnPressed: toggled()
                Keys.onEscapePressed: menuController.close()
            }

            ToolSeparator {
                Layout.leftMargin: -10
                Layout.rightMargin: -10
            }

            ToolButton {
                id: highQualityButton
                text: qsTr("Висока якість")
                padding: 10
                checkable: true
                checked: Chiaki.window.videoPreset == ChiakiWindow.VideoPreset.HighQuality
                onToggled: {
                    Chiaki.window.videoPreset = ChiakiWindow.VideoPreset.HighQuality
                    Chiaki.settings.videoPreset = ChiakiWindow.VideoPreset.HighQuality
                }
                KeyNavigation.left: defaultButton
                KeyNavigation.right: highQualitySpatialButton
                Keys.onReturnPressed: toggled()
                Keys.onEscapePressed: menuController.close()
            }

            ToolButton {
                id: highQualitySpatialButton
                text: qsTr("HQ + Spatial")
                padding: 10
                checkable: true
                checked: Chiaki.window.videoPreset == ChiakiWindow.VideoPreset.HighQualitySpatial
                onToggled: {
                    Chiaki.window.videoPreset = ChiakiWindow.VideoPreset.HighQualitySpatial
                    Chiaki.settings.videoPreset = ChiakiWindow.VideoPreset.HighQualitySpatial
                }
                KeyNavigation.left: highQualityButton
                KeyNavigation.right: highQualityAdvancedSpatialButton
                Keys.onReturnPressed: toggled()
                Keys.onEscapePressed: menuController.close()
            }

            ToolButton {
                id: highQualityAdvancedSpatialButton
                text: qsTr("HQ + Adv Spatial")
                padding: 10
                checkable: true
                checked: Chiaki.window.videoPreset == ChiakiWindow.VideoPreset.HighQualityAdvancedSpatial
                onToggled: {
                    Chiaki.window.videoPreset = ChiakiWindow.VideoPreset.HighQualityAdvancedSpatial
                    Chiaki.settings.videoPreset = ChiakiWindow.VideoPreset.HighQualityAdvancedSpatial
                }
                KeyNavigation.left: highQualitySpatialButton
                KeyNavigation.right: customButton
                Keys.onReturnPressed: toggled()
                Keys.onEscapePressed: menuController.close()
            }

            ToolSeparator {
                Layout.leftMargin: -10
                Layout.rightMargin: -10
            }

            ToolButton {
                id: customButton
                text: qsTr("Власний")
                Layout.rightMargin: 40
                padding: 10
                checkable: true
                checked: Chiaki.window.videoPreset == ChiakiWindow.VideoPreset.Custom
                onToggled: {
                    Chiaki.window.videoPreset = ChiakiWindow.VideoPreset.Custom
                    Chiaki.settings.videoPreset = ChiakiWindow.VideoPreset.Custom
                }
                KeyNavigation.left: highQualityAdvancedSpatialButton
                KeyNavigation.right: displaySettingsButton
                Keys.onReturnPressed: toggled()
                Keys.onEscapePressed: menuController.close()
            }

            ToolButton {
                id: displaySettingsButton
                text: qsTr("Екран")
                padding: 10
                checkable: false
                icon.source: "qrc:/icons/settings-20px.svg";
                onClicked: root.openDisplaySettings()
                KeyNavigation.left: customButton
                KeyNavigation.right: {
                    if(Chiaki.window.videoPreset == ChiakiWindow.VideoPreset.Custom)
                        placeboSettingsButton;
                    else
                        displaySettingsButton;
                }
                Keys.onReturnPressed: {
                    menuController.close();
                    clicked();
                }
                Keys.onEscapePressed: menuController.close()
            }

            ToolButton {
                id: placeboSettingsButton
                text: qsTr("Placebo")
                icon.source: "qrc:/icons/settings-20px.svg";
                padding: 10
                checkable: false
                onClicked: root.openPlaceboSettings()
                KeyNavigation.left: displaySettingsButton
                visible: Chiaki.window.videoPreset == ChiakiWindow.VideoPreset.Custom
                Keys.onReturnPressed: {
                    menuController.close();
                    clicked();
                }
                Keys.onEscapePressed: menuController.close()
            }
            }

            Label {
                anchors {
                    right: consoleNameLabel.right
                    bottom: consoleNameLabel.top
                    bottomMargin: 5

                }
                text: "Мбіт/с"
                font.pixelSize: 18
                visible: Chiaki.session && !menuContent.clientMenu

                Label {
                    anchors {
                        right: parent.left
                        baseline: parent.baseline
                        rightMargin: 5
                    }
                        text: visible && Chiaki.session ? Chiaki.session.measuredBitrate.toFixed(1) : ""
                    color: Material.accent
                    font.bold: true
                    font.pixelSize: 28
                }
            }

            Label {
                id: consoleNameLabel
                anchors {
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    rightMargin: 30
                }
                visible: !menuContent.clientMenu
                text: {
                    if (!Chiaki.session)
                        return "";
                    if (Chiaki.session.connected)
                        return qsTr("Підключено до <b>%1</b>").arg(Chiaki.settings.streamerMode ? "hidden" : Chiaki.session.host);
                    return qsTr("Підключення до <b>%1</b>").arg(Chiaki.settings.streamerMode ? "hidden" : Chiaki.session.host);
                }

                RowLayout {
                    anchors {
                        right: parent.right
                        top: parent.bottom
                        topMargin: 12
                    }

                    Label {
                        text: qsTr("втрати пакетів")
                        font.pixelSize: 15
                        opacity: parent.visible && Chiaki.session ? 1.0 : 0.0
                        visible: opacity

                        Behavior on opacity { NumberAnimation { duration: 250 } }

                        Label {
                            anchors {
                                right: parent.left
                                baseline: parent.baseline
                                rightMargin: 5
                            }
                            text: visible ? "%1<font size=\"1\">%</font>".arg((((Chiaki.session && isFinite(Chiaki.session.averagePacketLoss)) ? Chiaki.session.averagePacketLoss : 0) * 100).toFixed(1)) : ""
                            color: "#ef9a9a" // Material.Red
                            font.bold: true
                            font.pixelSize: 18
                        }
                    }

                    Label {
                        Layout.leftMargin: droppedFramesLabel.width + 6
                        text: qsTr("пропущені кадри")
                        font.pixelSize: 15
                        opacity: parent.visible && Chiaki.window.droppedFrames ? 1.0 : 0.0
                        visible: opacity

                        Behavior on opacity { NumberAnimation { duration: 250 } }

                        Label {
                            id: droppedFramesLabel
                            anchors {
                                right: parent.left
                                baseline: parent.baseline
                                rightMargin: 5
                            }
                            text: visible ? Chiaki.window.droppedFrames : ""
                            color: "#ef9a9a" // Material.Red
                            font.bold: true
                            font.pixelSize: 18
                        }
                    }
                }
            }
        }
    }

    Item {
        id: menuView
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        height: streamMenuHeight
        y: menuController.open ? parent.height - height : parent.height
        visible: !useSeparateMenuWindow && (menuController.open || menuController.closing)
        enabled: !useSeparateMenuWindow && menuController.open
        onVisibleChanged: {
            if (visible)
                view.grabInput(inlineMenuContent.item ? inlineMenuContent.item.initialFocusItem : null);
        }

        Behavior on y {
            NumberAnimation {
                id: inlineMenuAnimation
                duration: 250
                onRunningChanged: {
                    if (!running && !menuController.open) {
                        menuController.closing = false;
                        view.updateOverlayInteractionActive();
                    }
                }
            }
        }

        Loader {
            id: inlineMenuContent
            anchors.fill: parent
            active: !useSeparateMenuWindow
            sourceComponent: menuContentComponent
        }
    }

    StreamMenuWindow {
        id: separateMenuWindow
        transientParent: view.hostWindow
        x: separateMenuX
        y: menuController.open ? separateMenuY : separateMenuY + streamMenuHeight
        width: separateMenuWidth > 0 ? separateMenuWidth : view.width
        height: streamMenuHeight
        open: useSeparateMenuWindow && menuController.open
        closing: useSeparateMenuWindow && menuController.closing
        clientMenu: view.anyplayClientMenu
        anyplayPage: view.anyplayMenuPage
        onCloseRequested: menuController.close()
        onDisplaySettingsRequested: {
            menuController.close();
            root.openDisplaySettings();
        }
        onPlaceboSettingsRequested: {
            menuController.close();
            root.openPlaceboSettings();
        }
        onMainViewRequested: root.showMainView()
        onCloseAnimationFinished: {
            if (view.hostWindow)
                view.hostWindow.requestActivate();
            menuController.closing = false;
            view.updateOverlayInteractionActive();
        }
    }

    Popup {
        id: sessionStopDialog
        property int closeAction: 0
        parent: Overlay.overlay
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        modal: true
        padding: 30
        onAboutToShow: {
            closeAction = 0;
            sessionStopDialogActive = true;
            view.updateOverlayInteractionActive();
        }
        onClosed: {
            view.releaseInput();
            sessionStopDialogActive = false;
            view.updateOverlayInteractionActive();
            if (closeAction)
                Chiaki.stopSession(closeAction == 1);
        }

        ColumnLayout {
            Label {
                Layout.alignment: Qt.AlignCenter
                text: qsTr("Завершити сеанс")
                font.bold: true
                font.pixelSize: 24
            }

            Label {
                Layout.topMargin: 10
                Layout.alignment: Qt.AlignCenter
                text: qsTr("Перевести консоль у режим спокою?")
                font.pixelSize: 20
            }

            RowLayout {
                Layout.topMargin: 30
                Layout.alignment: Qt.AlignCenter
                spacing: 30

                Button {
                    id: sleepButton
                    Layout.preferredWidth: 200
                    Layout.minimumHeight: 80
                    Layout.maximumHeight: 80
                    text: qsTr("Режим спокою")
                    font.pixelSize: 24
                    Material.roundedScale: Material.SmallScale
                    Material.background: activeFocus ? parent.Material.accent : undefined
                    KeyNavigation.right: noButton
                    Keys.onReturnPressed: clicked()
                    Keys.onEscapePressed: sessionStopDialog.close()
                    onVisibleChanged: if (visible) view.grabInput(sleepButton)
                    onClicked: {
                        sessionStopDialog.closeAction = 1;
                        sessionStopDialog.close();
                    }
                }

                Button {
                    id: noButton
                    Layout.preferredWidth: 200
                    Layout.minimumHeight: 80
                    Layout.maximumHeight: 80
                    text: qsTr("Ні")
                    font.pixelSize: 24
                    Material.roundedScale: Material.SmallScale
                    Material.background: activeFocus ? parent.Material.accent : undefined
                    KeyNavigation.left: sleepButton
                    Keys.onReturnPressed: clicked()
                    Keys.onEscapePressed: sessionStopDialog.close()
                    onClicked: {
                        sessionStopDialog.closeAction = 2;
                        sessionStopDialog.close();
                    }
                }
            }
        }
    }

    Window {
        id: separateSessionStopWindow
        property int closeAction: 0
        readonly property int dialogWidth: 700
        readonly property int dialogHeight: 260
        visible: false
        flags: Qt.Dialog | Qt.FramelessWindowHint
        color: "transparent"
        transientParent: view.hostWindow
        modality: Qt.ApplicationModal
        x: separateDialogX
        y: separateDialogY
        width: dialogWidth
        height: dialogHeight

        onVisibleChanged: {
            if (visible) {
                closeAction = 0;
                view.updateSeparateDialogGeometry(width, height);
                requestActivate();
                view.grabInput(separateSleepButton);
            } else {
                view.releaseInput();
                if (closeAction)
                    Chiaki.stopSession(closeAction === 1);
            }
            view.updateOverlayInteractionActive();
        }

        Rectangle {
            anchors.fill: parent
            radius: 12
            color: Material.background
            border.color: "#666666"
            border.width: 1
        }

        ColumnLayout {
            anchors.centerIn: parent

            Label {
                Layout.alignment: Qt.AlignCenter
                text: qsTr("Завершити сеанс")
                font.bold: true
                font.pixelSize: 24
            }

            Label {
                Layout.topMargin: 10
                Layout.alignment: Qt.AlignCenter
                text: qsTr("Перевести консоль у режим спокою?")
                font.pixelSize: 20
            }

            RowLayout {
                Layout.topMargin: 30
                Layout.alignment: Qt.AlignCenter
                spacing: 30

                Button {
                    id: separateSleepButton
                    Layout.preferredWidth: 200
                    Layout.minimumHeight: 80
                    Layout.maximumHeight: 80
                    text: qsTr("Режим спокою")
                    font.pixelSize: 24
                    Material.roundedScale: Material.SmallScale
                    Material.background: activeFocus ? parent.Material.accent : undefined
                    KeyNavigation.right: separateNoButton
                    Keys.onReturnPressed: clicked()
                    Keys.onEscapePressed: separateSessionStopWindow.visible = false
                    onClicked: {
                        separateSessionStopWindow.closeAction = 1;
                        separateSessionStopWindow.visible = false;
                    }
                }

                Button {
                    id: separateNoButton
                    Layout.preferredWidth: 200
                    Layout.minimumHeight: 80
                    Layout.maximumHeight: 80
                    text: qsTr("Ні")
                    font.pixelSize: 24
                    Material.roundedScale: Material.SmallScale
                    Material.background: activeFocus ? parent.Material.accent : undefined
                    KeyNavigation.left: separateSleepButton
                    Keys.onReturnPressed: clicked()
                    Keys.onEscapePressed: separateSessionStopWindow.visible = false
                    onClicked: {
                        separateSessionStopWindow.closeAction = 2;
                        separateSessionStopWindow.visible = false;
                    }
                }
            }
        }
    }

    Dialog {
        id: sessionPinDialog
        parent: Overlay.overlay
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        title: qsTr("PIN-код для входу на приставку")
        modal: true
        closePolicy: Popup.NoAutoClose
        standardButtons: Dialog.Ok | Dialog.Cancel
        onAboutToShow: {
            standardButton(Dialog.Ok).enabled = Qt.binding(function() {
                return pinField.acceptableInput;
            });
            view.grabInput(pinField);
            sessionPinDialogActive = true;
            view.updateOverlayInteractionActive();
        }
        onClosed: {
            view.releaseInput();
            sessionPinDialogActive = false;
            view.updateOverlayInteractionActive();
        }
        onAccepted: Chiaki.enterPin(pinField.text)
        onRejected: Chiaki.stopSession(false)
        Material.roundedScale: Material.MediumScale

        TextField {
            id: pinField
            echoMode: Chiaki.settings.streamerMode ? TextInput.Password : TextInput.Normal
            implicitWidth: 200
            validator: RegularExpressionValidator { regularExpression: /[0-9]{4}/ }
            Keys.onReturnPressed: {
                if(sessionPinDialog.standardButton(Dialog.Ok).enabled)
                    sessionPinDialog.standardButton(Dialog.Ok).clicked()
            }
        }
    }

    Window {
        id: separateSessionPinWindow
        readonly property int dialogWidth: 360
        readonly property int dialogHeight: 220
        visible: false
        flags: Qt.Dialog | Qt.FramelessWindowHint
        color: "transparent"
        transientParent: view.hostWindow
        modality: Qt.ApplicationModal
        x: separateDialogX
        y: separateDialogY
        width: dialogWidth
        height: dialogHeight

        onVisibleChanged: {
            if (visible) {
                separatePinField.text = "";
                view.updateSeparateDialogGeometry(width, height);
                requestActivate();
                view.grabInput(separatePinField);
            } else {
                view.releaseInput();
            }
            view.updateOverlayInteractionActive();
        }

        Rectangle {
            anchors.fill: parent
            radius: 12
            color: Material.background
            border.color: "#666666"
            border.width: 1
        }

        ColumnLayout {
            anchors {
                fill: parent
                margins: 24
            }

            Label {
                Layout.alignment: Qt.AlignCenter
                text: qsTr("PIN-код для входу на приставку")
                font.bold: true
                font.pixelSize: 24
            }

            TextField {
                id: separatePinField
                Layout.topMargin: 20
                Layout.fillWidth: true
                echoMode: Chiaki.settings.streamerMode ? TextInput.Password : TextInput.Normal
                validator: RegularExpressionValidator { regularExpression: /[0-9]{4}/ }
                Keys.onReturnPressed: if (acceptableInput) separatePinOkButton.clicked()
                Keys.onEscapePressed: separateSessionPinWindow.visible = false
            }

            RowLayout {
                Layout.topMargin: 20
                Layout.alignment: Qt.AlignRight
                spacing: 16

                Button {
                    text: qsTr("Скасувати")
                    Keys.onReturnPressed: clicked()
                    onClicked: {
                        separateSessionPinWindow.visible = false;
                        Chiaki.stopSession(false);
                    }
                }

                Button {
                    id: separatePinOkButton
                    text: qsTr("OK")
                    enabled: separatePinField.acceptableInput
                    Keys.onReturnPressed: clicked()
                    onClicked: {
                        const pin = separatePinField.text;
                        separateSessionPinWindow.visible = false;
                        Chiaki.enterPin(pin);
                    }
                }
            }
        }
    }

    Timer {
        id: closeTimer
        interval: 10000      // 192: було 2 с, помилку не встигали прочитати; кнопка повертає одразу
        onTriggered: root.showMainView()
    }

    Connections {
        target: Chiaki

        function onSessionChanged() {
            if (!Chiaki.session) {
                view.syncLoadingGrab();             // гри вже немає — відпускаємо мишку й клавіші
                if (errorTitleLabel.text)
                    closeTimer.start();
                else
                    root.showMainView();
            } else {
                closeTimer.stop();
                sessionError = false;
                errorTitleLabel.text = "";
                errorTextLabel.text = "";
                view.cancelling = false;
                loadingGrab = false;                // нова гра: вікно почало рахувати захоплення вводу з нуля
                Qt.callLater(view.syncLoadingGrab);
                sessionLoading = !(Chiaki.window.loadingTransitionComplete || (Chiaki.settings.audioVideoDisabled & 0x02));
            }
        }

        function onSessionError(title, text) {
            // «Грати тут»: поки інший пристрій відпускає приставку, програма сама повторює підключення — помилок не показуємо
            if (Chiaki.cloud.takeoverWaiting === true)
                return;
            // 192: замість англійської причини — що сталось і що робити; сама причина дрібно, для підтримки
            const dropped = !sessionLoading;
            const why = root.connectReason(text);
            errorTitleLabel.text = dropped ? qsTr("З'єднання перервалось") : qsTr("Не вдалося підключитись");
            errorTitleLabel.details = why;
            errorTextLabel.text = /already in use/i.test(why) ? qsTr("На приставці зараз грають з іншого пристрою. Заверши гру там і підключись ще раз.")
                : /shut ?down|shutting down/i.test(why) ? qsTr("PS5 вимкнулась або перейшла в режим спокою. Підключись ще раз, і програма її розбудить.")
                : dropped ? qsTr("Зв'язок з PS5 зник. Перевір інтернет і підключись ще раз.")
                : qsTr("PS5 не відповіла. Перевір інтернет і спробуй ще раз. Якщо не допоможе, напиши нам у «Підтримку».");
            sessionError = true;
            sessionLoading = false;
            closeTimer.start();
        }

        function onSessionPinDialogRequested() {
            if (sessionPinDialog.opened || separateSessionPinWindow.visible)
                return;
            menuController.close();
            if (useSeparateMenuWindow)
                separateSessionPinWindow.visible = true;
            else
                sessionPinDialog.open();
            Chiaki.window.requestOverlayUpdate();
        }

        function onSessionStopDialogRequested() {
            if (sessionStopDialog.opened || separateSessionStopWindow.visible)
                return;
            menuController.close();
            if (useSeparateMenuWindow)
                separateSessionStopWindow.visible = true;
            else
                sessionStopDialog.open();
            Chiaki.window.requestOverlayUpdate();
        }
    }

    Connections {
        target: Chiaki.window

        function onLoadingTransitionCompleteChanged() {
            if (Chiaki.window.loadingTransitionComplete) {
                sessionLoading = false;
                Chiaki.window.noteLoadingTransitionComplete();
                Chiaki.window.requestOverlayUpdate();
            } else if (Chiaki.session) {
                sessionLoading = !(Chiaki.settings.audioVideoDisabled & 0x02);
            }
        }

        function onMenuRequested() {
            if (sessionPinDialog.opened || sessionStopDialog.opened || separateSessionPinWindow.visible || separateSessionStopWindow.visible)
                return;
            // 121: поки видно «Картинка просідає», ` і кнопка меню геймпада відповідають на неї (а не відкривають меню)
            if (!menuController.open && !menuController.closing && anyplayQualityHint.menuKeyPressed()) {
                Chiaki.window.requestOverlayUpdate();
                return;
            }
            view.sideTypingEnd();
            if (!menuController.open)
                view.anyplayMenuPage = anyplayEndBanner.shown ? "extend" : "";
            menuController.toggle();
            Chiaki.window.requestOverlayUpdate();
        }
        // 191 «Маршрут у грі»: хід і результат над грою
        function onRouteStatus(text, done) {
            anyplayHud.show(qsTr("Маршрут"), text, done ? 5000 : 20000);
        }
        // 192: 9 — чат трансляції збоку, 0 — написати в нього (лише поки йде ефір)
        function onLiveChatRequested(write) {
            if (!anyplayLiveApi.available || !anyplayLiveApi.on || menuController.open || menuController.closing)
                return;
            if (!write)
                view.setSideChat(!view.sideChatOn);
            else {
                if (!view.sideChatOn) view.setSideChat(true);
                Qt.callLater(view.sideTypingStart);
            }
            Chiaki.window.requestOverlayUpdate();
        }
        // 191: клавіша Y або Create + △ — одразу карта GTA VI на весь екран; ще раз (геймпадом) — назад у гру
        function onMapRequested() {
            if (!view.anyplayClientMenu || Chiaki.cloud.gta6 !== true)
                return;
            if (sessionPinDialog.opened || sessionStopDialog.opened || separateSessionPinWindow.visible || separateSessionStopWindow.visible)
                return;
            if (menuController.open) {
                if (clientPanel.overlay === "map") menuController.close();
                else clientPanel.openOverlay("map");
            } else {
                view.anyplayMenuPage = "map";
                menuController.toggle();
            }
            Chiaki.window.requestOverlayUpdate();
        }
    }
    Connections {
        target: Chiaki

        function onSessionChanged() {
            if (!Chiaki.session)
                menuController.close();
        }
    }
    Connections {
        target: Chiaki.session

        function onConnectedChanged() {
            if (Chiaki.settings.audioVideoDisabled & 0x02)
                sessionLoading = false;
            // AnyPlay: підказка новачку — де меню, клавіші й вихід
            if (Chiaki.session && Chiaki.session.connected && view.anyplayClientMenu && view.anyplayTips()) {
                if (sessionLoading)
                    view.hintAfterLoading = true;      // 192: спершу картинка, потім підказка
                else
                    anyplayStartHint.showHint();
            }
        }

        // AnyPlay: show the control mode (on foot / vehicle / aircraft) for a moment when it changes
        function onControlProfileChanged() {
            if (view.anyplayTips())   // 180: «Спливні підказки» в «Налаштуваннях»
                anyplayHud.showMode();
        }

        // AnyPlay: керування перемкнулось між геймпадом і клавіатурою з мишкою
        function onGamepadModeChanged() {
            if (view.anyplayTips())
                anyplayHud.show(qsTr("Керування"), Chiaki.session.gamepadMode ? qsTr("Геймпад") : qsTr("Клавіатура й миша"), 2200);
        }
    }

    // AnyPlay: підказка новачку в нижній смузі — де меню, клавіші й вихід (12 с після підключення)
    AnyPlayHud {
        anchors.rightMargin: view.sideW
        id: anyplayStartHint
        z: 100
        edge: "bottom"
        fits: view.anyplayHudFits
        k: view.anyplayHudK
        hidden: view.anyplayHudHidden
        function showHint() {
            const key = view.anyplayMenuKey;
            show(qsTr("Меню"), key.charAt(0).toUpperCase() + key.slice(1), 12000,
                Chiaki.cloud.admin || Chiaki.cloud.guest === true ? qsTr("Там клавіші, якість і вихід") : qsTr("Там клавіші, продовження і вихід"));
            // 196: перша гра в GTA VI: раз підказуємо, де найкращі налаштування самої гри
            if (Chiaki.cloud.gta6 === true && Chiaki.settings.anyplayOption("gta_settings_told") !== true)
                anyplaySettingsTip.restart();
        }
    }
    Timer {
        id: anyplaySettingsTip
        interval: 14000   // після підказки про меню
        onTriggered: {
            if (!Chiaki.session || !Chiaki.session.connected || Chiaki.cloud.gta6 !== true || !view.anyplayTips())
                return;
            if (view.anyplayHudHidden || Chiaki.window.gtaCinema) { restart(); return; }   // відкрите меню чи кіносцена: трохи згодом
            Chiaki.settings.setAnyplayOption("gta_settings_told", true);
            anyplayStartHint.show("GTA VI", qsTr("Є найкращі налаштування гри"), 12000, qsTr("Меню, «Приставка»"));
        }
    }

    // AnyPlay «Авто»: якщо зв'язок кілька разів поспіль поганий — знижуємо якість і підключаємось знову
    Timer {
        id: anyplayAutoQuality
        property int bad: 0
        property int good: 0
        property int ticks: 0
        property int lastLost: 0
        property bool reported: false
        property bool floorTold: false
        interval: 2000; repeat: true
        running: !!Chiaki.session && Chiaki.session.connected && Chiaki.cloud.autoQuality
        onRunningChanged: { bad = 0; good = 0; ticks = 0; reported = false; lastLost = Chiaki.session ? Chiaki.session.framesLost : 0; }
        onTriggered: {
            if (!Chiaki.session)
                return;
            ticks++;
            const loss = Chiaki.session.averagePacketLoss;
            const lost = Chiaki.session.framesLost - lastLost;
            lastLost = Chiaki.session.framesLost;
            if (ticks <= 3)   // перші 6 с після підключення: втрати на старті (перший ключовий кадр) у рахунок не йдуть
                return;
            if (loss > 0.03 || lost >= 6) { bad += 2; good = 0; }
            else if (loss > 0.012 || lost >= 2) { bad += 1; good = Math.max(0, good - 5); }
            else { bad = Math.max(0, bad - 1); good++; }
            if (ticks > 8 && bad >= 12) {   // приблизно 15–25 секунд поганого зв'язку
                bad = 0;
                if (Chiaki.cloud.autoQualityDown()) {
                    Chiaki.cloud.reconnectOnce = true;
                    Chiaki.stopSession(false);
                } else if (!floorTold) {
                    floorTold = true;
                    anyplayHud.show(qsTr("Зв'язок"), qsTr("Дуже слабкий навіть на найнижчій якості"), 5000);
                }
            }
            if (!reported && good >= 300) {   // 10 хвилин без втрат: наступного разу можна спробувати якість вище
                reported = true;
                Chiaki.cloud.autoQualityGood();
            }
        }
    }

    // ноутбук не встигає декодувати чи малювати (кадри губляться, а мережа в порядку): спрощуємо обробку картинки без
    // перепідключення. AnyPlay 113: рахує AnyPlayCloud::renderCheck (пояснює людині, що сталось, через renderNotice;
    // якщо спрощувати нема куди, радить знизити якість через qualityHint)
    Timer {
        property int lastLost: 0
        interval: 2000; repeat: true
        running: !!Chiaki.session && Chiaki.session.connected
        onRunningChanged: { Chiaki.cloud.renderCheck(-1, 0, false); lastLost = Chiaki.session ? Chiaki.session.framesLost : 0; }
        onTriggered: {
            if (!Chiaki.session)
                return;
            // кадри, що загубились у мережі, теж рахуються в droppedFrames: такі тики не беремо до уваги
            const lost = Chiaki.session.framesLost - lastLost;
            lastLost = Chiaki.session.framesLost;
            Chiaki.cloud.renderCheck(Chiaki.window.streamFps, Chiaki.window.shownFps, lost === 0 && Chiaki.session.averagePacketLoss < 0.01);
        }
    }
    Connections {
        target: Chiaki.cloud
        ignoreUnknownSignals: true
        function onRenderNotice(text) {
            // 121: «головне\nдодаток» — у пігулці у верхній чорній смузі головне яскравіше, додаток блідіше
            const parts = String(text).split("\n");
            anyplayHud.show(qsTr("Картинка"), parts[0], 7000, parts.length > 1 ? parts.slice(1).join(" ") : "");
        }
        function onQualityHint() { anyplayQualityHint.show(); }
        function onMenuRequested() { Chiaki.window.menuRequested(); }   // кнопка на геймпаді («Керування»)
    }
    // кнопка меню на геймпаді (Create 1 с) приходить із сесії прямо у window.menuRequested (qmlbackend.cpp)
    // 121: у нижній чорній смузі (у верхній, якщо внизу вже нагадування про кінець броні); відповідь — клавішею меню
    AnyPlayQualityHint {
        id: anyplayQualityHint
        z: 101
        edge: anyplayEndBanner.active ? "top" : "bottom"
        fits: view.anyplayHudFits
        k: view.anyplayHudK
        hidden: view.anyplayHudHidden
        menuKey: Chiaki.controllers.length ? qsTr("` або %1").arg(Chiaki.settings.stringForStreamMenuShortcut()) : "`"
        pad: Chiaki.controllers.length > 0
        // відповідаємо клавішами: ввід забираємо в гри (клавіатура, мишка й геймпад ідуть у підказку), потім віддаємо
        onEngagedChanged: {
            if (engaged)
                view.grabInput(anyplayQualityHint);
            else
                view.releaseInput();
            Chiaki.window.requestOverlayUpdate();
        }
        Connections {
            target: Chiaki
            function onSessionChanged() { if (!Chiaki.session && anyplayQualityHint.shown) anyplayQualityHint.close(); }
        }
        onLower: {
            if (Chiaki.cloud.qualityLevel > 0) {
                Chiaki.cloud.setQualityLevel(Chiaki.cloud.qualityLevel === 3 ? 1 : Chiaki.cloud.qualityLevel - 1);
                Chiaki.cloud.reconnectOnce = true;
                Chiaki.stopSession(false);
            }
        }
    }
}
