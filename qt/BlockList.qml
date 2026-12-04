pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The blocks of one day with the gaps between them; tapping a row asks to edit it. The day's
// work-calendar meetings that no meeting block covers yet are grey rows among them (as the web's
// Timer table): + Add logs one (the server cuts it out of what was logged there), × dismisses it.
ColumnLayout {
    id: root
    property var blocks: []
    property var meetings: []     // the day's `meetings` from /api/day/{date}
    property string date          // the day shown: a meeting can be added once it has started
    property bool loading: false
    property int runningId: -1
    property int liveSec: 0       // elapsed seconds of the running block, ticked by the page
    signal editRequested(var block)
    signal billableToggled(var block, var next)        // € tapped: true -> false -> null -> true
    signal fillGap(string start, string end, bool asBreak)
    // close a gap by moving one edge of a neighbour: `fields` is the PUT body for /api/blocks/{block.id}
    signal stretchRequested(var block, var fields)
    // join `block` with the one that starts where it ends (POST /api/blocks/{id}/merge-next)
    signal mergeRequested(var block)
    signal meetingAddRequested(var meeting)
    signal meetingDismissRequested(var meeting)

    // two blocks that touch and say the same thing: one block cut in two by a stop and a start
    function mergeable(a, b) {
        return !!a && !!a.end && a.end === b.start && a.type === b.type && (a.project || "") === (b.project || "")
               && (a.client || "") === (b.client || "") && a.billable === b.billable
    }

    // blocks in start order, with a {gap} item wherever nothing covers the time between two blocks
    readonly property var items: {
        const out = []
        let covered = null   // latest end so far, so an overlapping block never fakes a gap
        let last = null      // the block that ends at `covered`: the one a gap comes after
        let above = null     // the block in the row above
        for (const b of blocks.slice().sort((x, y) => x.start.localeCompare(y.start))) {
            if (covered && covered < b.start)
                out.push({ gap: true, start: covered, end: b.start, prev: last, next: b })
            else if (mergeable(above, b))
                out.push({ seam: true, prev: above, next: b })
            above = b
            if (!b.end || !covered || b.end > covered)
                last = b
            covered = !b.end ? "24:00" : (!covered || b.end > covered ? b.end : covered)
            out.push(b)
        }
        return root.withMeetings(out, root.meetings)
    }

    // `rows` with a {ghost, meeting} row for every meeting not logged yet, placed after every row
    // that starts at or before it (a seam row sits with the block below it)
    function withMeetings(rows, list) {
        const out = rows.slice()
        const at = r => r.seam ? r.next.start : r.start
        for (const m of (list || []).filter(x => !x.logged)) {
            const i = out.findIndex(r => at(r) > m.start)
            out.splice(i < 0 ? out.length : i, 0, { ghost: true, start: m.start, meeting: m })
        }
        return out
    }

    // what a screen reader says for a block's row: "09:00–10:30, work, project · client, 1:30", then
    // "running" and the warning. `live` is the running block's elapsed time ("" for a closed block).
    function rowName(b, live, warning) {
        const parts = [b.start + "–" + (b.end || ""), b.type || "",
                       [b.project, b.client].filter(x => !!x).join(" · "), live !== "" ? live : (b.duration || "")]
        if (live !== "")
            parts.push(qsTr("running"))
        if (b.auto_closed)
            parts.push(qsTr("auto-closed"))
        if (warning)
            parts.push(warning)
        return parts.filter(x => x !== "").join(", ")
    }

    // a meeting that has not started yet cannot be logged
    function notStarted(m) {
        const today = Api.today()
        return root.date > today || (root.date === today && m.start > Api.nowHHMM())
    }
    function minutes(a, b) {
        const p = a.split(":").map(Number), q = b.split(":").map(Number)
        return q[0] * 60 + q[1] - p[0] * 60 - p[1]
    }

    // the PUT body that closes a gap: the block before it ends later, or the block after it starts earlier
    // (a block still running gets require_open, as every edit of the running block)
    function stretchFields(gap, previous) {
        if (previous)
            return { end: gap.end }
        const fields = { start: gap.start }
        if (!gap.next.end)
            fields.require_open = true
        return fields
    }

    // an arrow of a gap row points at the block that takes the gap's time: ↑ the block above ends later,
    // ↓ the block below starts earlier
    function stretch(gap, down) {
        if (down)
            root.stretchRequested(gap.next, root.stretchFields(gap, false))
        else
            root.stretchRequested(gap.prev, root.stretchFields(gap, true))
    }

    spacing: 0
    Layout.fillWidth: true
    // no room for a row on one line (a narrow phone, or large text): the times stack, the duration moves
    // to the second line, the LIVE pill and the chevron make way, and the type is cut short before
    // anything runs off the card
    readonly property bool tight: width > 0 && width < 290 * Api.textScale

    BusyIndicator {
        visible: root.loading
        running: visible
        Layout.alignment: Qt.AlignHCenter
    }

    ColumnLayout {
        visible: !root.loading && root.blocks.length === 0
        spacing: 2
        Layout.fillWidth: true
        Layout.topMargin: 16
        Layout.bottomMargin: 16
        Label {
            text: qsTr("No blocks yet")
            font.pixelSize: Api.fs(14)
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }
        Label {
            text: qsTr("Press Start or the + button")
            font.pixelSize: Api.fs(12)
            color: Api.muted
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true
        }
    }

    Repeater {
        model: root.items
        delegate: ColumnLayout {
            id: row
            required property var modelData
            required property int index
            readonly property bool gap: !!row.modelData.gap
            readonly property bool seam: !!row.modelData.seam
            readonly property bool ghost: !!row.modelData.ghost
            readonly property var meeting: row.modelData.meeting || ({})
            readonly property bool isBreak: row.modelData.work_type !== "work"
            readonly property bool running: row.modelData.id === root.runningId
            readonly property bool flagged: !!row.modelData.flags
                                            && (row.modelData.flags.overlap || row.modelData.flags.start_gt_end)
            readonly property string durationText: row.gap || row.seam || row.ghost ? ""
                                                 : row.running ? Api.fmtHM(root.liveSec / 3600) : (row.modelData.duration || "")
            readonly property string flagText: !row.flagged ? ""
                                             : row.modelData.flags.start_gt_end ? qsTr("Ends before it starts")
                                             : qsTr("Overlaps an earlier block · both count in full")
            spacing: 0
            Layout.fillWidth: true

            Rectangle {
                visible: row.index > 0 && !row.gap && !row.seam
                opacity: row.ghost ? 0.5 : 1
                implicitHeight: 1
                color: Api.line
                Layout.fillWidth: true
            }

            RowLayout {   // a gap: offer to close it (stretch a neighbour) or to fill it
                visible: row.gap
                spacing: root.tight ? 0 : 4
                Layout.fillWidth: true
                Layout.leftMargin: root.tight ? 0 : 26
                implicitHeight: 40
                Item { visible: root.tight; Layout.fillWidth: true }   // the buttons stay on the right
                Label {
                    visible: !root.tight   // no room for it beside the four buttons
                    text: row.gap ? qsTr("gap %1 · %2–%3").arg(Api.fmtHM(root.minutes(row.modelData.start, row.modelData.end) / 60))
                                                          .arg(row.modelData.start).arg(row.modelData.end) : ""
                    color: Api.muted
                    font.pixelSize: Api.fs(12)
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                AppIconButton {
                    text: "↑"
                    font.pixelSize: Api.fs(18)
                    ink: Api.muted
                    name: row.gap ? qsTr("Add the gap to the block above: it ends at %1").arg(row.modelData.end) : ""
                    onClicked: root.stretch(row.modelData, false)
                }
                AppIconButton {
                    text: "↓"
                    font.pixelSize: Api.fs(18)
                    ink: Api.muted
                    name: row.gap ? qsTr("Add the gap to the block below: it starts at %1").arg(row.modelData.start) : ""
                    onClicked: root.stretch(row.modelData, true)
                }
                AppButton {
                    text: qsTr("+ work")
                    flat: true
                    leftPadding: root.tight ? 8 : 16
                    rightPadding: root.tight ? 8 : 16
                    onClicked: root.fillGap(row.modelData.start, row.modelData.end, false)
                }
                AppButton {
                    text: qsTr("+ break")
                    flat: true
                    leftPadding: root.tight ? 8 : 16
                    rightPadding: root.tight ? 8 : 16
                    onClicked: root.fillGap(row.modelData.start, row.modelData.end, true)
                }
            }

            RowLayout {   // two blocks that are really one: offer to merge them
                visible: row.seam
                spacing: 4
                Layout.fillWidth: true
                Layout.leftMargin: 26
                implicitHeight: 36
                Label {
                    text: qsTr("same as above")
                    color: Api.muted
                    font.pixelSize: Api.fs(12)
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                AppButton {
                    text: qsTr("Merge")
                    flat: true
                    Accessible.name: qsTr("Merge the two blocks into one")
                    onClicked: root.mergeRequested(row.modelData.prev)
                }
            }

            RowLayout {   // a meeting from the work calendar, not logged yet: grey
                visible: row.ghost
                spacing: 12
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 4
                implicitHeight: 52
                Rectangle {
                    implicitWidth: 6
                    Layout.fillHeight: true
                    Layout.topMargin: 6
                    Layout.bottomMargin: 6
                    radius: 3
                    color: "transparent"
                    border.color: Api.muted
                    border.width: 1
                }
                Label {
                    text: row.ghost ? row.meeting.start + "–" + (root.tight ? "\n" : "") + row.meeting.end : ""
                    color: Api.muted
                    font.pixelSize: Api.fs(14)
                    font.features: { "tnum": 1 }
                    Layout.preferredWidth: Math.ceil((root.tight ? 52 : 96) * Api.textScale)
                }
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    Label {
                        text: row.ghost ? row.meeting.title || qsTr("(no title)") : ""
                        color: Api.muted
                        font.italic: true
                        font.pixelSize: Api.fs(14)
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Label {
                        text: !row.ghost ? "" : [qsTr("meet"), row.meeting.pending ? qsTr("not synced yet") : "",
                                                 row.meeting.dismissed ? qsTr("dismissed") : ""].filter(x => !!x).join(" · ")
                        color: Api.muted
                        font.pixelSize: Api.fs(12)
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                AppButton {
                    id: addMeeting
                    text: qsTr("+ Add")
                    flat: true
                    enabled: row.ghost && !root.notStarted(row.meeting)
                    Accessible.name: qsTr("Add %1 as a meeting").arg(row.meeting.title || "")
                    ToolTip.visible: hovered
                    ToolTip.text: addMeeting.enabled ? qsTr("Add as a meeting block; work logged at that time makes room for it")
                                                     : qsTr("Can be added once it has started")
                    onClicked: root.meetingAddRequested(row.meeting)
                }
                AppIconButton {
                    visible: !row.meeting.dismissed
                    text: "×"
                    font.pixelSize: Api.fs(18)
                    ink: Api.muted
                    name: qsTr("Dismiss for today")
                    onClicked: root.meetingDismissRequested(row.meeting)
                }
            }

            ItemDelegate {
                id: blockRow
                visible: !row.gap && !row.seam && !row.ghost
                implicitHeight: Math.round(56 * Math.max(1, Api.textScale))   // two lines of larger text need the room
                leftPadding: 8
                rightPadding: 8
                Layout.fillWidth: true
                onClicked: root.editRequested(row.modelData)
                Accessible.name: root.rowName(row.modelData, row.running ? Api.fmtHM(root.liveSec / 3600) : "", row.flagText)

                background: Rectangle {
                    radius: 8
                    color: row.running ? Qt.alpha(Api.workColor, 0.08) : "transparent"
                    FocusRing { control: blockRow; outset: -2 }
                }

                contentItem: RowLayout {
                    spacing: 12
                    Rectangle {
                        implicitWidth: 6
                        Layout.fillHeight: true
                        Layout.topMargin: 6
                        Layout.bottomMargin: 6
                        radius: 3
                        color: row.flagged ? Api.errorColor : row.isBreak ? Api.breakColor : Api.workColor
                        opacity: row.modelData.end || row.running ? 1 : 0.6
                    }
                    Label {
                        text: row.modelData.start + "–" + (root.tight ? "\n" : "") + (row.modelData.end || "")
                        font.pixelSize: Api.fs(14)
                        font.features: { "tnum": 1 }
                        Layout.preferredWidth: Math.ceil((root.tight ? 52 : 96) * Api.textScale)
                    }
                    ColumnLayout {
                        spacing: 0
                        Layout.fillWidth: true
                        RowLayout {
                            spacing: 6
                            Layout.fillWidth: true
                            Rectangle {   // the type as a tag, coloured like the web table
                                radius: 6
                                color: row.isBreak ? Api.breakBg : Api.workBg
                                implicitWidth: Math.ceil(typeTag.implicitWidth) + 12   // whole pixels: the layout rounds, and a hair less cuts the label
                                implicitHeight: typeTag.implicitHeight + 4
                                Layout.fillWidth: true   // may shrink (the label is cut), never grows
                                Layout.maximumWidth: implicitWidth
                                Layout.minimumWidth: Math.min(implicitWidth, 28)
                                Label {
                                    id: typeTag
                                    anchors.centerIn: parent
                                    width: Math.min(Math.ceil(implicitWidth), parent.width - 12)
                                    elide: Text.ElideRight
                                    text: row.modelData.type || ""
                                    color: row.isBreak ? Api.breakColor : Api.workColor
                                    font.pixelSize: Api.fs(13)
                                    font.weight: Font.DemiBold
                                }
                            }
                            AbstractButton {   // billable: tap to cycle yes / no / unset
                                id: bill
                                visible: !row.isBreak
                                readonly property var value: row.modelData.billable
                                // The hit area is Api.hit square (40, on Android 48) and reaches past the
                                // line it sits on, so a tap just beside the sign still lands here and not on
                                // the row (which opens the editor); the hover tint stays 40 x 40.
                                implicitWidth: Api.hit
                                implicitHeight: Api.hit
                                Layout.topMargin: -(Api.hit - 24) / 2
                                Layout.bottomMargin: -(Api.hit - 24) / 2
                                Layout.leftMargin: 2
                                Layout.rightMargin: 2
                                hoverEnabled: true
                                Accessible.role: Accessible.Button
                                Accessible.name: qsTr("Billable: %1").arg(bill.value === true ? qsTr("yes")
                                                 : bill.value === false ? qsTr("no") : qsTr("not set"))
                                Accessible.description: qsTr("Tap to cycle yes, no, not set")
                                Accessible.onPressAction: bill.clicked()
                                onClicked: root.billableToggled(row.modelData, value === true ? false : value === false ? null : true)
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Billable: %1. Tap to change (%2 yes, ✗ no, – not set)")
                                              .arg(bill.value === true ? qsTr("yes") : bill.value === false ? qsTr("no") : qsTr("not set")).arg(Api.currency)
                                background: Item {
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 40
                                        height: 40
                                        radius: 6
                                        color: bill.hovered ? Api.line2 : "transparent"
                                        FocusRing { control: bill; outset: -2; baseRadius: 6 }
                                    }
                                }
                                contentItem: Text {
                                    text: bill.value === true ? Api.currency : bill.value === false ? "✗" : "–"
                                    color: bill.value === true ? Api.workColor : Api.faint
                                    font.weight: Font.Bold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                            AbstractButton {   // the warning: hover or tap shows what is wrong (it is in the row's name too)
                                id: flag
                                visible: row.flagged
                                property bool shown: false
                                implicitWidth: Api.hit - 8
                                implicitHeight: Api.hit
                                Layout.topMargin: -(Api.hit - 24) / 2
                                Layout.bottomMargin: -(Api.hit - 24) / 2
                                hoverEnabled: true
                                Accessible.role: Accessible.Button
                                Accessible.name: row.flagText
                                Accessible.onPressAction: flag.clicked()
                                onClicked: {
                                    flag.shown = !flag.shown
                                    if (flag.shown)
                                        flagTimer.restart()
                                }
                                Timer { id: flagTimer; interval: 5000; onTriggered: flag.shown = false }
                                ToolTip.visible: flag.visible && (flag.hovered || flag.shown)
                                ToolTip.text: row.flagText
                                background: Rectangle {
                                    radius: 6
                                    color: flag.hovered ? Api.line2 : "transparent"
                                    FocusRing { control: flag; outset: -2; baseRadius: 6 }
                                }
                                contentItem: Text {
                                    text: "⚠"
                                    color: Api.errorColor
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                            Rectangle {
                                visible: row.running && !root.tight
                                radius: 8
                                color: Api.workColor
                                implicitWidth: live.implicitWidth + 12
                                implicitHeight: live.implicitHeight + 4
                                Label {
                                    id: live
                                    anchors.centerIn: parent
                                    text: qsTr("LIVE")
                                    color: Api.workFg
                                    font.pixelSize: Api.fs(11)
                                    font.weight: Font.DemiBold
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                        Label {
                            visible: text !== ""
                            text: [root.tight ? row.durationText : "", row.modelData.project, row.modelData.client]
                                  .filter(x => !!x).join(" · ")
                                  + (row.modelData.auto_closed ? qsTr("  (auto-closed)") : "")
                            color: Api.muted
                            font.pixelSize: Api.fs(12)
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                    Label {
                        visible: !root.tight
                        text: row.durationText
                        font.pixelSize: Api.fs(14)
                        font.features: { "tnum": 1 }
                    }
                    Label {
                        visible: !root.tight
                        text: "›"
                        font.pixelSize: Api.fs(18)
                        color: Api.faint
                    }
                }
            }
        }
    }
}
