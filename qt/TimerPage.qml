pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Start / pause / stop, the running totals and today's blocks.
ScrollView {
    id: page
    readonly property var status: Api.status   // the shared copy; kept while the server is unreachable
    property var day: null
    readonly property real fetchedAt: Api.statusAt   // Date.now() when `status` arrived; the clock ticks on locally
    property real nowMs: Date.now()
    property bool busy: false
    property string error: ""

    // the next block's type / project and the break type, picked with chips
    property string pendingType: ""
    property string pendingBreak: ""   // "" = the server's first break type
    readonly property string breakType: pendingBreak || Api.defaultBreak()

    signal openDay(string date)
    property alias dialog: blockDialog   // for tests

    // Actions queued while the server was unreachable: the state they lead to is shown instead of the
    // server's last answer, marked as waiting. `offline` marks everything from the last answer as old.
    QueueState { id: queueState }
    readonly property var implied: queueState.implied(Api.queue)
    readonly property bool queued: implied !== null
    readonly property bool offline: !Api.online
    readonly property bool stale: offline || queued
    readonly property bool unreachableAtStart: !status && !queued && Api.statusError !== ""
    // time of the last answer on the server's clock, "HH:MM"
    readonly property string lastUpdate: {
        const d = new Date(Api.statusAt + Api.clockOffsetMs)
        return Api.pad(d.getHours()) + ":" + Api.pad(d.getMinutes())
    }
    readonly property string impliedSince: implied && implied.at ? implied.at.slice(11, 16) : ""

    readonly property string timerState: implied ? implied.state : status ? status.state : "stopped"
    readonly property var runningBlock: implied ? (implied.state === "stopped" ? null
                                                   : { id: -1, type: implied.type, project: implied.project, work_type: implied.state === "working" ? "work" : "break" })
                                                : status ? status.block : null
    readonly property int liveSec: implied ? queueState.elapsedSince(implied.at, new Date(nowMs + Api.clockOffsetMs))
                                   : runningBlock ? Math.max(0, (status.elapsed_s || 0) + Math.floor((nowMs - fetchedAt) / 1000)) : 0
    // hours of the running work block, on top of the closed totals the server sent (not while they are old)
    readonly property real liveRunH: timerState === "working" && !stale ? liveSec / 3600 : 0
    readonly property real todayH: status ? status.today.work_h + liveRunH : 0
    readonly property real todayExpH: status ? status.today.expected_h || 0 : 0
    readonly property real weekH: status ? status.week.worked_h + liveRunH : 0
    readonly property real monthH: status ? status.month.worked_h + liveRunH : 0

    // the server's notices for the status and for the day (as on the web), each once
    readonly property var serverNotices: [...new Set((page.status ? page.status.notices || [] : [])
                                                     .concat(page.day ? page.day.notices || [] : []))]

    // minutes past the hard stop (balance settings) while today's work block runs. The server
    // sends past_stop_min only then (null otherwise); the clock here keeps it live between reloads.
    readonly property int pastStopMin: {
        if (timerState !== "working" || stale || !status || status.past_stop_min === null
                || status.past_stop_min === undefined || !status.hard_stop)
            return 0
        const hm = status.hard_stop.split(":")
        const now = new Date(nowMs + Api.clockOffsetMs)
        return Math.max(0, now.getHours() * 60 + now.getMinutes() - (Number(hm[0]) * 60 + Number(hm[1])))
    }
    readonly property bool over: pastStopMin > 0

    readonly property color tone: over ? Api.warnColor : timerState === "working" ? Api.workColor
                                : timerState === "break" ? Api.breakColor : Api.idleColor
    readonly property color toneBg: over ? Api.warnBg : timerState === "working" ? Api.workBg
                                  : timerState === "break" ? Api.breakBg : Api.card
    readonly property bool wide: availableWidth >= 720
    readonly property bool narrow: availableWidth < 360   // the Today figure goes below the clock

    contentWidth: availableWidth

    property int reloadSeq: 0
    function reload() {
        const seq = ++reloadSeq
        Api.refreshStatus(function (s, e) {
            if (!page || seq !== page?.reloadSeq)
                return   // the page went away, or a newer reload is on its way
            if (!s) {
                page.error = e
                return
            }
            page.error = ""
            if (s.state === "working" && s.block.work_type === "work" && s.block.source !== "calendar" && !projectField.activeFocus)
                projectField.text = s.block.project || ""
            Api.request("GET", "/api/day/" + s.date, undefined, d => { if (seq === page?.reloadSeq) page.day = d },
                        err => page.error = err)
        })
    }

    // ---- "when": the next Start, Pause or Stop counts from now, or from a time today set under the buttons

    // The body of a timer action with the time typed in "At"; null when that text is not a time
    function atBody(body, typed) {
        if (typed.trim() === "")
            return body
        const t = Api.normTime(typed)
        return /^\d\d:\d\d$/.test(t) ? Object.assign({}, body, { at: Api.today() + "T" + t }) : null
    }
    // "" when the typed time can be used, else why not. `since`: the running block's start when it began today
    function atProblem(typed, now, since) {
        if (typed.trim() === "")
            return ""
        const t = Api.normTime(typed)
        if (!/^\d\d:\d\d$/.test(t))
            return qsTr("Enter the time as HH:MM")
        if (t > now)
            return qsTr("Later than now")
        if (since && t < since)
            return qsTr("Before this block started (%1)").arg(since)
        return ""
    }
    // where today's last block ended, while nothing runs and that is in the past: "From … (last end)" offers it
    readonly property string lastEnd: {
        if (timerState !== "stopped" || !day)
            return ""
        const e = day.blocks.map(b => b.end).filter(x => !!x).sort().pop() || ""
        return e !== "" && e < Api.nowHHMM() ? e : ""
    }

    property bool atOpen: false   // the "At" time field is shown
    property string atDay: ""     // the day it was opened on: a time left open over midnight is not used
    readonly property string atSince: runningBlock && runningBlock.date === Api.today() ? runningBlock.start : ""
    readonly property string atError: atOpen ? atProblem(atField.text, Api.nowHHMM(), atSince) : ""
    // "HH:MM" only while a usable time is set: the buttons say it and the card's border warns
    readonly property string atTime: atOpen && atField.text.trim() !== "" && atError === "" ? Api.normTime(atField.text) : ""
    function openAt(value) {
        atField.text = value || ""
        atDay = Api.today()
        atOpen = true
        atField.forceActiveFocus()
    }
    function closeAt() {
        atOpen = false
        atField.text = ""
    }
    // "work" -> "work · from 13:00" (just "from 13:00" on a narrow screen: the chips show the type)
    function fromAt(text) {
        return atTime === "" ? text : narrow ? qsTr("from %1").arg(atTime) : qsTr("%1 · from %2").arg(text).arg(atTime)
    }
    Timer {   // left untouched for half an hour, the time goes back to now
        id: atIdle
        interval: 30 * 60000
        running: page.atOpen
        onTriggered: page.closeAt()
    }

    function action(path, body) {
        if (busy)
            return
        if (atError !== "") {
            page.error = atError
            return
        }
        const t = atTime
        if (t !== "" && atDay !== Api.today()) {
            closeAt()
            page.error = qsTr("The day changed: set the time again")
            return
        }
        if (t !== "")
            body = atBody(body, t)
        busy = true
        // the time is cleared only after a good answer: a refused one stays to be corrected
        Api.timerAction(path, body, function () {
            page.busy = false
            page.closeAt()
            if (t !== "")
                snackbar.show((path === "/api/start" ? qsTr("Started at %1") : path === "/api/pause" ? qsTr("Paused at %1")
                                                                                : qsTr("Stopped at %1")).arg(t))
        }, function (e) {
            page.busy = false
            page.error = e
        }, function () {
            page.busy = false
            page.closeAt()
            snackbar.show(qsTr("Saved offline, it is sent when the server answers"))
        })
    }

    // change the running block in place; a block closed meanwhile gets a 409, never retyped
    function retypeRunning(fields, what) {
        if (!runningBlock || queued)
            return
        const b = runningBlock
        const undo = { require_open: true }
        for (const k in fields)
            undo[k] = b[k]
        fields.require_open = true
        Api.request("PUT", "/api/blocks/" + b.id, fields, function () {
            snackbar.show(what, function () {
                Api.request("PUT", "/api/blocks/" + b.id, undo, null, e => page.error = e)
            })
        }, e => page.error = e)
    }

    // "done at 17:07", "1:20 left" or "target met · +0.5 h extra today"
    function todayTarget() {
        if (todayExpH <= 0)
            return qsTr("no hours expected today")
        const leftMin = Math.round((todayExpH - todayH) * 60)
        if (leftMin <= 0)
            return qsTr("target met · %1 today").arg(Api.leftOrExtra(todayH, todayExpH))
        if (timerState === "working") {
            const d = new Date(nowMs + Api.clockOffsetMs + leftMin * 60000)
            return qsTr("done at %1").arg(Api.pad(d.getHours()) + ":" + Api.pad(d.getMinutes()))
        }
        return qsTr("%1 left").arg(Api.fmtHM(leftMin / 60))
    }

    Component.onCompleted: reload()
    onVisibleChanged: if (visible) reload()
    Connections {
        target: Api
        function onChanged() { page.reload() }
        function onServerChanged() { page.reload() }
        function onQueueFailed(message) { page.error = qsTr("A queued action was refused: %1").arg(message) }
    }
    // both stop while another tab is shown; the tab coming back reloads at once
    Timer { interval: 1000; running: page.visible; repeat: true; triggeredOnStart: true; onTriggered: page.nowMs = Date.now() }
    Timer { interval: 60000; running: page.visible; repeat: true; onTriggered: page.reload() }

    // keyboard shortcuts, as on the web's Timer page. A focused text field eats plain keys,
    // so they never fire while typing; the buttons' own enabled state covers busy and state.
    // not while a dialog is open: the window shortcuts would otherwise fire behind it
    // (also not while a text field, ComboBox or SpinBox has the focus, or when the Settings switch is off)
    readonly property bool shortcutsOn: visible && !blockDialog.visible && Api.keyShortcuts
                                        && Api.focusFree(page.Window.window ? page.Window.window.activeFocusItem : null)
    function press(button) {
        if (button.enabled)
            button.clicked()
    }
    Shortcut { sequences: ["S", "Shift+S"]; enabled: page.shortcutsOn; onActivated: page.press(startButton) }
    Shortcut { sequences: ["P", "Shift+P"]; enabled: page.shortcutsOn; onActivated: page.press(pauseButton) }
    Shortcut { sequences: ["X", "Shift+X"]; enabled: page.shortcutsOn; onActivated: page.press(stopButton) }
    Shortcut { sequence: "/"; enabled: page.shortcutsOn; onActivated: projectField.forceActiveFocus() }
    Instantiator {
        model: 6
        delegate: Shortcut {
            required property int index
            sequence: String(index + 1)
            enabled: page.shortcutsOn && !page.busy
            onActivated: {
                const types = page.status ? page.status.chips.types : []
                if (index < types.length)
                    typeChips.picked(types[index])
            }
        }
    }

    component Counter: ColumnLayout {
        property string caption
        property real worked
        property real expected
        spacing: 0
        Caption { text: parent.caption; font.weight: Font.DemiBold }
        Label {
            text: Api.fmtH1(parent.worked)
            font.pixelSize: Api.fs(18)
            font.weight: Font.Bold
            font.features: { "tnum": 1 }
        }
        Label {
            text: Api.leftOrExtra(parent.worked, parent.expected, true) || qsTr("nothing expected")
            color: parent.worked - parent.expected > 0.005 ? Api.workColor : Api.muted
            font.pixelSize: Api.fs(12)
        }
    }

    ColumnLayout {
        width: page.availableWidth
        spacing: 12

        // ---- hero -------------------------------------------------------------
        Pane {
            Layout.fillWidth: true
            Layout.topMargin: 12
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            padding: 16
            background: Rectangle {
                radius: 14
                color: page.toneBg
                border.color: page.atTime !== "" ? Api.warnColor : Qt.alpha(page.tone, 0.3)
                Behavior on color { ColorAnimation { duration: 250 } }
            }

            ColumnLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 4

                GridLayout {
                    Layout.fillWidth: true
                    columns: page.narrow ? 1 : 2
                    columnSpacing: 8
                    rowSpacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Label {
                            text: !page.status && !page.queued
                                  ? (page.unreachableAtStart ? qsTr("Not connected") : qsTr("Loading…"))
                                  : page.timerState === "working" ? qsTr("Working")
                                  : page.timerState === "break" ? qsTr("On break") : qsTr("Stopped")
                            color: page.tone
                            font.pixelSize: Api.fs(18)
                            font.weight: Font.Bold
                        }
                        Label {   // why the numbers below may be old
                            visible: page.stale || page.unreachableAtStart
                            text: page.queued ? qsTr("Waiting for the server · queued at %1").arg(page.impliedSince)
                                  : page.status ? qsTr("Offline · last update %1").arg(page.lastUpdate)
                                  : qsTr("Offline · no data yet")
                            color: Api.warnColor
                            font.pixelSize: Api.fs(12)
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                        }
                        Label {
                            text: page.timerState === "stopped" ? "—" : Api.fmtClock(page.liveSec)
                            font.pixelSize: Api.fs(40)
                            font.weight: Font.Bold
                            font.features: { "tnum": 1 }
                        }
                        Label {
                            text: page.unreachableAtStart ? qsTr("Could not load the status: %1").arg(Api.statusError)
                                  : page.timerState === "stopped"
                                  ? (page.queued ? qsTr("Stopped, not yet sent") : qsTr("Nothing running. Pick a type and tap Start."))
                                  : "<b>" + Api.esc(page.runningBlock?.type || qsTr("default")) + "</b>"
                                    + (page.runningBlock?.project ? " · " + Api.esc(page.runningBlock.project) : "")
                                    + " · " + qsTr("since %1").arg(page.queued ? page.impliedSince : (page.status?.since ?? ""))
                                    + (page.over ? " · " + qsTr("past your %1 stop by %2")
                                                   .arg(page.status.hard_stop).arg(Api.fmtHM(page.pastStopMin / 60)) : "")
                            textFormat: Text.StyledText
                            color: Api.muted
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        AppButton {
                            visible: page.unreachableAtStart
                            text: qsTr("Retry")
                            flat: true
                            onClicked: page.reload()
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        opacity: page.stale ? 0.5 : 1   // totals from the last answer, not live
                        Layout.alignment: page.narrow ? Qt.AlignLeft | Qt.AlignTop : Qt.AlignRight | Qt.AlignTop
                        Label {
                            text: qsTr("TODAY") + (page.todayExpH > 0 ? "  · " + Api.leftOrExtra(page.todayH, page.todayExpH, true) : "")
                            color: page.timerState === "stopped" ? Api.muted : page.tone
                            font.pixelSize: Api.fs(12)
                            font.weight: Font.DemiBold
                            Layout.alignment: page.narrow ? Qt.AlignLeft : Qt.AlignRight
                        }
                        Label {
                            text: Api.fmtHM(page.todayH)
                                  + (page.todayExpH > 0 ? "<font color='" + Api.muted + "' size='2'> / " + Api.fmtH(page.todayExpH) + "</font>" : "")
                            textFormat: Text.StyledText
                            font.pixelSize: Api.fs(24)
                            font.weight: Font.Bold
                            font.features: { "tnum": 1 }
                            Layout.alignment: page.narrow ? Qt.AlignLeft : Qt.AlignRight
                        }
                    }
                }

                Rectangle {
                    implicitHeight: 1
                    color: Qt.alpha(page.tone, 0.25)
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    Layout.bottomMargin: 6
                }

                RowLayout {
                    spacing: 32
                    opacity: page.stale ? 0.5 : 1
                    visible: !!page.status
                    Counter {
                        caption: page.status ? qsTr("Week %1").arg(page.status.week.key.slice(5).replace(/^W/, "")) : ""
                        worked: page.weekH
                        expected: page.status ? page.status.week.expected_h : 0
                    }
                    Counter {
                        caption: page.status ? Api.parseDate(page.status.month.key + "-01").toLocaleDateString(Api.locale, "MMM") : ""
                        worked: page.monthH
                        expected: page.status ? page.status.month.expected_h : 0
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 10
                    spacing: 8
                    ActionButton {
                        id: startButton
                        text: page.timerState === "working" ? qsTr("Switch")
                              : page.timerState === "break" ? qsTr("Resume") : qsTr("Start")
                        subtext: page.fromAt(page.pendingType || (page.runningBlock && page.timerState === "working"
                                                                  ? page.runningBlock.type : qsTr("default type")))
                        tip: page.timerState === "working" ? qsTr("End this block and start a new one with this type")
                             : page.timerState === "break" ? qsTr("End the break and go back to work") : qsTr("Start a work block")
                        fill: Api.workColor
                        ink: Api.workFg
                        enabled: !page.busy && page.atError === ""
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        onClicked: {
                            // nothing picked and no project: continue the last work block (status.resume)
                            page.action("/api/start", Api.startBody(page.pendingType, projectField.text.trim()))
                        }
                    }
                    ActionButton {
                        id: pauseButton
                        text: page.timerState === "break" ? qsTr("Change") : qsTr("Pause")
                        subtext: page.fromAt(page.breakType || qsTr("break"))
                        tip: page.timerState === "break" ? qsTr("Change the type of this break") : qsTr("Start a break")
                        fill: Api.breakColor
                        ink: Api.breakFg
                        // a break can start from stopped too, as on the web
                        enabled: !page.busy && page.atError === ""
                                 && (page.timerState !== "break" || page.breakType !== page.runningBlock?.type)
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        onClicked: page.action("/api/pause", Api.pauseBody(page.breakType))
                    }
                    ActionButton {
                        id: stopButton
                        text: qsTr("Stop")
                        subtext: page.timerState === "stopped" ? qsTr("nothing running")
                                 : page.atTime !== "" ? qsTr("at %1").arg(page.atTime) : qsTr("close block")
                        tip: qsTr("End the running block")
                        fill: Api.idleColor
                        ink: Api.card
                        enabled: !page.busy && page.atError === "" && page.timerState !== "stopped"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        onClicked: page.action("/api/stop", {})
                    }
                }

                // When: the next press counts from now, or from a time today (the button was forgotten).
                // Closed it says "Now"; open it is a time field, and the buttons above say the time.
                Flow {
                    visible: !page.atOpen
                    spacing: 8
                    Layout.fillWidth: true
                    AppButton {
                        text: qsTr("Now · change time")
                        flat: true
                        Accessible.description: qsTr("The next Start, Pause or Stop counts from now. Change it when you forgot to press the button")
                        onClicked: page.openAt("")
                    }
                    AppButton {
                        visible: page.lastEnd !== ""
                        text: qsTr("From %1 (last end)").arg(page.lastEnd)
                        flat: true
                        Accessible.description: qsTr("Set the time to where the last block ended; Start then starts there")
                        onClicked: page.openAt(page.lastEnd)
                    }
                }
                RowLayout {
                    visible: page.atOpen
                    spacing: 8
                    Layout.fillWidth: true
                    Label {
                        text: qsTr("At")
                        color: Api.muted
                        font.pixelSize: Api.fs(12)
                    }
                    TimeField {
                        id: atField
                        Accessible.name: qsTr("Time of the next Start, Pause or Stop")
                        Layout.preferredWidth: 84
                        onTextChanged: atIdle.restart()
                    }
                    AppIconButton {
                        text: "×"
                        name: qsTr("Back to now")
                        onClicked: page.closeAt()
                    }
                    Label {   // the note sits beside the field; on a narrow screen it goes below
                        id: atNote
                        // a half-typed time is not called wrong while it is being typed
                        readonly property bool typing: atField.activeFocus && page.atError === qsTr("Enter the time as HH:MM")
                        readonly property string note: page.atError !== "" ? (typing ? "" : page.atError)
                              : page.atTime !== "" ? qsTr("Backdated: next press counts from %1").arg(page.atTime) : ""
                        text: page.narrow ? "" : note
                        color: page.atError !== "" ? Api.errorColor : Api.warnColor
                        font.pixelSize: Api.fs(12)
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                }
                Label {
                    visible: page.atOpen && page.narrow && text !== ""
                    text: atNote.note
                    color: atNote.color
                    font.pixelSize: Api.fs(12)
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }

                Label {
                    // the shortcuts only matter with a keyboard: desktop, wide window
                    visible: Qt.platform.os !== "android" && page.wide
                    text: qsTr("S start · P pause · X stop · 1–6 type · / project")
                    color: Api.muted
                    font.pixelSize: Api.fs(12)
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                }
            }
        }

        // ---- notices ----------------------------------------------------------
        Repeater {
            model: (page.error && !page.offline ? [{ text: qsTr("Error: %1").arg(page.error), level: "error" }] : [])
                   .concat(page.serverNotices.map(t => ({ text: t, level: "warn" })))
                   .concat(page.status ? Api.overlapItems(page.status).map(o => ({ text: o.text, level: "warn", date: o.date })) : [])
                   .concat(page.status && page.status.needs_review.length
                           ? [{ text: qsTr("%n auto-closed block(s) to review: %1", "", page.status.needs_review.length)
                                      .arg([...new Set(page.status.needs_review.map(r => r.date))].join(", ")),
                                level: "info", date: page.status.needs_review[0].date }] : [])
            delegate: NoticeBanner {
                required property var modelData
                text: modelData.text
                level: modelData.level
                tappable: !!modelData.date
                onTapped: page.openDay(modelData.date)
            }
        }

        // ---- next block -------------------------------------------------------
        Card {
            title: page.timerState === "stopped" ? qsTr("Next block") : qsTr("Running block")

            Caption {
                text: page.timerState === "stopped" ? qsTr("Chosen values apply when you press Start")
                                                    : qsTr("Changes apply to the running block")
                font.capitalization: Font.MixedCase
                font.letterSpacing: 0
            }

            ChipRow {
                id: typeChips
                label: qsTr("Type")
                model: page.status ? page.status.chips.types : []
                current: page.timerState === "working" ? page.runningBlock.type : page.pendingType
                onPicked: value => {
                    if (page.timerState === "working") {
                        page.pendingType = value
                        if (value !== page.runningBlock.type)
                            page.retypeRunning({ type: value }, qsTr("Type changed to %1").arg(value))
                    } else {
                        page.pendingType = page.pendingType === value ? "" : value
                    }
                }
            }

            Caption { text: qsTr("Project"); Layout.topMargin: 4 }
            TextField {
                id: projectField
                placeholderText: qsTr("Project note (optional)")
                Layout.fillWidth: true
                onEditingFinished: {
                    const v = text.trim()
                    if (page.timerState === "working" && v !== (page.runningBlock.project || ""))
                        page.retypeRunning({ project: v }, qsTr("Project changed to %1").arg(v || qsTr("none")))
                }
            }
            ChipRow {
                model: page.status ? page.status.chips.projects : []
                current: projectField.text
                onPicked: value => {
                    projectField.text = projectField.text === value ? "" : value
                    projectField.editingFinished()
                }
            }

            ChipRow {
                label: qsTr("Break")
                Layout.topMargin: 4
                model: page.status ? page.status.chips.break_types : []
                current: page.timerState === "break" ? (page.runningBlock?.type ?? "") : page.breakType
                onPicked: value => {
                    page.pendingBreak = value
                    if (page.timerState === "break" && value !== page.runningBlock.type)
                        page.retypeRunning({ type: value }, qsTr("Break changed to %1").arg(value))
                }
            }
        }

        // ---- totals: today / week / balance -----------------------------------
        GridLayout {
            visible: !!page.status
            opacity: page.stale ? 0.5 : 1
            columns: page.wide ? 3 : 2
            columnSpacing: 12
            rowSpacing: 12
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12

            Tile {
                caption: qsTr("Today")
                Layout.row: 0
                Layout.column: 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                badge: Label {
                    visible: page.timerState === "working" && !page.stale
                    text: "● " + qsTr("live")
                    color: Api.workColor
                    font.pixelSize: Api.fs(11)
                }

                Label {
                    text: Api.fmtH(page.todayH).replace(" h", "")
                          + "<font color='" + Api.muted + "' size='2'> / " + (page.todayExpH > 0 ? Api.fmtH(page.todayExpH) : "h") + "</font>"
                    textFormat: Text.StyledText
                    font.pixelSize: Api.fs(22)
                    font.weight: Font.Bold
                    font.features: { "tnum": 1 }
                }
                Rectangle {   // progress towards today's expected hours
                    implicitHeight: 6
                    radius: 3
                    color: Api.line2
                    Layout.fillWidth: true
                    Rectangle {
                        height: parent.height
                        radius: 3
                        width: parent.width * (page.todayExpH > 0 ? Math.min(1, page.todayH / page.todayExpH)
                                                                  : page.todayH > 0 ? 1 : 0)
                        color: page.todayExpH > 0 && page.todayH > page.todayExpH ? Api.accent : Api.workColor
                        Behavior on width { NumberAnimation { duration: 300 } }
                    }
                }
                Label {
                    text: page.todayTarget()
                    color: Api.muted
                    font.pixelSize: Api.fs(12)
                }
                Label {
                    readonly property var byType: page.status ? page.status.today.by_type : ({})
                    visible: text !== ""
                    text: Object.keys(byType).sort((a, b) => byType[b] - byType[a])
                                .map(k => k + " " + Math.round(byType[k] * 10) / 10).join(" · ")
                    color: Api.muted
                    font.pixelSize: Api.fs(12)
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Tile {
                id: weekTile
                readonly property real extra: page.status ? page.weekH - page.status.week.expected_h : 0
                caption: page.status ? qsTr("Week %1").arg(page.status.week.key.slice(5).replace(/^W/, "")) : ""
                Layout.row: page.wide ? 0 : 1
                Layout.column: page.wide ? 1 : 0
                Layout.columnSpan: page.wide ? 1 : 2
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: page.wide ? 1.4 : 2
                badge: Label {   // "12.5 h left" / "+1.2 h extra", never a bare signed number
                    text: page.status ? Api.leftOrExtra(page.weekH, page.status.week.expected_h) : ""
                    color: weekTile.extra > 0.005 ? Api.workColor : Api.muted
                    font.pixelSize: Api.fs(12)
                    font.weight: Font.DemiBold
                }

                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        text: Api.fmtH(page.weekH).replace(" h", "")
                              + "<font color='" + Api.muted + "' size='2'> / " + Api.fmtH(page.status ? page.status.week.expected_h : 0) + "</font>"
                        textFormat: Text.StyledText
                        font.pixelSize: Api.fs(22)
                        font.weight: Font.Bold
                        font.features: { "tnum": 1 }
                        Layout.fillWidth: true
                    }
                    ComboBox {   // hours a full week counts as (same setting as Settings › Hours)
                        id: basisBox
                        readonly property var choices: {
                            const cur = page.status ? page.status.week_basis_h : 40
                            const base = [30, 32.5, 35, 37.5, 40]
                            return base.indexOf(cur) >= 0 ? base : base.concat([cur]).sort((a, b) => a - b)
                        }
                        model: choices.map(v => qsTr("full week %1 h").arg(Api.fmtNum(v, 1)))
                        currentIndex: page.status ? choices.indexOf(page.status.week_basis_h) : -1
                        implicitHeight: 36
                        font.pixelSize: Api.fs(12)
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Hours a full week counts as, for Balance and Reports")
                        onActivated: index => Api.request("PUT", "/api/settings", { week_basis_h: choices[index] }, null, e => page.error = e)
                    }
                }
                WeekBars {
                    days: page.status ? page.status.week.days : []
                    today: page.status ? page.status.date : ""
                    liveH: page.liveRunH
                    Layout.topMargin: 4
                    onDayClicked: date => page.openDay(date)
                }
                Label {
                    text: page.status
                          ? qsTr("%n day(s) worked", "", page.status.week.days_worked)
                            + " · " + qsTr("%1 billable").arg(Api.fmtH(page.status.week.billable_h))
                          : ""
                    color: Api.muted
                    font.pixelSize: Api.fs(12)
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Tile {
                id: balanceTile
                readonly property string since: page.status && page.status.net.since ? Api.fmtSince(page.status.net.since) : ""
                caption: qsTr("Balance")
                help: Api.balanceHelp(since)
                Layout.row: 0
                Layout.column: page.wide ? 2 : 1
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1

                Label {
                    text: page.status ? Api.fmtSigned(page.status.net.with_current_h) : ""
                    color: page.status ? Api.signColor(page.status.net.with_current_h) : Api.fg
                    font.pixelSize: Api.fs(22)
                    font.weight: Font.Bold
                    font.features: { "tnum": 1 }
                }
                Label {
                    text: balanceTile.since !== "" ? qsTr("extra hours since %1").arg(balanceTile.since) : qsTr("extra hours, all weeks")
                    color: Api.muted
                    font.pixelSize: Api.fs(12)
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
                Label {
                    text: page.status ? qsTr("%1 before this week").arg(Api.fmtSigned(page.status.net.without_current_h)) : ""
                    color: Api.muted
                    font.pixelSize: Api.fs(12)
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }

        // ---- today ------------------------------------------------------------
        Card {
            title: qsTr("Today")
            actions: AppRoundButton {
                text: "+"
                font.pixelSize: Api.fs(20)
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Add block")
                Accessible.name: qsTr("Add block")
                Accessible.role: Accessible.Button
                onClicked: blockDialog.newBlock(page.status ? page.status.date : Api.today())
            }

            BlockList {
                loading: !page.day && !page.error
                blocks: page.day ? page.day.blocks : []
                meetings: page.day && !page.stale ? page.day.meetings || page.day.proposals || [] : []
                date: page.day ? page.day.date : ""
                onMeetingAddRequested: m => Api.request("POST", "/api/calendar/add",
                                                        { date: page.day.date, start: m.start, end: m.end, title: m.title }, null, e => page.error = e)
                onMeetingDismissRequested: m => Api.request("POST", "/api/calendar/dismiss",
                                                            { date: page.day.date, start: m.start, title: m.title }, null, e => page.error = e)
                runningId: page.runningBlock ? page.runningBlock.id : -1
                liveSec: page.liveSec
                onEditRequested: b => blockDialog.editBlock(b)
                onBillableToggled: (b, next) => Api.request("PUT", "/api/blocks/" + b.id, { billable: next }, null, e => page.error = e)
                onMergeRequested: b => Api.request("POST", "/api/blocks/" + b.id + "/merge-next", {}, null, e => page.error = e)
                onStretchRequested: (b, fields) => Api.request("PUT", "/api/blocks/" + b.id, fields, null, e => page.error = e)
                onFillGap: (start, end, asBreak) => {
                    const body = { date: page.status.date, start: start, end: end }
                    const t = asBreak ? page.breakType : page.pendingType
                    if (t)
                        body.type = t
                    Api.request("POST", "/api/blocks", body, null, e => page.error = e)
                }
            }
        }
        Item { implicitHeight: 8 }
    }

    BlockDialog {
        id: blockDialog
        parent: Overlay.overlay
        typeSuggestions: page.status ? page.status.chips.types.concat(page.status.chips.break_types) : []
        blocks: page.day ? page.day.blocks : []
        onOffer: (text, action) => snackbar.show(text, action, qsTr("Move it too"))
        onDeleted: (text, undo) => snackbar.show(text, undo)
        onTrimmed: (text, undo) => snackbar.show(text, undo)
        onStartAgain: body => page.action("/api/start", body)
    }

    Snackbar { id: snackbar }
}
