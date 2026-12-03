// tmux-style prefix for herdr, mirroring ~/.tmux.conf (prefix C-f).
// Ctrl+F opens this popup; the next key runs the matching tmux binding and
// closes it. Ctrl+F again sends Ctrl+F to the program (tmux `send-prefix`).
// Esc or any unbound key just closes it.

import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, hc, props, closeOverlay, focused, theme, nextCommand, notify, openOverlay, spaces, panes, layout, shared, setShared, home } from "herdr";

// tmux's `,` / `$`: herdr's own rename dialog (the shipped `prompt` mod), pre-filled.
function rename(kind, f) {
  const space = spaces().find((x) => x.id === f?.space);
  const item = kind === "tab" ? space?.tabs.find((x) => x.id === f?.tab) : space;
  if (!item) return;
  openOverlay({ mod: "prompt", kind: "dialog", width: 420, props: {
    title: `rename ${kind === "tab" ? "window" : "session"}`, value: item.name,
    hint: "Empty: back to herdr's own name",
    command: { name: `${kind}.rename`, args: { id: item.id } } } });
}

const findNode = (n, id) => (!n ? null : n.id === id ? n : (n.children ?? []).map((c) => findNode(c, id)).find(Boolean) ?? null);

// Views in the right-hand panel that take the keyboard (mod.json "focusable": true).
const FOCUSABLE = new Set(["tickets", "todos", "space-panel"]);

// A view in the right-hand sidebar (where Files and Changes live): show it and give it the
// keyboard, or hide the sidebar when it's already showing.
function togglePanel(child, title) {
  const root = layout(), panel = findNode(root, "panel"), body = findNode(root, "panel-body");
  if (!panel || !(body?.children ?? []).some((c) => c.id === child)) {
    notify({ title, body: `This layout has no ${child} view; switch to the herd layout`, level: "warning" });
    return;
  }
  if (!panel.hidden && body.active === child) run("layout.hide", { id: "panel" });
  else {
    run("layout.select", { stack: "panel-body", child });
    run("layout.show", { id: "panel" });
    // A focusable view takes the keyboard, so j/k and 1-9 work at once.
    if (FOCUSABLE.has(child)) { setShared("panel.release", null); run(`${child}.focus`); }
  }
}

// tmux's l, plus one step further: past the rightmost pane, into the right-hand panel
// (Tickets, Todos, Space) when it's showing one of those, so its keys work from there.
function goRight() {
  const before = focused();
  try { run("pane.go", { direction: "right" }); } catch (_) {}
  const after = focused();
  if (after?.pane !== before?.pane || after?.terminal !== before?.terminal) return;
  const root = layout(), panel = findNode(root, "panel"), body = findNode(root, "panel-body");
  if (panel && !panel.hidden && FOCUSABLE.has(body?.active)) run(`${body.active}.focus`);
}

// Where the space was opened (a project's root, or travelsmart's Frontend): new windows start
// there, while splits stay in the pane's own folder (its worktree). A space made without a
// folder: its first tab's folder, else home.
function spaceRoot(f) {
  const s = spaces().find((x) => x.id === f?.space);
  return s?.folder || panes().find((p) => p.tab === s?.tabs[0]?.id && p.cwd)?.cwd || home();
}

// Keys that take you somewhere else. herdr hands the keyboard back to a panel view (Tickets,
// Todos, Space) when a popup over it closes, which is this one: after C-f h from the panel
// it would grab the keyboard straight back. So these leave a marker, and the panel lets
// that one hand-back go (see "panel.release" in their nextCommand loops). l isn't one:
// past the rightmost pane it goes into the panel.
const LEAVES = new Set(["h", "j", "k", "n", "N", "c", "C", "V", "H", "x", "1", "2", "3", "4", "5", "6", "7", "8", "9"]);

// Todos only where the assistant is set up (my-tabs checks for pa and its token).
const todos = () => shared("todos.available") === true;

// Every binding here comes from ~/.tmux.conf, except t, d and a (my sidebar views) and C.
// t, d and a open the view with the keyboard in it; l past the rightmost pane steps into
// the open panel, and h (or Esc in the panel) comes back.
const BINDINGS = {
  c: ["new window (space root)", (f) => run("terminal.open", { place: "tab", folder: spaceRoot(f) })],
  C: ["new window (here)", (f) => run("terminal.open", { place: "tab", ...(f?.cwd ? { folder: f.cwd } : {}) })],
  V: ["split side by side", (f) => run("terminal.open", { place: "right", ...(f?.cwd ? { folder: f.cwd } : {}) })],
  H: ["split stacked", (f) => run("terminal.open", { place: "down", ...(f?.cwd ? { folder: f.cwd } : {}) })],
  h: ["pane left", () => run("pane.go", { direction: "left" })],
  j: ["pane down", () => run("pane.go", { direction: "down" })],
  k: ["pane up", () => run("pane.go", { direction: "up" })],
  l: ["pane right (then the panel)", goRight],
  n: ["next window", () => run("tab.next", {})],
  N: ["previous window", () => run("tab.prev", {})],
  x: ["close pane", () => run("pane.close", {})],
  t: ["tickets panel", () => togglePanel("tickets", "Tickets")],
  d: ["todos panel", () => togglePanel("todos", "Todos")], // only where todos() holds
  a: ["space panel", () => togglePanel("space-panel", "Space")],
  s: ["session picker", () => run("mod.open", { name: "sessions" })],
  ",": ["rename window", (f) => rename("tab", f)],
  "$": ["rename session", (f) => rename("space", f)],
  b: ["toggle sidebar", () => run("layout.toggle", { id: "sidebar" })],
  r: ["reload", () => notify({ title: "Reloaded!", body: "herdr reloads keys.json by itself", timeout: 1500 })],
};
BINDINGS.B = BINDINGS.b;
for (let i = 1; i <= 9; i++) BINDINGS[String(i)] = [`window ${i}`, () => run("tab.select", { index: i })];

export default class TmuxPrefix extends View {
  init(_props, cx) {
    this.target = focused(); // the pane/terminal you were in when you pressed the prefix
    this.done = false;
    this.handle = cx.focus_handle();
    this.handle.focus();
    cx.timer.after(50, () => this.handle.focus());
    // Ctrl+F while open arrives as a key command from keys.json's "mod:tmux-prefix" section.
    cx.spawn(async () => { for (;;) { const c = await nextCommand(); if (c === "send_prefix") this.sendPrefix(); } });
  }

  finish(fn) {
    if (this.done) return;
    this.done = true;
    closeOverlay(props().overlay);
    try { fn?.(this.target); } catch (e) { notify({ title: "tmux prefix", body: String(e), level: "error" }); }
  }

  sendPrefix() {
    this.finish((f) => { if (f?.terminal) hc(["keys", f.terminal, "ctrl+f"]); });
  }

  key(e, cx) {
    cx.stop_propagation();
    if (e.keystroke === "ctrl-f") return this.sendPrefix();
    if (e.modifiers?.control || e.modifiers?.alt || e.modifiers?.platform) return this.finish();
    const ch = e.key_char ?? (e.modifiers?.shift ? e.key.toUpperCase() : e.key);
    if (LEAVES.has(ch)) setShared("panel.release", Date.now());
    this.finish(ch === "d" && !todos() ? undefined : BINDINGS[ch]?.[1]);
  }

  render() {
    const t = theme();
    const chip = (k, label) => h_flex().gap(6).items_center()
      .child(div().px(6).rounded(4).bg(t.raised).text_color(t.foreground).font_semibold().child(k))
      .child(div().text_color(t.muted).child(label));
    return v_flex().id("tmux-prefix").track_focus(this.handle).on_key_down((e, cx) => this.key(e, cx))
      .size_full().p(12).gap(8).bg(t.popover).text_size(12)
      .child(h_flex().child(div().flex_1().font_semibold().text_color(t.accent).child("C-f"))
        .child(div().text_size(11).text_color(t.dim).child("Esc")))
      .child(h_flex().flex_wrap().gap_x(14).gap_y(6)
        .child(chip("c", "new"))
        .child(chip("C", "new here"))
        .child(chip("V", "split │"))
        .child(chip("H", "split ─"))
        .child(chip("hjkl", "move"))
        .child(chip("1-9", "window"))
        .child(chip("n/N", "next/prev"))
        .child(chip("x", "close pane"))
        .child(chip("s", "sessions"))
        .child(chip("t", "tickets"))
        .when(todos(), (e) => e.child(chip("d", "todos")))
        .child(chip("a", "space"))
        .child(chip(",", "rename"))
        .child(chip("$", "rename session"))
        .child(chip("C-f", "send C-f")));
  }
}
