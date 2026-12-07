pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Edit or delete one calendar event (Day and Week screens): date, start, end and title in one dialog. A port
// of the web's `static/eventedit.js`; the API is POST /api/day/edit and /api/day/delete. kind "work" changes
// the work-calendar mirror only (Outlook stays as it is); kind "personal" changes the Google event found by
// its uid (one occurrence of a repeating event). openFor({kind, date, start, end, title, uid, calendar});
// saved(answer) fires after the server took the edit or the delete.
AppDialog {
    id: dlg
    parent: Overlay.overlay
    modal: true
    width: Math.min(parent ? parent.width - 32 : 320, 420)
    title: ev && ev.kind === "work" ? qsTr("Edit work meeting") : qsTr("Edit calendar event")
    Material.accent: Api.accent

    signal saved(var answer)

    property var ev: null             // the event as the page showed it
    property string date: ""
    property string problem: ""
    property bool busy: false
    property bool armed: false        // Delete was tapped once: the next tap deletes

    function openFor(item) {
        ev = item
        date = item.date
        titleField.text = item.title || ""
        startField.text = item.start
        endField.text = item.end || item.start
        problem = ""
        busy = false
        armed = false
        open()
        titleField.forceActiveFocus()
    }

    // what is wrong with the fields, "" when they can be saved (eventedit.js: bad)
    function check(t, d, s, e) {
        return !t ? qsTr("Title required") : !d ? qsTr("Date required")
             : !/^\d\d:\d\d$/.test(s) || !/^\d\d:\d\d$/.test(e) ? qsTr("Times must be HH:MM")
             : e <= s ? qsTr("End must be after start") : ""
    }
    // the POST /api/day/edit body, or null when nothing changed
    function editBody(item, d, s, e, t) {
        if (d === item.date && s === item.start && e === (item.end || item.start) && t === item.title)
            return null
        const body = { kind: item.kind, orig: { date: item.date, start: item.start, title: item.title }, date: d, start: s, end: e, title: t }
        if (item.kind === "personal") {
            body.uid = item.uid
            body.calendar = item.calendar || ""
        }
        return body
    }

    function save() {
        if (busy || !ev)
            return
        const s = Api.normTime(startField.text), e = Api.normTime(endField.text), t = titleField.text.trim()
        problem = check(t, date, s, e)
        if (problem !== "")
            return
        const body = editBody(ev, date, s, e, t)
        if (body === null) {
            close()
            return
        }
        busy = true
        Api.request("POST", "/api/day/edit", body, function (r) {
            dlg.busy = false
            dlg.close()
            dlg.saved(r)
        }, function (err) {
            dlg.busy = false
            dlg.problem = err
        })
    }

    // the POST /api/day/delete body for the event as the page showed it
    function deleteBody(item) {
        const body = { kind: item.kind, date: item.date, start: item.start, title: item.title }
        if (item.kind === "personal") {
            body.uid = item.uid
            body.calendar = item.calendar || ""
        }
        return body
    }

    // two taps, as the web: the first says what goes, the second deletes
    function remove() {
        if (busy || !ev)
            return
        if (!armed) {
            armed = true
            problem = ev.kind === "work"
                    ? qsTr("Removes it from the work calendar here only. If it is still in Outlook, the next PDF import adds it back.")
                    : qsTr("Deletes it from Google Calendar on the next sync (only this day's occurrence of a repeating event).")
            return
        }
        busy = true
        Api.request("POST", "/api/day/delete", deleteBody(ev), function (r) {
            dlg.busy = false
            dlg.close()
            dlg.saved(r)
        }, function (err) {
            dlg.busy = false
            dlg.problem = err
        })
    }

    DatePicker {
        id: datePicker
        date: dlg.date
        onPicked: iso => dlg.date = iso
    }

    footer: DialogButtonBox {
        AppButton {
            text: dlg.armed ? qsTr("Delete for good?") : qsTr("Delete")
            flat: true
            Material.foreground: Api.warnColor
            enabled: !dlg.busy
            Accessible.name: qsTr("Delete \"%1\"").arg(dlg.ev ? dlg.ev.title : "")
            onClicked: dlg.remove()
        }
        AppButton {
            text: qsTr("Cancel")
            flat: true
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
        }
        AppButton {
            text: qsTr("Save")
            primary: true
            enabled: !dlg.busy
            onClicked: dlg.save()
        }
    }

    contentItem: ScrollBody {
        spacing: 4
        Keys.onReturnPressed: dlg.save()
        Keys.onEnterPressed: dlg.save()
        Label {
            text: dlg.ev && dlg.ev.kind === "work"
                  ? qsTr("Changes the work calendar here only. Move it in Outlook too, or the next PDF import adds it back at the old time.")
                  : qsTr("Changes the event in Google Calendar on the next sync.")
            color: Api.muted
            font.pixelSize: Api.fs(12)
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        Caption { text: qsTr("Title"); Layout.topMargin: 4 }
        TextField {
            id: titleField
            maximumLength: 200
            Accessible.name: qsTr("Title")
            Layout.fillWidth: true
        }
        Caption { text: qsTr("Date") }
        AppButton {
            text: dlg.date ? Api.parseDate(dlg.date).toLocaleDateString(Api.locale, "dddd d MMMM yyyy") : ""
            flat: true
            Layout.fillWidth: true
            Accessible.name: qsTr("Date: %1").arg(text)
            Accessible.role: Accessible.Button
            onClicked: datePicker.openFor(dlg.date)
        }
        RowLayout {
            spacing: 12
            Layout.fillWidth: true
            ColumnLayout {
                spacing: 4
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Caption { text: qsTr("Start") }
                TimeField {
                    id: startField
                    Accessible.name: qsTr("Start time")
                    Layout.fillWidth: true
                }
            }
            ColumnLayout {
                spacing: 4
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Caption { text: qsTr("End") }
                TimeField {
                    id: endField
                    Accessible.name: qsTr("End time")
                    Layout.fillWidth: true
                }
            }
        }
        Label {
            visible: dlg.problem !== ""
            text: dlg.problem
            color: Api.warnColor
            font.pixelSize: Api.fs(12)
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }
}
