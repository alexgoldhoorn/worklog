import QtQuick
import QtQuick.Controls

// A big coloured hero button with a small second line ("Pause" / "eat"). Disabled it turns neutral grey
// rather than see-through, so its label stays readable.
AbstractButton {
    id: btn
    property string subtext
    property string tip: ""   // what the button does, as a tooltip
    property color fill
    property color ink

    implicitHeight: Math.max(52, implicitContentHeight + 10)   // taller when the text is larger
    hoverEnabled: true
    Accessible.role: Accessible.Button
    Accessible.name: btn.subtext !== "" ? btn.text + ", " + btn.subtext : btn.text
    Accessible.description: btn.tip
    Accessible.onPressAction: btn.clicked()
    ToolTip.visible: hovered && btn.tip !== ""
    ToolTip.text: btn.tip
    ToolTip.delay: 600
    readonly property color inkNow: enabled ? ink : Api.muted

    background: Rectangle {
        radius: 10
        color: !btn.enabled ? Api.line2
             : btn.pressed ? Qt.darker(btn.fill, 1.15) : btn.hovered ? Qt.lighter(btn.fill, 1.06) : btn.fill
        Behavior on color { ColorAnimation { duration: 120 } }
        FocusRing { control: btn; baseRadius: 10; ink: Api.fg }
    }

    contentItem: Column {
        spacing: 0
        topPadding: 6
        Text {
            text: btn.text
            color: btn.inkNow
            font.pixelSize: Api.fs(15)
            font.weight: Font.DemiBold
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
        }
        Text {
            text: btn.subtext
            color: btn.inkNow   // full strength: on a filled button a dimmed line falls under 4.5:1
            font.pixelSize: Api.fs(11)
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }
}
