import QtQuick
import "../../globals"

// Search / filter input used by every overlay.
//   SearchField { id: search; placeholder: "Filter..."; onTextEdited: query = text
//                 onAccepted: activate(); onEscapePressed: close()
//                 onUpPressed: sel--; onDownPressed: sel++ }
Rectangle {
    id: root
    property string glyph: "󰍉"
    property string placeholder: "Search..."
    property alias text: field.text
    signal textEdited(string text)
    signal accepted()
    signal escapePressed()
    signal upPressed()
    signal downPressed()

    function focusInput() { field.forceActiveFocus() }
    function setText(t) { field.text = t; field.cursorPosition = t.length }

    height: Config.inputHeight
    radius: Config.radiusControl
    color: Theme.cardBg
    border.width: 1
    border.color: field.activeFocus ? Theme.accent : Theme.borderColor
    Behavior on border.color { enabled: !SystemState.themeSwitching; ColorAnim {} }

    Glyph {
        id: icon
        anchors.left: parent.left; anchors.leftMargin: Config.gapBlock
        anchors.verticalCenter: parent.verticalCenter
        size: Config.iconSm
        text: root.glyph
        color: Theme.fgAlpha(Config.alphaMeta)
    }

    TextInput {
        id: field
        anchors.left: icon.right; anchors.leftMargin: Config.gapItem
        anchors.right: parent.right; anchors.rightMargin: Config.gapBlock
        anchors.verticalCenter: parent.verticalCenter
        font.family: Theme.fontFamily; font.pixelSize: Config.textBody
        color: Theme.fg
        selectionColor: Theme.accent
        selectedTextColor: Theme.bg
        clip: true

        Label {
            anchors.verticalCenter: parent.verticalCenter
            visible: !field.text
            text: root.placeholder
            color: Theme.fgAlpha(Config.alphaMuted)
        }

        onTextChanged: root.textEdited(text)
        Keys.onUpPressed: function(e) { root.upPressed(); e.accepted = true }
        Keys.onDownPressed: function(e) { root.downPressed(); e.accepted = true }
        Keys.onReturnPressed: function(e) { root.accepted(); e.accepted = true }
        Keys.onEnterPressed: function(e) { root.accepted(); e.accepted = true }
        Keys.onEscapePressed: function(e) { root.escapePressed(); e.accepted = true }
    }
}
