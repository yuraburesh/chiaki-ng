// AnyPlay: шукаємо приставку через інтернет (PSN) і пробиваємо до неї з'єднання. Вигляд — ApConnect (192);
// далі ту саму картинку підхоплює StreamView. Цей же екран видно під час автоматичної прив'язки (registOnly).
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

import org.streetpea.chiaking

FocusScope {          // клавіші (Esc) одразу йдуть до ApConnect усередині
    id: view
    readonly property bool apConnecting: true     // наступну сторінку підключення показати без переходу
    readonly property bool reusable: !cancelling && !registOnly && errorTitle === "" && !leaveTimer.running
    property bool allowClose: false
    property bool cancelling: false
    property bool registOnly: false
    property bool registered: false
    property string errorTitle: ""
    property string errorText: ""
    property string errorDetails: ""
    property list<Item> restoreFocusItems

    function stop() {
        if (!allowClose || cancelling)
            return;
        allowClose = false;
        cancelling = true;
        Chiaki.psnCancel(false);
    }

    function fail(title, text, details) {
        if (cancelling) {
            leaveTimer.interval = 300;
        } else {
            errorTitle = title;
            errorText = text;
            errorDetails = details || "";
            leaveTimer.interval = 10000;
        }
        leaveTimer.restart();
    }

    function grabInput(item) {
        Chiaki.window.grabInput();
        restoreFocusItems.push(Window.window.activeFocusItem);
        if (item)
            item.forceActiveFocus(Qt.TabFocusReason);
    }

    function releaseInput() {
        Chiaki.window.releaseInput();
        let item = restoreFocusItems.pop();
        if (item && item.visible)
            item.forceActiveFocus(Qt.TabFocusReason);
    }

    Shortcut {
        sequence: "Ctrl+Q"
        onActivated: view.errorTitle !== "" ? root.showMainView() : view.stop()
    }

    ApConnect {
        id: page
        anchors.fill: parent
        focus: true
        since: root.connectSince
        mode: view.errorTitle !== "" ? "error" : "loading"
        step: 1
        steps: !view.registOnly
        canCancel: view.allowClose
        cancelling: view.cancelling
        title: view.errorTitle !== "" ? view.errorTitle
             : view.registered ? qsTr("PS5 прив'язано")
             : view.registOnly ? qsTr("Прив'язуємо PS5") : qsTr("Підключаємось до PS5")
        text: view.errorTitle !== "" ? view.errorText
            : view.registered ? qsTr("Тепер програма підключатиметься до неї сама")
            : view.registOnly ? qsTr("Це робиться один раз для кожного акаунта") : qsTr("Шукаємо приставку через інтернет")
        details: view.errorDetails
        onCancel: view.stop()
        onHome: root.showMainView()
    }

    Timer {
        interval: 1500
        running: true
        onTriggered: view.allowClose = true
    }

    Timer {
        id: leaveTimer
        interval: 2000
        onTriggered: root.showMainView()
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
        }
        onClosed: {
            view.releaseInput()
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

    Connections {
        target: Chiaki

        function onConnectStateChanged() {
            const help = qsTr("PS5 не відповіла. Перевір інтернет і спробуй ще раз. Якщо не допоможе, напиши нам у «Підтримку».");
            switch (Chiaki.connectState) {
                case Chiaki.PsnConnectState.LinkingConsole:
                    view.allowClose = false;
                    break;
                case Chiaki.PsnConnectState.RegisteringConsole:
                    view.registOnly = true;
                    break;
                case Chiaki.PsnConnectState.RegistrationFinished:
                    view.registered = true;
                    leaveTimer.interval = 2000;
                    leaveTimer.restart();
                    break;
                case Chiaki.PsnConnectState.DataConnectionStart:
                    view.allowClose = true;
                    break;
                case Chiaki.PsnConnectState.DataConnectionFinished:
                    view.allowClose = false;
                    break;
                case Chiaki.PsnConnectState.ConnectFailed:
                case Chiaki.PsnConnectState.ConnectFailedStart:
                    view.fail(qsTr("Не вдалося підключитись"), help);
                    break;
                case Chiaki.PsnConnectState.ConnectFailedConsoleUnreachable:
                    view.fail(qsTr("Не вдалося підключитись"), qsTr("Твоя мережа не пускає до приставки. Спробуй іншу, наприклад роздай інтернет з телефона, і підключись ще раз."));
                    break;
            }
        }

        function onSessionChanged() {
            if (!Chiaki.session && !leaveTimer.running)
                root.showMainView();
        }

        function onSessionError(title, text) {
            view.fail(qsTr("Не вдалося підключитись"), qsTr("PS5 не відповіла. Перевір інтернет і спробуй ще раз. Якщо не допоможе, напиши нам у «Підтримку»."), root.connectReason(text));
        }

        function onSessionPinDialogRequested() 
        {
            if (sessionPinDialog.opened)
                return;
            sessionPinDialog.open();
        }
    }
}
