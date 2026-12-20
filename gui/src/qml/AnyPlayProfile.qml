// AnyPlay 164: профіль — аватарка, ім'я, нік, пароль, що бачать друзі; і всі акаунти на цьому пристрої (як у Steam).
import QtQuick
import QtQuick.Layouts

import org.streetpea.chiaking

GridLayout {
    id: prof
    property var cloud: null
    property real leftW: 600
    property real rightW: 400
    property bool twoCol: true
    property real colGap: 28
    signal toast(string text)
    signal askLogout()
    readonly property var p: cloud ? cloud.profile : ({})
    columns: twoCol ? 2 : 1
    columnSpacing: colGap
    rowSpacing: 28
    AnyPlayStyle { id: ap }

    function syncFields() {
        nameField.text = p.name || "";
        loginField.text = p.login || "";
    }
    onPChanged: {
        syncPrivacy();
        if (!nameField.activeFocus && !loginField.activeFocus) syncFields();
    }
    // 191: перемикачі «Що бачать друзі» міняються одразу під пальцем (не чекаючи сервера); якщо зберегти не вдалось,
    // повертаються назад до того, що каже сервер
    function syncPrivacy() {
        swOnline.checked = !p.hideOnline;
        swGame.checked = !p.hideGame;
    }
    function setPrivacy(key, show) {
        if (!cloud) return;
        if (key === "hideOnline") swOnline.checked = show; else swGame.checked = show;
        var v = {};
        v[key] = !show;
        cloud.saveProfile(v);
    }
    Component.onCompleted: { syncFields(); if (cloud) cloud.loadProfile(); }
    Connections {
        target: prof.cloud
        function onAuthError(text) { prof.syncPrivacy(); prof.toast(text); }
    }

    ApCard {
        Layout.preferredWidth: prof.leftW
        Layout.maximumWidth: prof.leftW
        Layout.alignment: Qt.AlignTop
        spacing: 14
        ApText { role: "h2"; text: qsTr("Мій профіль") }
        RowLayout {
            spacing: 18
            ApAvatar {
                id: bigAv
                size: 96
                source: prof.p.avatar || ""
                name: prof.p.name || ""
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: changeAv.clicked()
                }
            }
            ColumnLayout {
                spacing: 8
                ApText { role: "lead"; text: prof.p.name || "" ; Layout.fillWidth: true; elide: Text.ElideRight }
                ApText {
                    role: "small"
                    text: prof.p.login ? "@" + prof.p.login : (prof.p.username ? "@" + prof.p.username : qsTr("Нік ще не вибрано"))
                }
                Flow {
                    spacing: 8
                    ApButton {
                        id: changeAv
                        small: true
                        text: prof.p.avatar ? qsTr("Змінити фото") : qsTr("Додати фото")
                        onClicked: {
                            const url = Chiaki.settings.anyplayPickImage();
                            if (url) prof.cloud.uploadAvatar(url);
                        }
                    }
                    ApButton { visible: !!prof.p.avatar; small: true; ghost: true; text: qsTr("Прибрати"); onClicked: prof.cloud.removeAvatar() }
                }
            }
        }
        ApText { role: "cap"; text: qsTr("Ім'я"); Layout.topMargin: 6 }
        ApField { id: nameField; Layout.fillWidth: true; maximumLength: 40; placeholderText: qsTr("Як тебе бачать друзі") }
        ApText { role: "cap"; text: qsTr("Нік") }
        ApField {
            id: loginField
            Layout.fillWidth: true
            maximumLength: 24
            placeholderText: qsTr("Латиницею, за ним тебе знайдуть друзі")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhPreferLowercase
        }
        ApText {
            Layout.fillWidth: true
            role: "small"
            text: qsTr("З ніком і паролем можна входити без Telegram, на будь-якому пристрої.")
        }
        ApText { role: "cap"; text: prof.p.hasPassword ? qsTr("Новий пароль") : qsTr("Пароль для входу без Telegram") }
        ApField { id: pwField; Layout.fillWidth: true; echoMode: TextInput.Password; placeholderText: prof.p.hasPassword ? qsTr("Залиш порожнім, щоб не міняти") : qsTr("Щонайменше 6 символів") }
        ApButton {
            Layout.topMargin: 4
            minWidth: 220
            text: qsTr("Зберегти")
            onClicked: {
                const v = {};
                if (nameField.text.trim() !== (prof.p.name || "")) v.name = nameField.text.trim();
                if (loginField.text.trim().toLowerCase() !== (prof.p.login || "")) v.login = loginField.text.trim();
                if (pwField.text !== "") {
                    if (pwField.text.length < 6) { prof.toast(qsTr("Пароль: щонайменше 6 символів")); return; }
                    v.password = pwField.text;
                }
                if (Object.keys(v).length === 0) { prof.toast(qsTr("Нічого не змінено")); return; }
                prof.cloud.saveProfile(v);
                pwField.text = "";
            }
        }
    }

    ColumnLayout {
        Layout.preferredWidth: prof.rightW
        Layout.maximumWidth: prof.rightW
        Layout.alignment: Qt.AlignTop
        spacing: 28
        ApCard {
            Layout.fillWidth: true
            spacing: 14
            ApText { role: "h2"; text: qsTr("Що бачать друзі") }
            RowLayout {
                Layout.fillWidth: true
                spacing: 14
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    ApText { text: qsTr("Показувати, що я онлайн"); Layout.fillWidth: true; wrapMode: Text.WordWrap }
                    ApText {   // 191: підпис про те, що зараз увімкнено (а не завжди «Вимкнено: …»)
                        role: "small"; Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: swOnline.checked ? qsTr("Друзі бачать, коли ти в мережі") : qsTr("Вимкнено: друзі бачать тебе не в мережі")
                    }
                }
                ApSwitch { id: swOnline; checked: !prof.p.hideOnline; onToggled: (on) => prof.setPrivacy("hideOnline", on) }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 14
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    ApText { text: qsTr("Показувати, що я граю"); Layout.fillWidth: true; wrapMode: Text.WordWrap }
                    ApText {
                        role: "small"; Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: swGame.checked ? qsTr("Друзі бачать, що ти граєш і в яку гру") : qsTr("Вимкнено: друзі не бачать, що ти зараз у грі")
                    }
                }
                ApSwitch { id: swGame; checked: !prof.p.hideGame; onToggled: (on) => prof.setPrivacy("hideGame", on) }
            }
        }
        ApCard {
            Layout.fillWidth: true
            spacing: 10
            ApText { role: "h2"; text: qsTr("Акаунти") }
            ApText {
                Layout.fillWidth: true
                role: "small"
                text: qsTr("Як у Steam: кілька акаунтів на одному пристрої, перемикання одним натисканням.")
            }
            Repeater {
                model: prof.cloud ? prof.cloud.accounts : []
                Rectangle {
                    id: arow
                    required property var modelData
                    Layout.fillWidth: true
                    height: 60
                    radius: ap.radius
                    color: modelData.current ? "#2e1a3a" : (aArea.containsMouse ? ap.glassHi : "transparent")
                    border.width: modelData.current ? 1 : 0; border.color: ap.accent
                    MouseArea {
                        id: aArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: arow.modelData.current ? Qt.ArrowCursor : Qt.PointingHandCursor
                        onClicked: if (!arow.modelData.current) prof.cloud.switchAccount(arow.modelData.id)
                    }
                    ApAvatar {
                        id: rav
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        size: 40
                        source: arow.modelData.avatar || ""
                        name: arow.modelData.name || ""
                    }
                    Column {
                        anchors { left: rav.right; leftMargin: 12; right: rtag.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Text { width: parent.width; text: arow.modelData.name || "?"; color: ap.ink; font.family: ap.body; font.pixelSize: 15; elide: Text.ElideRight }
                        Text { width: parent.width; visible: !!arow.modelData.login; text: "@" + (arow.modelData.login || ""); color: ap.mute; font.family: ap.body; font.pixelSize: 12; elide: Text.ElideRight }
                    }
                    Text {
                        id: rtag
                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        text: arow.modelData.current ? qsTr("зараз") : qsTr("Перейти")
                        color: arow.modelData.current ? ap.cyan : ap.mute
                        font.family: ap.body; font.pixelSize: 13
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 10
                ApButton { small: true; text: qsTr("+ Додати акаунт"); onClicked: prof.cloud.addAccount() }
                ApButton { small: true; ghost: true; danger: false; text: qsTr("Вийти з цього акаунта"); onClicked: prof.askLogout() }
            }
        }
    }
}
