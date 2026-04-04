import QtQuick 2.15
import SddmComponents 2.0

Rectangle {
    id: root
    width: Screen.width
    height: Screen.height
    color: config.bg || "#1a1b26"

    property color bgColor: config.bg || "#1a1b26"
    property color fgColor: config.fg || "#a9b1d6"
    property color accentColor: config.accent || "#7aa2f7"
    property color surfaceColor: config.surface2 || "#24283b"
    property color redColor: config.red || "#f7768e"
    property string fontFamily: config.fontFamily || "JetBrainsMono Nerd Font"

    // Login state
    property bool loginFailed: false
    property bool loggingIn: false

    // =========================================================================
    // Background — wallpaper with fallback to solid color
    // =========================================================================

    Image {
        id: wallpaper
        anchors.fill: parent
        source: config.wallpaper || ""
        fillMode: Image.PreserveAspectCrop
        visible: status === Image.Ready
        asynchronous: true
    }

    

    // =========================================================================
    // Login Fields — floating, centered in the wallpaper image area
    // Composed wallpaper image is 50% of monitor, centered on canvas
    // so screen center = image center
    // =========================================================================

    Item {
        id: loginPanel
        anchors.centerIn: parent
        width: 320
        height: panelContent.implicitHeight

        Column {
            id: panelContent
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 16

            // Username field
            Rectangle {
                width: parent.width
                height: 44
                radius: 8
                color: root.surfaceColor
                border.color: usernameField.activeFocus ? root.accentColor : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.15)
                border.width: usernameField.activeFocus ? 2 : 1

                Behavior on border.color { ColorAnimation { duration: 150 } }

                TextInput {
                    id: usernameField
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: root.fontFamily
                    font.pixelSize: 14
                    color: root.fgColor
                    selectionColor: root.accentColor
                    selectedTextColor: root.bgColor
                    clip: true

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !usernameField.text && !usernameField.activeFocus
                        text: "Username"
                        color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.3)
                        font: usernameField.font
                    }

                    Keys.onTabPressed: passwordField.forceActiveFocus()
                    Keys.onReturnPressed: attemptLogin()
                    Keys.onEnterPressed: attemptLogin()
                }
            }

            // Password field
            Rectangle {
                width: parent.width
                height: 44
                radius: 8
                color: root.surfaceColor
                border.color: passwordField.activeFocus ? root.accentColor
                    : (root.loginFailed ? root.redColor : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.15))
                border.width: (passwordField.activeFocus || root.loginFailed) ? 2 : 1

                Behavior on border.color { ColorAnimation { duration: 150 } }

                TextInput {
                    id: passwordField
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: root.fontFamily
                    font.pixelSize: 14
                    color: root.fgColor
                    selectionColor: root.accentColor
                    selectedTextColor: root.bgColor
                    echoMode: TextInput.Password
                    clip: true

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !passwordField.text && !passwordField.activeFocus
                        text: "Password"
                        color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.3)
                        font: passwordField.font
                    }

                    Keys.onTabPressed: usernameField.forceActiveFocus()
                    Keys.onReturnPressed: attemptLogin()
                    Keys.onEnterPressed: attemptLogin()
                }
            }

            // Error message
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                font.family: root.fontFamily
                font.pixelSize: 12
                color: root.redColor
                text: root.loginFailed ? "Authentication failed" : ""
                opacity: root.loginFailed ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }
        }
    }

    // =========================================================================
    // Login Logic
    // =========================================================================

    property int sessionIndex: {
        for (var i = 0; i < sessionModel.rowCount(); i++) {
            var name = sessionModel.data(sessionModel.index(i, 0), Qt.DisplayRole);
            if (name && name.toLowerCase().indexOf("hyprland") >= 0) return i;
        }
        return 0;
    }

    function attemptLogin() {
        if (loggingIn) return;
        if (!usernameField.text || !passwordField.text) {
            if (!usernameField.text) usernameField.forceActiveFocus();
            else passwordField.forceActiveFocus();
            return;
        }
        loggingIn = true;
        loginFailed = false;
        sddm.login(usernameField.text, passwordField.text, sessionIndex);
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            loggingIn = false;
            loginFailed = true;
            passwordField.text = "";
            passwordField.forceActiveFocus();
            failResetTimer.restart();
        }
        function onLoginSucceeded() {
            loggingIn = false;
        }
    }

    Timer {
        id: failResetTimer
        interval: 3000
        onTriggered: root.loginFailed = false
    }

    Component.onCompleted: {
        focusTimer.start();
    }

    Timer {
        id: focusTimer
        interval: 200
        onTriggered: usernameField.forceActiveFocus()
    }

    MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: {
            usernameField.focus = false;
            passwordField.focus = false;
        }
    }
}
