import QtQuick
import "../../globals"

// Fade at the bottom edge of a scrolled area while more content is below.
//   ScrollFade { target: list }   (anchors itself to the target's bottom)
Rectangle {
    id: root
    property Flickable target
    anchors.bottom: target ? target.bottom : undefined
    anchors.left: target ? target.left : undefined
    anchors.right: target ? target.right : undefined
    height: 24
    visible: !!target && target.contentHeight > target.height && !target.atYEnd
    gradient: Gradient {
        GradientStop { position: 0.0; color: "transparent" }
        GradientStop { position: 1.0; color: Theme.panelBg }
    }
}
