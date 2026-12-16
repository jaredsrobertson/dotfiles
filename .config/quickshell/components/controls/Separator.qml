import QtQuick
import "../../globals"

// Horizontal rule with even space above and below (a Column child).
Item {
    property int gap: Config.gapItem
    width: parent ? parent.width : 0
    height: 2 * gap + 1
    Rectangle { y: parent.gap; width: parent.width; height: 1; color: Theme.separatorColor }
}
