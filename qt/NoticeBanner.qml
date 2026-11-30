import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// A tinted message (wraps onto more lines when it is long); level is "error", "warn" or "info". Tappable when `tappable`, and always when
// it is the login error, which opens Settings.
Pane {
    id: banner
    property string text
    property string level: "info"
    property bool tappable: false
    signal tapped()

    readonly property bool isLogin: text.indexOf(Api.loginMessage) >= 0
    // the login error has its own Settings button for the keyboard; a tappable banner is a button itself
    readonly property bool acts: tappable && !isLogin
    readonly property color tone: level === "error" ? Api.errorColor
                                : level === "warn" ? Api.warnColor : Api.infoColor

    Layout.fillWidth: true
    Layout.leftMargin: 12
    Layout.rightMargin: 12
    padding: 12
    Material.background: Qt.alpha(tone, 0.15)
    Material.elevation: 0
    Material.roundedScale: Material.SmallScale
    background: Rectangle {
        color: banner.Material.background
        radius: 4
        FocusRing { control: banner; baseRadius: 4; ink: Api.fg }
    }
    activeFocusOnTab: banner.acts
    Accessible.role: banner.acts ? Accessible.Button : Accessible.StaticText
    Accessible.name: banner.text
    Accessible.onPressAction: if (banner.acts) banner.tapped()
    Keys.onReturnPressed: event => banner.keyTap(event)
    Keys.onEnterPressed: event => banner.keyTap(event)
    Keys.onSpacePressed: event => banner.keyTap(event)
    function keyTap(event) {
        event.accepted = banner.acts
        if (banner.acts)
            banner.tapped()
    }

    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 10
        Label {
            text: banner.level === "info" ? "ⓘ" : "⚠"
            color: banner.tone
            font.pixelSize: Api.fs(16)
        }
        Label {
            text: banner.text
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        Label {
            visible: banner.tappable
            text: "›"
            font.pixelSize: Api.fs(18)
            color: Api.muted
        }
        AppButton {
            visible: banner.isLogin
            text: qsTr("Settings")
            flat: true
            flatInk: banner.tone
            topInset: 0
            bottomInset: 0
            onClicked: Api.settingsRequested()
        }
    }

    TapHandler {
        enabled: banner.tappable || banner.isLogin
        onTapped: banner.isLogin ? Api.settingsRequested() : banner.tapped()
    }
}
