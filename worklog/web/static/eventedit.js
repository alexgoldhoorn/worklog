/* Edit or delete one calendar event (Day and Week pages): date, start, end and title in one dialog.
   wl.editEvent({kind, date, start, end, title, uid, calendar}) resolves to the /api/day/edit or
   /api/day/delete answer, or null when the dialog is cancelled. kind "work" edits the work-calendar mirror only (Outlook stays
   as it is); kind "personal" patches the Google event. API strings land as text, never as HTML. */
(() => {
  const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
  const field = (label, input) => { const l = el("label", "", label); l.appendChild(input); return l; };

  function editEvent(ev) {
    const dlg = el("dialog", "sheet narrow");
    dlg.setAttribute("aria-labelledby", "event-edit-title");
    const form = el("form", "classify prep");
    form.method = "dialog";
    const q = el("p", "q", ev.kind === "work" ? "Edit work meeting" : "Edit calendar event");
    q.id = "event-edit-title";
    const hint = el("p", "hint", ev.kind === "work"
      ? "Changes the work calendar here only. Move it in Outlook too, or the next PDF import adds it back at the old time."
      : "Changes the event in Google Calendar on the next sync.");
    const date = el("input"); date.type = "date"; date.value = ev.date; date.required = true;
    const start = el("input", "time"); start.value = ev.start;
    const end = el("input", "time"); end.value = ev.end || ev.start;
    const title = el("input"); title.type = "text"; title.maxLength = 200; title.value = ev.title || ""; title.required = true; title.autocomplete = "off";
    const times = el("div", "row-wrap");
    times.append(field("Start", start), field("End", end));
    const problem = el("p", "hint warn"); problem.hidden = true;
    const cancel = el("button", "small ghost", "Cancel"); cancel.type = "button";
    const save = el("button", "small primary", "Save"); save.value = "save";
    const del = el("button", "small ghost danger", "Delete"); del.type = "button";
    del.setAttribute("aria-label", `Delete "${ev.title || ""}"`);
    const btns = el("div", "row-wrap"); btns.append(del, cancel, save);
    form.append(q, hint, field("Title", title), field("Date", date), times, problem, btns);
    dlg.appendChild(form);
    document.body.appendChild(dlg);
    wl.bindTimes(dlg);

    return new Promise((resolve) => {
      let answer = null;
      const finish = () => { dlg.remove(); resolve(answer); };
      dlg.addEventListener("close", finish, { once: true });
      cancel.onclick = () => dlg.close();
      // two taps: the first says what goes, the second deletes (one occurrence of a recurring event)
      let armed = false;
      del.onclick = async () => {
        if (!armed) {
          armed = true;
          del.textContent = "Delete for good?";
          problem.textContent = ev.kind === "work"
            ? "Removes it from the work calendar here only. If it is still in Outlook, the next PDF import adds it back."
            : "Deletes it from Google Calendar on the next sync (only this day's occurrence of a repeating event).";
          problem.hidden = false;
          return;
        }
        const body = { kind: ev.kind, date: ev.date, start: ev.start, title: ev.title };
        if (ev.kind === "personal") { body.uid = ev.uid; body.calendar = ev.calendar || ""; }
        del.disabled = save.disabled = true;
        try {
          answer = await wl.call("POST", "/api/day/delete", body);
          dlg.close();
        } catch (err) {
          problem.textContent = err.message; problem.hidden = false; del.disabled = save.disabled = false;
        }
      };
      form.addEventListener("submit", async (e) => {
        e.preventDefault();
        const s = wl.normTime(start.value), en = wl.normTime(end.value), t = title.value.trim();
        const bad = !t ? "Title required" : !date.value ? "Date required" : !wl.isTime(s) || !wl.isTime(en) ? wl.TIME_MSG
          : en <= s ? "End must be after start" : "";
        problem.textContent = bad; problem.hidden = !bad;
        if (bad) return;
        if (date.value === ev.date && s === ev.start && en === (ev.end || ev.start) && t === ev.title) { dlg.close(); return; }
        const body = { kind: ev.kind, orig: { date: ev.date, start: ev.start, title: ev.title }, date: date.value, start: s, end: en, title: t };
        if (ev.kind === "personal") { body.uid = ev.uid; body.calendar = ev.calendar || ""; }
        save.disabled = true;
        try {
          answer = await wl.call("POST", "/api/day/edit", body);
          dlg.close();
        } catch (err) {
          problem.textContent = err.message; problem.hidden = false; save.disabled = false;
        }
      });
      dlg.showModal();
      title.focus();
    });
  }

  window.wl = window.wl || {};
  window.wl.editEvent = editEvent;
})();
