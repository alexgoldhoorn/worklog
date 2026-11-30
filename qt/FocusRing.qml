import QtQuick
import QtQuick.Templates as T

// The one keyboard focus ring: a 2 px line that shows only while `control` has the focus from the keyboard
// (Tab, a shortcut), never after a tap or click. Put it inside a control's background (or the control).
// outset > 0 draws it outside the shape with a 1 px gap, so it also shows around a filled button;
// a negative outset draws it inside (where the outside would be clipped: chips, the bottom bar).
Rectangle {
    id: ring
    property T.Control control: null
    property real outset: 3
    property real baseRadius: 8
    property color ink: Api.accent
    anchors.fill: parent
    anchors.margins: -ring.outset
    radius: Math.max(0, ring.baseRadius + ring.outset)
    color: "transparent"
    border.width: 2
    border.color: ring.ink
    // a plain Item is no Control and has no visualFocus: it binds `shown` itself
    property bool shown: !!ring.control && ring.control.visualFocus
    visible: ring.shown
}
