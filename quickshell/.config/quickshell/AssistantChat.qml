import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// The assistant chat popup (SUPER+I, docs/assistant-chat.md; personal-assistant#20).
// Every call goes through the `pa-chat` helper (the personal-assistant repo's
// ops/desktop/pa_chat.py), which holds the token and prints one JSON object per line;
// nothing here ever sees the token. Each opening starts a new conversation: the first
// message creates it, later ones post to it, and closing forgets it (a turn still
// running finishes on the server and stays in the web chat's history).
//   ⏎ send · ⇧⏎ newline · esc close
PanelWindow {
    id: root

    // `PA_CHAT_CMD=/path/to/pa_chat.py qs -p …` points the popup at another helper.
    readonly property string helper: Quickshell.env("PA_CHAT_CMD") || "pa-chat"
    readonly property string mono: "JetBrainsMono Nerd Font"

    property bool open: false
    property string conversationId: ""
    property var messages: []          // the transcript, in the server's order
    property string pendingText: ""    // what was just sent, until the transcript has it
    property string liveText: ""       // the reply as it streams
    property string status: ""         // a tool's status line ("Checking your calendar…")
    property string error: ""          // one line; never closes the popup
    property var runners: []           // [{host, online}] for a drafted job's picker
    property var herdSent: ({})        // a session question answered from here, by message id

    readonly property bool streaming: sendProc.running
    readonly property bool acting: actionProc.running
    // A message a running job, a ticket or a session may still change (AC 11).
    readonly property bool watching: {
        for (var i = 0; i < messages.length; i++) {
            var k = messages[i].kind
            if (k === "job" || k === "tickets" || k === "ticket_edit" || k === "herd") return true
        }
        return false
    }
    // The question the buttons answer: the newest message, while no turn runs (the web's `current`).
    readonly property string openQuestionId: {
        if (streaming || messages.length === 0) return ""
        var m = messages[messages.length - 1]
        return m.role === "assistant" && m.kind === "question" ? m.id : ""
    }
    // The session question a tap answers: the newest `herd` message's, not yet answered here.
    readonly property string openHerdId: {
        for (var i = messages.length - 1; i >= 0; i--) {
            var m = messages[i]
            if (m.kind !== "herd") continue
            return m.payload && m.payload.question && !herdSent[m.id] ? m.id : ""
        }
        return ""
    }

    function toggle() {
        if (open) close()
        else {
            // over the monitor in use
            var name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
            for (var i = 0; i < Quickshell.screens.length; i++)
                if (Quickshell.screens[i].name === name) screen = Quickshell.screens[i]
            open = true
            helperCheck.running = true
            Qt.callLater(function () { composer.forceActiveFocus() })
        }
    }

    // Forget the conversation; the next message starts a new one (AC 14). Killing the
    // helper only stops reading: the server finishes the turn (D-013).
    function close() {
        open = false
        sendProc.running = false
        transcriptProc.running = false
        conversationId = ""
        messages = []
        pendingText = ""; liveText = ""; status = ""; error = ""
        runners = []; herdSent = ({})
        composer.text = ""
    }

    // A helper that isn't installed can't even start, so nothing else would say so.
    Process {
        id: helperCheck
        command: ["sh", "-c", 'command -v "$0" >/dev/null 2>&1 || echo missing', root.helper]
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() === "missing")
                root.error = "pa-chat isn't on the PATH (see docs/assistant-chat.md)."
        }
    }

    // ── Sending and streaming ───────────────────────────────────────────
    function send() {
        var text = composer.text.trim()
        if (!text || streaming) return
        var cmd = [helper, "send"]
        if (conversationId) cmd.push("--conversation", conversationId)
        cmd.push("--", text)
        composer.text = ""
        startStream(cmd, text)
    }

    // A question answered by an option or a typed date / time (`kind` empty for an option).
    function answer(questionId, text, kind) {
        if (!conversationId || streaming) return
        var cmd = [helper, "answer"]
        if (kind) cmd.push("--kind", kind)
        cmd.push(conversationId, questionId, "--", text)
        startStream(cmd, text)
    }

    function startStream(cmd, shown) {
        error = ""; status = ""; liveText = ""
        pendingText = shown
        sendProc.failed = false
        sendProc.command = cmd
        sendProc.running = true
    }

    function onStreamLine(line) {
        var e
        try { e = JSON.parse(line) } catch (x) { return }
        if (e.event === "started") conversationId = e.conversation_id
        else if (e.event === "text") { liveText += e.delta || ""; status = "" }
        else if (e.event === "tool") status = e.label || ""
        else if (e.event === "error") { error = e.message || "Something went wrong."; sendProc.failed = true }
        else if (e.event === "end") { status = ""; reload() }
    }

    Process {
        id: sendProc
        property bool failed: false
        stdout: SplitParser { onRead: function (line) { root.onStreamLine(line) } }
        onExited: function (code) {
            if (code !== 0 && !failed && root.open)
                root.error = code === 127 ? "pa-chat isn't on the PATH (see docs/assistant-chat.md)."
                                          : "The helper stopped (exit " + code + ")."
            root.status = ""
            if (code !== 0) root.reload()
        }
    }

    // ── The transcript ──────────────────────────────────────────────────
    property bool _reloadAgain: false
    function reload() {
        if (!conversationId) return
        if (transcriptProc.running) { _reloadAgain = true; return }
        transcriptProc.command = [helper, "transcript", conversationId]
        transcriptProc.running = true
    }

    function ingest(text) {
        var lines = text.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var e
            try { e = JSON.parse(lines[i]) } catch (x) { continue }
            if (e.event === "error") { error = e.message || "Couldn't load the conversation."; continue }
            if (e.event !== "transcript" || !Array.isArray(e.messages)) continue
            messages = e.messages
            if (!streaming) { pendingText = ""; liveText = "" }
            // a drafted job offers the runners online
            if (messages.some(function (m) { return m.kind === "job" && m.payload && m.payload.status === "draft" }))
                runAction(["runners"], false)
            list.follow = true
            Qt.callLater(function () { list.positionViewAtEnd() })
        }
    }

    Process {
        id: transcriptProc
        stdout: StdioCollector { onStreamFinished: root.ingest(text) }
        onExited: {
            if (root._reloadAgain) { root._reloadAgain = false; root.reload() }
        }
    }

    // AC 11: while open and something on the page can still change, every 5 s.
    Timer {
        interval: 5000; repeat: true
        running: root.open && root.watching && !root.streaming
        onTriggered: root.reload()
    }

    // ── A card's actions (pa-chat undo / start-job / …) ─────────────────
    // `then` reloads the transcript once the helper has answered.
    function runAction(args, then) {
        if (actionProc.running) return
        actionProc.reloadAfter = then !== false
        actionProc.herdMessage = ""
        actionProc.command = [helper].concat(args)
        actionProc.running = true
    }

    function actionResult(text) {
        var lines = text.split("\n")
        for (var i = 0; i < lines.length; i++) {
            var e
            try { e = JSON.parse(lines[i]) } catch (x) { continue }
            if (e.event === "error") { error = e.message || "That didn't work."; continue }
            if (e.event !== "result") continue
            error = ""
            if (Array.isArray(e.runners)) runners = e.runners
            // Undo answers with the card as it is now: redraw it at once
            if (e.card && e.card.id) {
                var next = messages.slice()
                for (var j = 0; j < next.length; j++) if (next[j].id === e.card.id) next[j] = e.card
                messages = next
            }
        }
    }

    Process {
        id: actionProc
        property bool reloadAfter: true
        property string herdMessage: ""   // the herd message an answer-session is for
        stdout: StdioCollector { onStreamFinished: root.actionResult(text) }
        onExited: function (code) {
            if (code === 127) root.error = "pa-chat isn't on the PATH (see docs/assistant-chat.md)."
            // a session answer that didn't go: its options can be tapped again
            if (code !== 0 && herdMessage) {
                var back = Object.assign({}, root.herdSent); delete back[herdMessage]; root.herdSent = back
            }
            if (reloadAfter) root.reload()
        }
    }

    function answerSession(m, option) {
        var q = m.payload.question
        if (actionProc.running) return
        var sent = Object.assign({}, herdSent); sent[m.id] = option; herdSent = sent
        runAction(["answer-session", m.payload.session_id, q.id, option])
        actionProc.herdMessage = m.id
    }

    // ── The window ──────────────────────────────────────────────────────
    visible: open
    color: "transparent"
    implicitWidth: 640 + 40          // + room for the shadow
    implicitHeight: 720 + 40
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-assistant"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Glass {
        anchors.fill: parent
        anchors.margins: 20
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20 + 16
        spacing: 10

        // head: title, what's happening, keys
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text { text: "●"; color: Colors.accent; font.family: root.mono; font.pixelSize: 12 }
            Text { text: "Assistant"; color: Colors.fg0; font.family: root.mono; font.pixelSize: 15; font.weight: Font.DemiBold }
            Item { Layout.fillWidth: true }
            Kbd { text: "⏎" }
            Text { text: "send"; color: Colors.fg2; font.family: root.mono; font.pixelSize: 11 }
            Kbd { text: "esc" }
            Text { text: "close"; color: Colors.fg2; font.family: root.mono; font.pixelSize: 11 }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Qt.rgba(1, 1, 1, 0.08) }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            boundsBehavior: Flickable.StopAtBounds
            model: root.messages
            delegate: AssistantCard {
                required property var modelData
                width: ListView.view.width
                message: modelData
                chat: root
            }
            footer: Column {
                width: ListView.view.width
                topPadding: root.messages.length ? 10 : 0
                spacing: 10

                // nothing yet
                Text {
                    visible: root.messages.length === 0 && !root.pendingText
                    width: parent.width
                    topPadding: 40
                    horizontalAlignment: Text.AlignHCenter
                    text: "Ask anything: your agenda, a reminder, a note, a ticket."
                    color: Colors.fg2
                    font.family: root.mono; font.pixelSize: 12
                }
                // what was just sent, until the transcript has it
                AssistantCard {
                    visible: root.pendingText !== ""
                    width: parent.width
                    chat: root
                    message: ({ id: "", role: "user", kind: "text", content: root.pendingText })
                }
                AssistantCard {
                    visible: root.liveText !== ""
                    width: parent.width
                    chat: root
                    message: ({ id: "", role: "assistant", kind: "text", content: root.liveText, live: true })
                }
            }
            // Keep to the newest unless he scrolled up to read.
            property bool follow: true
            onMovementEnded: follow = atYEnd
            onCountChanged: if (follow) Qt.callLater(positionViewAtEnd)
            onContentHeightChanged: if (follow) Qt.callLater(positionViewAtEnd)
        }

        // the status line: a tool at work, or the one error
        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.error || root.status || (root.streaming && !root.liveText ? "Thinking…" : "")
            color: root.error ? Colors.red : Colors.fg2
            elide: Text.ElideRight
            font.family: root.mono; font.pixelSize: 11
            font.italic: !root.error
        }

        // the composer
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.min(Math.max(composer.contentHeight, 18), 120) + 20
            radius: 12
            color: Qt.rgba(0, 0, 0, 0.3)
            border.width: 1
            border.color: composer.activeFocus ? Colors.alpha(Colors.accent, 0.5) : Qt.rgba(1, 1, 1, 0.12)

            Flickable {
                id: composerFlick
                anchors { fill: parent; margins: 10 }
                contentHeight: composer.contentHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                TextEdit {
                    id: composer
                    width: composerFlick.width
                    wrapMode: TextEdit.Wrap
                    color: Colors.fg0
                    selectionColor: Colors.alpha(Colors.accent, 0.4)
                    font.family: root.mono; font.pixelSize: 13
                    onCursorRectangleChanged: {
                        if (cursorRectangle.y + cursorRectangle.height > composerFlick.contentY + composerFlick.height)
                            composerFlick.contentY = cursorRectangle.y + cursorRectangle.height - composerFlick.height
                    }
                    Keys.onPressed: function (e) {
                        if (e.key === Qt.Key_Escape) { root.close(); e.accepted = true }
                        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) {
                            root.send(); e.accepted = true
                        }
                    }
                }
                Text {
                    visible: composer.text === ""
                    text: root.streaming ? "The reply is coming…" : root.conversationId ? "Reply…" : "Ask the assistant…"
                    color: Colors.fg2
                    font.family: root.mono; font.pixelSize: 13
                }
            }
        }
    }

    // Esc anywhere in the popup (a card's field keeps its own)
    Item {
        focus: root.open
        Keys.onEscapePressed: root.close()
    }
}
