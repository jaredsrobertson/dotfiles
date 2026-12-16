import QtQuick
import "../../globals"

// Body of a collapsible section: height animates open/closed (no jump).
//   CollapsibleHeader { expanded: x; onToggled: x = !x }
//   Collapsible { expanded: x; Repeater { ... } }
Item {
    id: root
    property bool expanded: false
    property alias spacing: col.spacing
    default property alias content: col.data

    width: parent ? parent.width : 0
    height: expanded ? col.implicitHeight : 0
    visible: height > 0
    clip: true
    Behavior on height { Anim {} }

    Column { id: col; width: root.width }
}
