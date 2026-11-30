import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Small uppercase field caption used inside cards.
Label {
    font.pixelSize: Api.fs(12)
    font.capitalization: Font.AllUppercase
    font.letterSpacing: 0.8
    color: Api.muted
    // in a layout: as wide as its text, and onto a second line when the card is narrower than that
    wrapMode: Text.WordWrap
    Layout.fillWidth: true
    Layout.maximumWidth: implicitWidth
}
