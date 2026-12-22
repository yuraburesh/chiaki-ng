// AnyPlay: прив'язка PS5 до цієї програми (дизайн 112, як вхід у PSN).
// Три зрозумілі кроки замість технічної форми chiaki: акаунт PSN, код з 8 цифр з екрана PS5, де шукати PS5.
// Службове (тип приставки, PIN профілю, ID акаунта) сховано в «Додатково». Хід прив'язки показуємо простими
// словами в рамці стану; технічний журнал — лише за кнопкою «Подробиці».
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

import org.streetpea.chiaking

DialogView {
    id: dialog
    property bool ps5: true
    property string host: "255.255.255.255"   // 255.255.255.255 — шукати PS5 у мережі самим
    property string phase: "edit"             // edit | work | ok | error
    property string errorText: ""
    property string logText: ""
    property bool showLog: false
    property bool more: false                 // розгорнуто «Додатково»
    property bool manualAddr: false
    property int target: ps5 ? 1000100 : 1000
    property int rev: 0                       // перечитати акаунт після входу в PSN
    readonly property bool needOnlineId: target === 800
    readonly property string code: codeField.text.replace(/\D/g, "")
    readonly property string psnName: { rev; return accountField.text.trim() && accountField.text.trim() === String(Chiaki.settings.psnAccountId || "") ? Chiaki.cloud.localPsnName() : ""; }
    readonly property bool hasAccount: needOnlineId ? onlineField.text.trim() !== "" : accountField.text.trim() !== ""
    readonly property bool addrOk: !manualAddr || addrField.text.trim() !== ""
    readonly property bool pinOk: pinField.text === "" || /^[0-9]{4}$/.test(pinField.text)
    readonly property bool ready: hasAccount && code.length === 8 && addrOk && pinOk && phase !== "work" && phase !== "ok"
    readonly property bool busy: phase === "work" || phase === "ok"
    title: qsTr("Прив'язати PS5")
    buttonVisible: false
    anyplay: true

    Component.onCompleted: {
        const h = String(host || "").trim();
        if (h && h !== "255.255.255.255") {
            manualAddr = true;
            addrField.text = h;
        }
    }
    StackView.onActivated: {
        if (Chiaki.settings.psnAccountId)
            accountField.text = Chiaki.settings.psnAccountId;
        rev++;
        if (phase === "edit")
            codeField.forceActiveFocus(Qt.TabFocusReason);
    }

    function start() {
        if (!ready)
            return;
        const addr = manualAddr ? addrField.text.trim() : "255.255.255.255";
        const psnId = needOnlineId ? onlineField.text.trim() : accountField.text.trim();
        logText = "";
        showLog = false;
        errorText = "";
        phase = "work";
        const ok = Chiaki.registerHost(addr, psnId, code, pinField.text.trim(), addr === "255.255.255.255", target, function(msg, good, done) {
            if (!done) {
                dialog.logText += msg + "\n";
                return;
            }
            if (good) {
                dialog.phase = "ok";
                okTimer.start();
            } else {
                dialog.phase = "error";
                dialog.errorText = dialog.manualAddr
                    ? qsTr("PS5 не відповіла або не прийняла код. Перевір адресу PS5 і що комп'ютер з PS5 в одній мережі. Код діє лише кілька хвилин: візьми на PS5 новий і натисни «Прив'язати PS5» ще раз.")
                    : qsTr("PS5 не знайшлась або не прийняла код. Найчастіше код уже застарів (він діє кілька хвилин) або комп'ютер і PS5 у різних мережах. Візьми на PS5 новий код і натисни «Прив'язати PS5» ще раз.");
                codeField.text = "";
                codeField.forceActiveFocus(Qt.TabFocusReason);
            }
        });
        if (!ok) {
            phase = "error";
            errorText = qsTr("Програма не розпізнала акаунт PSN. Увійди в PSN ще раз (крок 1) і спробуй знову.");
        }
    }

    property Timer okTimer: Timer { interval: 1500; onTriggered: dialog.close() }
    // хід прив'язки й кнопка внизу сторінки: показуємо їх, навіть якщо вікно невисоке
    onPhaseChanged: scrollDown.restart()
    property Timer scrollDown: Timer { interval: 120; onTriggered: flick.contentY = Math.max(0, flick.contentHeight - flick.height) }

    Item {
        AnyPlayStyle { id: ap }
        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: foot.top }
            contentHeight: (col.implicitHeight + 60) * dialog.apZoom
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {
                policy: flick.contentHeight > flick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                contentItem: Rectangle { implicitWidth: 4; radius: 2; color: "#55ffffff" }
            }
            Item {
                width: flick.width / dialog.apZoom
                height: col.implicitHeight + 60
                scale: dialog.apZoom
                transformOrigin: Item.TopLeft
                ColumnLayout {
                    id: col
                    x: dialog.apPadX
                    y: 28
                    width: Math.min(parent.width - 2 * dialog.apPadX, 760)
                    spacing: 0

                    ApText { role: "h2"; text: qsTr("Прив'язати PS5") }
                    ApText {
                        Layout.fillWidth: true
                        Layout.topMargin: 6
                        Layout.bottomMargin: 14
                        role: "hint"
                        text: qsTr("Робиться один раз для кожного акаунта: після цього програма сама вмикає PS5 і підключається до неї. Комп'ютер і PS5 мають бути в одній мережі.")
                    }

                    StepRow {
                        num: "1"
                        done: dialog.hasAccount
                        title: qsTr("Акаунт PSN")
                        text: dialog.psnName
                            ? qsTr("PS5 прив'яжеться до профілю акаунта «%1».").arg(dialog.psnName)
                            : dialog.hasAccount
                                ? qsTr("Акаунт PSN вказано вручну в «Додатково».")
                                : qsTr("У програмі ще не виконано вхід у PSN. Увійди тим акаунтом, профіль якого є на PS5.")
                        ApButton {
                            small: true
                            ghost: dialog.hasAccount
                            enabled: !dialog.busy
                            text: dialog.hasAccount ? qsTr("Увійти іншим акаунтом") : qsTr("Увійти в PSN")
                            onClicked: root.showAnyPlayPsnLogin(false, true)
                        }
                    }

                    StepRow {
                        num: "2"
                        done: dialog.code.length === 8
                        title: qsTr("Введи код з екрана PS5")
                        text: qsTr("На PS5 увійди в профіль цього акаунта й відкрий: Налаштування → Система → Дистанційне відтворення → Прив'язати пристрій. З'явиться код з 8 цифр, він діє кілька хвилин.")
                        ApField {
                            id: codeField
                            width: 300
                            enabled: !dialog.busy
                            placeholderText: qsTr("8 цифр")
                            horizontalAlignment: TextInput.AlignHCenter
                            font.pixelSize: 26
                            font.letterSpacing: 4
                            font.weight: Font.DemiBold
                            maximumLength: 12
                            inputMethodHints: Qt.ImhDigitsOnly
                            // з PS5 код читають як «1234 5678»: пробіли й зайве прибираємо самі
                            onTextEdited: {
                                const d = text.replace(/\D/g, "").slice(0, 8);
                                const nice = d.length > 4 ? d.slice(0, 4) + " " + d.slice(4) : d;
                                if (nice !== text)
                                    text = nice;
                            }
                            onAccepted: dialog.start()
                            KeyNavigation.down: autoOpt
                        }
                    }

                    StepRow {
                        num: "3"
                        title: qsTr("Як знайти PS5")
                        text: ""
                        showText: false
                        ApOpt {
                            id: autoOpt
                            width: parent.width
                            enabled: !dialog.busy
                            checked: !dialog.manualAddr
                            text: qsTr("Знайти в мережі самостійно")
                            sub: qsTr("Підходить майже завжди")
                            onClicked: dialog.manualAddr = false
                            KeyNavigation.up: codeField
                            KeyNavigation.down: manualOpt
                        }
                        ApOpt {
                            id: manualOpt
                            width: parent.width
                            enabled: !dialog.busy
                            checked: dialog.manualAddr
                            text: qsTr("Вказати адресу PS5")
                            sub: qsTr("Якщо не знаходить сама. Адреса є на PS5: Налаштування → Мережа → Стан з'єднання")
                            onClicked: { dialog.manualAddr = true; addrField.forceActiveFocus(Qt.TabFocusReason); }
                            KeyNavigation.up: autoOpt
                            KeyNavigation.down: dialog.manualAddr ? addrField : goButton
                        }
                        ApField {
                            id: addrField
                            visible: dialog.manualAddr
                            width: 300
                            enabled: !dialog.busy
                            placeholderText: qsTr("наприклад, 192.168.1.20")
                            echoMode: Chiaki.settings.streamerMode ? TextInput.Password : TextInput.Normal
                            onAccepted: dialog.start()
                            KeyNavigation.up: manualOpt
                            KeyNavigation.down: goButton
                        }
                    }

                    // ── Додатково: службові налаштування, які зазвичай не потрібні ──
                    Item {
                        Layout.fillWidth: true
                        Layout.topMargin: 10
                        implicitHeight: moreLink.implicitHeight + 12
                        Text {
                            id: moreLink
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: dialog.more ? qsTr("Додатково ▴") : qsTr("Додатково ▾")
                            font.family: ap.body; font.weight: Font.Medium; font.pixelSize: ap.fsSub
                            color: moreArea.containsMouse ? ap.ink : ap.mute
                        }
                        Text {
                            anchors { left: moreLink.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            visible: !dialog.more
                            text: qsTr("тип приставки, PIN профілю, ID акаунта")
                            font.family: ap.body; font.pixelSize: ap.fsSub
                            color: ap.faint
                        }
                        MouseArea {
                            id: moreArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dialog.more = !dialog.more
                        }
                    }

                    ColumnLayout {
                        visible: dialog.more
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 8
                        enabled: !dialog.busy

                        ApText { role: "cap"; text: qsTr("Приставка"); Layout.topMargin: 6 }
                        Repeater {
                            model: [
                                { t: 1000100, name: qsTr("PS5"), sub: "" },
                                { t: 1000, name: qsTr("PS4, система 8.0 і новіша"), sub: "" },
                                { t: 900, name: qsTr("PS4, система 7.0–7.55"), sub: "" },
                                { t: 800, name: qsTr("PS4, система до 7.0"), sub: qsTr("потрібне онлайн-ID замість ID акаунта") }
                            ]
                            ApOpt {
                                required property var modelData
                                text: modelData.name
                                sub: modelData.sub
                                checked: dialog.target === modelData.t
                                onClicked: dialog.target = modelData.t
                            }
                        }

                        ApText { role: "cap"; text: qsTr("PIN профілю на PS5 (необов'язково)"); Layout.topMargin: 14 }
                        ApText { Layout.fillWidth: true; role: "small"; text: qsTr("Лише якщо профіль на PS5 захищено кодом входу з 4 цифр. Програма вводитиме його сама.") }
                        ApField {
                            id: pinField
                            Layout.preferredWidth: 300
                            placeholderText: qsTr("4 цифри")
                            echoMode: Chiaki.settings.streamerMode ? TextInput.Password : TextInput.Normal
                            validator: RegularExpressionValidator { regularExpression: /[0-9]{0,4}/ }
                            inputMethodHints: Qt.ImhDigitsOnly
                        }

                        ApText { role: "cap"; text: dialog.needOnlineId ? qsTr("Онлайн-ID PSN") : qsTr("ID акаунта PSN (службове)"); Layout.topMargin: 14 }
                        ApText {
                            Layout.fillWidth: true
                            role: "small"
                            text: dialog.needOnlineId ? qsTr("Ім'я в PSN, з великими й малими літерами як є.")
                                                      : qsTr("Заповнюється само після входу в PSN. Міняти не треба.")
                        }
                        ApField {
                            id: accountField
                            visible: !dialog.needOnlineId
                            Layout.fillWidth: true
                            echoMode: Chiaki.settings.streamerMode ? TextInput.Password : TextInput.Normal
                            placeholderText: qsTr("з'явиться після входу в PSN")
                            onTextEdited: dialog.rev++
                        }
                        ApField {
                            id: onlineField
                            visible: dialog.needOnlineId
                            Layout.fillWidth: true
                            echoMode: Chiaki.settings.streamerMode ? TextInput.Password : TextInput.Normal
                            placeholderText: qsTr("онлайн-ID")
                        }
                    }

                    // ── стан: прив'язуємо / готово / помилка ──
                    Rectangle {
                        id: stateBox
                        visible: dialog.phase !== "edit"
                        readonly property color tone: dialog.phase === "ok" ? ap.ok : (dialog.phase === "error" ? ap.bad : ap.cyan)
                        Layout.fillWidth: true
                        Layout.topMargin: 20
                        implicitHeight: stateCol.implicitHeight + 24
                        radius: ap.radius
                        color: "#0dffffff"
                        border.color: Qt.rgba(tone.r, tone.g, tone.b, 0.55)
                        Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: 3; color: stateBox.tone }
                        Column {
                            id: stateCol
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 14 }
                            spacing: 10
                            ApText {
                                width: parent.width
                                font.weight: Font.Medium
                                font.pixelSize: 15
                                color: dialog.phase === "ok" ? ap.ok : (dialog.phase === "error" ? ap.bad : ap.ink)
                                text: dialog.phase === "ok" ? qsTr("✓ PS5 прив'язано! Повертаємось…")
                                    : dialog.phase === "work" ? qsTr("Зв'язуємось з PS5, це займає до півхвилини…")
                                    : dialog.errorText
                            }
                            Text {
                                visible: dialog.logText !== "" && dialog.phase !== "ok"
                                text: dialog.showLog ? qsTr("Сховати подробиці ▴") : qsTr("Подробиці для підтримки ▾")
                                font.family: ap.body; font.pixelSize: ap.fsSub
                                color: logArea.containsMouse ? ap.ink : ap.faint
                                MouseArea { id: logArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dialog.showLog = !dialog.showLog }
                            }
                            Text {
                                visible: dialog.showLog && dialog.phase !== "ok"
                                width: parent.width
                                text: dialog.logText.trim()
                                wrapMode: Text.WrapAnywhere
                                textFormat: Text.PlainText
                                font.family: "monospace"; font.pixelSize: 11
                                color: ap.faint
                            }
                        }
                    }
                }
            }
        }
        // головна дія закріплена внизу, щоб кнопка була видна без прокрутки (1280x800)
        Item {
            id: foot
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: (footRow.implicitHeight + 28) * dialog.apZoom
            Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: ap.hair }
            Item {
                width: foot.width / dialog.apZoom
                height: foot.height / dialog.apZoom
                scale: dialog.apZoom
                transformOrigin: Item.TopLeft
                RowLayout {
                    id: footRow
                    x: dialog.apPadX
                    y: 14
                    width: Math.min(parent.width - 2 * dialog.apPadX, 760)
                    spacing: 16
                    ApButton {
                        id: goButton
                        solo: true
                        enabled: dialog.ready
                        text: dialog.phase === "work" ? qsTr("Прив'язуємо…") : qsTr("Прив'язати PS5")
                        onClicked: dialog.start()
                        KeyNavigation.up: dialog.manualAddr ? addrField : manualOpt
                    }
                    ApText {
                        Layout.fillWidth: true
                        role: "hint"
                        visible: dialog.phase === "edit" || dialog.phase === "error"
                        text: !dialog.hasAccount ? qsTr("Спершу увійди в PSN (крок 1).")
                            : dialog.code.length !== 8 ? qsTr("Введи 8 цифр коду з PS5 (крок 2).")
                            : !dialog.addrOk ? qsTr("Вкажи адресу PS5 (крок 3).")
                            : !dialog.pinOk ? qsTr("PIN профілю має бути з 4 цифр або порожній.")
                            : qsTr("Усе готово.")
                    }
                }
            }
        }
    }

    // крок: номер ліворуч (зелена галочка, коли крок виконано), назва, пояснення й вміст; тонка лінія знизу
    component StepRow: Item {
        id: sc
        property string num
        property bool done: false
        property string title
        property string text
        property bool showText: true
        default property alias extra: scExtra.data
        Layout.fillWidth: true
        implicitHeight: scRow.implicitHeight + 32
        AnyPlayStyle { id: sap }
        RowLayout {
            id: scRow
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 16 }
            spacing: 18
            Text {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: 28
                text: sc.done ? "✓" : sc.num
                font.family: sap.display; font.weight: Font.Medium; font.pixelSize: 30
                color: sc.done ? sap.ok : sap.cyan
            }
            Column {
                id: scExtra
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 10
                ApText { width: parent.width; font.weight: Font.DemiBold; font.pixelSize: 16; text: sc.title }
                ApText { width: parent.width; role: "lead"; text: sc.text; visible: sc.showText && sc.text !== "" }
            }
        }
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: sap.hair }
    }
}
