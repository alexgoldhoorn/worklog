import QtQuick
import QtQuick.Controls

// The round "+" of a card: an accent disc with its label in Api.accentFg (see AppButton for why).
Button {
    id: btn
    hoverEnabled: true
    implicitWidth: Api.hit
    implicitHeight: Api.hit
    padding: 0
    // the hit area is Api.hit square (40, on Android 48); the pill stays 40 x 28
    topInset: (Api.hit - 28) / 2
    bottomInset: (Api.hit - 28) / 2
    leftInset: (Api.hit - 40) / 2
    rightInset: (Api.hit - 40) / 2

    background: Rectangle {
        radius: width / 2
        color: !btn.enabled ? Api.line2 : btn.down ? Qt.darker(Api.accent, 1.15) : btn.hovered ? Qt.lighter(Api.accent, 1.06) : Api.accent
        FocusRing { control: btn; baseRadius: parent.radius }
    }
    contentItem: Label {
        text: btn.text
        font: btn.font
        color: btn.enabled ? Api.accentFg : Api.muted
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}
