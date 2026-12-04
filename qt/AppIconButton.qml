import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The one icon-only button: a single glyph, always with an accessible name (and the same text as a tooltip).
// The glyph set is fixed: ‹ › step, ⋮ more, ✓ approve, ✗ reject, × delete, ✎ edit, ↺ reset, ↑ ↓ give a gap to the block above or below. Api.hit square (40, on Android 48).
// Set `name` (what a screen reader says); `text` is the glyph.
ToolButton {
    id: btn
    property string name: ""
    property color ink: Api.fg
    property bool tipSuppressed: false   // a menu opened from this button covers the tooltip
    hoverEnabled: true
    implicitWidth: Api.hit
    implicitHeight: Api.hit
    padding: 0
    font.pixelSize: Api.fs(22)
    font.capitalization: Font.MixedCase
    Accessible.name: btn.name
    Accessible.role: Accessible.Button
    ToolTip.visible: hovered && btn.name !== "" && !btn.tipSuppressed
    ToolTip.text: btn.name

    FocusRing { control: btn; outset: -2; baseRadius: btn.width / 2 }

    contentItem: Label {
        text: btn.text
        font: btn.font
        color: btn.enabled ? btn.ink : Api.muted
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}
