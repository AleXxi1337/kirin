import QtQuick

// The video's position, as kirin's ValueSlider: the played part primary,
// the rest a container, a bar for a handle with a gap on each side.
// Dragging or clicking moves it (moved(), 0..1).
Item {
    id: root

    property real value: 0
    readonly property bool dragging: area.pressed
    readonly property real shown: dragging ? area.dragValue : Math.max(0, Math.min(1, value))
    readonly property real handleX: shown * width
    readonly property int gap: Math.max(2, Look.px(3))

    signal moved(real value)

    implicitHeight: Look.px(24)

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, root.handleX - root.gap - 2)
        height: Look.px(8)
        radius: height / 2
        color: Look.primary
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: Math.min(root.width, root.handleX + root.gap + 2)
        width: Math.max(0, root.width - x)
        height: Look.px(8)
        radius: height / 2
        color: Look.secondaryContainer
    }

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: root.handleX - 2
        width: 4
        height: root.height
        radius: 2
        color: Look.primary
    }

    MouseArea {
        id: area

        property real dragValue: 0

        function at(x: real): real {
            return Math.max(0, Math.min(1, x / root.width));
        }

        anchors.fill: parent
        anchors.topMargin: -8
        anchors.bottomMargin: -8
        cursorShape: Qt.PointingHandCursor
        onPressed: mouse => {
            dragValue = at(mouse.x);
            root.moved(dragValue);
        }
        onPositionChanged: mouse => {
            if (!pressed)
                return;
            dragValue = at(mouse.x);
            root.moved(dragValue);
        }
    }
}
