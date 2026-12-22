// AnyPlay 164: вхід без Telegram — нік і пароль (вхід або новий акаунт), код на пошту, Google, Apple.
// Telegram лишається основним способом (кнопки над цим блоком). Які способи показати — каже сервер (/api/auth/methods).
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: auth
    property var cloud: null
    property string mode: ""            // "" — кнопки способів; "password"; "register"; "email"; "code"
    property string emailSent: ""
    property string error: ""
    readonly property var m: cloud ? cloud.authMethods : ({})
    // 192: відкрито форму (нік, пошта, новий акаунт): головний екран ховає кнопки Telegram, щоб форма вміщалась на екран
    readonly property bool formOpen: mode !== ""
    readonly property bool busy: !!cloud && cloud.authBusy && !cloud.oauthWaiting   // 169: очікування браузера не блокує форму
    readonly property bool waiting: !!cloud && cloud.oauthWaiting
    spacing: 10
    AnyPlayStyle { id: ap }

    function reset() { mode = ""; error = ""; pwField.text = ""; pw2Field.text = ""; codeField.text = ""; }
    function submit() {
        error = "";
        if (mode === "password") {
            if (loginField.text.trim().length < 3 || pwField.text.length < 1) { error = qsTr("Впиши нік і пароль"); return; }
            cloud.loginPassword(loginField.text, pwField.text);
        } else if (mode === "register") {
            if (loginField.text.trim().length < 3) { error = qsTr("Нік: від 3 до 24 символів, латинські літери, цифри, «_» і «.»"); return; }
            if (pwField.text.length < 6) { error = qsTr("Пароль: щонайменше 6 символів"); return; }
            if (pwField.text !== pw2Field.text) { error = qsTr("Паролі не збігаються"); return; }
            cloud.registerPassword(loginField.text, pwField.text, nameField.text);
        } else if (mode === "email") {
            if (emailField.text.indexOf("@") < 1) { error = qsTr("Перевір адресу пошти"); return; }
            emailSent = emailField.text.trim();
            cloud.emailStart(emailSent);
        } else if (mode === "code") {
            if (codeField.text.trim().length < 4) { error = qsTr("Впиши код з листа"); return; }
            cloud.emailVerify(emailSent, codeField.text);
        }
    }

    Component.onCompleted: if (cloud) cloud.loadAuthMethods()
    Connections {
        target: auth.cloud
        function onAuthError(text) { auth.error = text; }
        function onEmailCodeSent() { auth.mode = "code"; auth.error = ""; codeField.forceActiveFocus(); }
    }

    // ── вибір способу ──
    RowLayout {
        visible: auth.mode === ""
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 6
        spacing: 12
        Rectangle { Layout.preferredWidth: 60; height: 1; color: ap.edge }
        ApText { role: "small"; text: qsTr("або") }
        Rectangle { Layout.preferredWidth: 60; height: 1; color: ap.edge }
    }
    Flow {
        id: ways
        visible: auth.mode === ""
        Layout.alignment: Qt.AlignHCenter
        // рівно по ширині кнопок, щоб стояли по центру (у вузькому вікні — у два рядки)
        readonly property real rowW: {
            let w = 0, n = 0;
            for (let i = 0; i < children.length; i++)
                if (children[i].visible && children[i].width > 0) { w += children[i].width; n++; }
            return w + Math.max(0, n - 1) * spacing;
        }
        Layout.preferredWidth: Math.min(auth.width, rowW)
        spacing: 10
        ApButton { ghost: true; small: true; text: qsTr("Нік і пароль"); onClicked: { auth.mode = "password"; loginField.forceActiveFocus(); } }
        ApButton { visible: !!auth.m.email; ghost: true; small: true; text: qsTr("Код на пошту"); onClicked: { auth.mode = "email"; emailField.forceActiveFocus(); } }
        ApButton { visible: !!auth.m.google; ghost: true; small: true; enabled: !auth.busy; text: "Google"; onClicked: { auth.error = ""; auth.cloud.oauthStart("google"); } }
        ApButton { visible: !!auth.m.apple; ghost: true; small: true; enabled: !auth.busy; text: "Apple"; onClicked: { auth.error = ""; auth.cloud.oauthStart("apple"); } }
    }
    ApText {
        visible: auth.waiting
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        role: "small"
        text: qsTr("Заверши вхід у браузері — програма продовжить сама")
    }
    ApButton {
        visible: auth.waiting
        Layout.alignment: Qt.AlignHCenter
        ghost: true; small: true
        text: qsTr("Скасувати")
        onClicked: auth.cloud.cancelOauth()
    }

    // ── форма ──
    ColumnLayout {
        visible: auth.formOpen
        Layout.alignment: Qt.AlignHCenter
        Layout.fillWidth: true
        Layout.maximumWidth: 480   // поля й усі кнопки форми однакової ширини
        Layout.topMargin: 4
        spacing: 10
        ApText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            role: "lead"
            text: auth.mode === "register" ? qsTr("Новий акаунт AnyPlay")
                : auth.mode === "email" ? qsTr("Надішлемо код на пошту")
                : auth.mode === "code" ? qsTr("Код надіслано на %1").arg(auth.emailSent)
                : qsTr("Вхід за ніком і паролем")
        }
        ApField {
            id: nameField
            visible: auth.mode === "register"
            Layout.fillWidth: true
            placeholderText: qsTr("Ім'я (бачитимуть друзі)")
            maximumLength: 40
            KeyNavigation.tab: loginField
        }
        ApField {
            id: loginField
            visible: auth.mode === "password" || auth.mode === "register"
            Layout.fillWidth: true
            placeholderText: auth.mode === "register" ? qsTr("Нік латиницею, наприклад, yura_play") : qsTr("Нік")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhPreferLowercase
            maximumLength: 24
            onAccepted: pwField.forceActiveFocus()
        }
        ApField {
            id: pwField
            visible: auth.mode === "password" || auth.mode === "register"
            Layout.fillWidth: true
            placeholderText: qsTr("Пароль")
            echoMode: TextInput.Password
            onAccepted: auth.mode === "register" ? pw2Field.forceActiveFocus() : auth.submit()
        }
        ApField {
            id: pw2Field
            visible: auth.mode === "register"
            Layout.fillWidth: true
            placeholderText: qsTr("Пароль ще раз")
            echoMode: TextInput.Password
            onAccepted: auth.submit()
        }
        ApField {
            id: emailField
            visible: auth.mode === "email"
            Layout.fillWidth: true
            placeholderText: qsTr("Твоя пошта")
            inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
            onAccepted: auth.submit()
        }
        ApField {
            id: codeField
            visible: auth.mode === "code"
            Layout.fillWidth: true
            placeholderText: qsTr("Код з листа")
            horizontalAlignment: TextInput.AlignHCenter
            font.letterSpacing: text.length > 0 ? 6 : 0
            inputMethodHints: Qt.ImhDigitsOnly
            maximumLength: 8
            onAccepted: auth.submit()
        }
        ApText {
            visible: auth.error !== ""
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            role: "small"
            color: ap.bad
            text: auth.error
        }
        ApButton {
            Layout.fillWidth: true
            enabled: !auth.busy
            text: auth.busy ? qsTr("Зачекай…")
                : auth.mode === "register" ? qsTr("Створити акаунт")
                : auth.mode === "email" ? qsTr("Надіслати код")
                : qsTr("Увійти")
            onClicked: auth.submit()
        }
        // 192: другорядні дії того ж розміру, що й головна кнопка, одна під одною
        ApButton {
            visible: auth.mode === "password" || auth.mode === "register"
            Layout.fillWidth: true
            ghost: true
            text: auth.mode === "register" ? qsTr("Уже є акаунт") : qsTr("Створити акаунт")
            onClicked: { auth.error = ""; auth.mode = auth.mode === "register" ? "password" : "register"; }
        }
        ApButton {
            visible: auth.mode === "code"
            Layout.fillWidth: true
            ghost: true
            text: qsTr("Надіслати ще раз")
            enabled: !auth.busy
            onClicked: auth.cloud.emailStart(auth.emailSent)
        }
        ApButton {
            Layout.fillWidth: true
            ghost: true
            text: qsTr("Інший спосіб")
            onClicked: auth.reset()
        }
    }
}
