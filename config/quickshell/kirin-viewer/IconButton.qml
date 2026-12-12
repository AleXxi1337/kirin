import QtQuick

// A round button over the picture: an icon, and a label beside it if given
// (then a pill).
Rectangle {
    id: root

    property string icon
    property string label
    property bool checked: false
    readonly property bool hovered: hover.hovered

    signal clicked

    implicitHeight: Look.px(40)
    implicitWidth: label ? row.implicitWidth + Look.px(28) : implicitHeight
    radius: height / 2
    color: checked ? Look.primary : Look.container

    Behavior on color {
        ColorAnimation {
            duration: 150
        }
    }

    // State layer: hover and press.
    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: root.checked ? Look.onPrimary : Look.onSurface
        opacity: tap.pressed ? 0.12 : hover.hovered ? 0.08 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: 100
            }
        }
    }

    Row {
        id: row

        anchors.centerIn: parent
        spacing: Look.px(6)

        Icon {
            size: Look.px(20)
            text: root.icon
            color: root.checked ? Look.onPrimary : Look.onSurface
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            visible: root.label !== ""
            text: root.label
            color: root.checked ? Look.onPrimary : Look.onSurface
            font.family: Look.fontFamily
            font.pixelSize: Look.px(13)
            font.weight: Font.Medium
            font.features: ({ tnum: 1 })
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    HoverHandler {
        id: hover

        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        id: tap

        onTapped: root.clicked()
    }
}
