import QtQuick
import QtQuick.Controls
import qs.services

TextField {
    id: root

    implicitWidth: Theme.sp(260)
    implicitHeight: Math.max(Theme.px(40), contentHeight + Theme.sp(16))
    padding: Theme.sp(12)
    selectByMouse: true
    color: Theme.m3onSurface
    placeholderTextColor: Theme.m3onSurfaceVariant
    selectionColor: Theme.m3primary
    selectedTextColor: Theme.m3onPrimary
    font.family: Theme.font.family
    font.pixelSize: Theme.size.bodyLarge

    background: Rectangle {
        radius: Theme.rounding.small
        color: Theme.m3surfaceContainerHighest
        border.width: root.activeFocus ? 2 : 0
        border.color: Theme.m3primary
    }
}
