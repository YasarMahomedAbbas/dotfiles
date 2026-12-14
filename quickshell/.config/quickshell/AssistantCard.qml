import QtQuick
import QtQuick.Layouts

// One message of the assistant chat popup (AssistantChat.qml), drawn by its `kind`:
//   text          his words (plain), or the reply's Markdown (`content_md`, already reduced
//                 by pa-chat to the safe subset: no HTML, no images, web / Obsidian links only)
//   question      its options as buttons; a date / time / datetime question a text box
//   confirmation  what was done, with Undo while it can be undone
//   job           a builder job: drafted, the runners online, Remember and Start; else its state
//   tickets       a project's ready tickets, each with Start (and Unattended where offered)
//   ticket_edit   the proposed change with Apply / Discard, then its status
//   herd          a PC session's reply, its question's options as buttons
//   error         one line
// Every button runs a pa-chat command through `chat`, which reloads the transcript after.
Item {
    id: root

    property var message: ({})
    property var chat: null

    readonly property string mono: "JetBrainsMono Nerd Font"
    readonly property var p: message.payload || ({})
    readonly property string kind: message.kind || "text"
    readonly property bool mine: message.role === "user" && kind !== "herd"
    readonly property bool busy: chat ? chat.acting || chat.streaming : true

    implicitHeight: bubble.height
    height: implicitHeight

    function openLink(url) {
        // Only the web and Obsidian (pa-chat already dropped every other link).
        if (/^(https?:\/\/|obsidian:\/\/)/i.test(String(url))) Qt.openUrlExternally(url)
    }
    function run(args) { if (chat) chat.runAction(args) }

    // Qt draws a Markdown link in the platform's dark blue whatever linkColor or palette
    // say; only an inline style colours it. So each link pa-chat kept (http(s) and
    // obsidian only, the rest already reduced to text, `<` already escaped) becomes an
    // <a> with the accent colour. Code spans and fences are left alone.
    function tinted(md) {
        var hex = String(Colors.accent).slice(0, 7)
        var link = /\[([^\[\]]*)\]\(\s*((?:https?|obsidian):\/\/[^\s()"'<>]*)\s*\)/gi
        var out = [], fence = ""
        var lines = String(md).split("\n")
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i], open = line.match(/^ {0,3}(`{3,}|~{3,})/)
            if (fence) {
                if (open && open[1][0] === fence[0] && open[1].length >= fence.length) fence = ""
                out.push(line); continue
            }
            if (open) { fence = open[1]; out.push(line); continue }
            // odd pieces are code spans
            var parts = line.split(/(`+[^`]*`+)/)
            for (var j = 0; j < parts.length; j += 2)
                parts[j] = parts[j].replace(link, function (m, t, u) {
                    return '<a href="' + u + '" style="color:' + hex + '; text-decoration:none">' + t + '</a>'
                })
            out.push(parts.join(""))
        }
        return out.join("\n")
    }

    // A few words for a state the server names (`needs_you` → "needs you").
    function said(s) { return String(s || "").replace(/_/g, " ") }
    function upper(s) { return s.charAt(0).toUpperCase() + s.slice(1) }

    Rectangle {
        id: bubble
        anchors.right: root.mine ? parent.right : undefined
        anchors.left: root.mine ? undefined : parent.left
        width: root.mine ? Math.min(col.implicitWidth + 24, parent.width * 0.82) : parent.width
        height: col.implicitHeight + 20
        radius: 12
        color: root.kind === "error" ? Colors.alpha(Colors.red, 0.12)
             : root.mine ? Colors.alpha(Colors.accent, 0.16)
             : Qt.rgba(1, 1, 1, 0.05)
        border.width: 1
        border.color: root.kind === "error" ? Colors.alpha(Colors.red, 0.4)
                    : root.mine ? Colors.alpha(Colors.accent, 0.3)
                    : root.kind === "text" ? Qt.rgba(1, 1, 1, 0.08)
                    : Qt.rgba(1, 1, 1, 0.14)

        ColumnLayout {
            id: col
            x: 12; y: 10
            width: root.mine ? implicitWidth : bubble.width - 24
            spacing: 8

            // ── the card's head: what kind of card it is ────────────────
            Text {
                visible: text !== ""
                text: root.kind === "confirmation" ? (root.p.status === "undone" ? "Undone" : "Done")
                    : root.kind === "tickets" ? "Ready · " + (root.p.name || root.p.project || "")
                    : root.kind === "ticket_edit" ? (root.p.kind === "comment" ? "Comment on " : "Edit ")
                        + (root.p.name || root.p.project || "") + (root.p.number ? " #" + root.p.number : "")
                    : root.kind === "herd" ? "⌁ " + (root.p.name || "Session") + (root.p.ref ? " · " + root.p.ref : "")
                    : ""
                color: Colors.fg2
                font.family: root.mono; font.pixelSize: 11; font.weight: Font.Bold
                font.letterSpacing: 0.5
            }

            // ── the words ───────────────────────────────────────────────
            Text {
                id: words
                visible: text !== "" && root.kind !== "tickets" && root.kind !== "ticket_edit"
                Layout.fillWidth: !root.mine
                Layout.maximumWidth: root.mine ? root.width * 0.82 - 24 : -1
                text: root.message.content_md !== undefined ? root.tinted(root.message.content_md) : (root.message.content || "")
                // Only pa-chat's reduced Markdown is drawn as Markdown; his words, and the
                // reply while it streams (not yet reduced), stay plain text.
                textFormat: root.message.content_md !== undefined ? Text.MarkdownText : Text.PlainText
                wrapMode: Text.Wrap
                color: root.kind === "error" ? Colors.red : Colors.fg0
                linkColor: Colors.accent
                font.family: root.mono; font.pixelSize: 13
                lineHeight: 1.15
                onLinkActivated: function (url) { root.openLink(url) }
                HoverHandler { cursorShape: words.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
            }

            // ── question: options, or a date / time box ─────────────────
            Flow {
                visible: root.kind === "question" && root.chat && root.chat.openQuestionId === root.message.id
                         && (root.p.options || []).length > 0
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: root.p.options || []
                    Btn {
                        required property string modelData
                        text: modelData
                        onClicked: root.chat.answer(root.message.id, modelData, "")
                    }
                }
            }
            RowLayout {
                visible: root.kind === "question" && root.chat && root.chat.openQuestionId === root.message.id
                         && ["date", "time", "datetime"].indexOf(root.p.kind) >= 0
                Layout.fillWidth: true
                spacing: 6
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: 8
                    color: Qt.rgba(0, 0, 0, 0.3)
                    border.width: 1
                    border.color: whenInput.activeFocus ? Colors.alpha(Colors.accent, 0.5) : Qt.rgba(1, 1, 1, 0.12)
                    TextInput {
                        id: whenInput
                        anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        color: Colors.fg0
                        font.family: root.mono; font.pixelSize: 12
                        clip: true
                        onAccepted: if (text.trim()) root.chat.answer(root.message.id, text.trim(), root.p.kind)
                        Keys.onEscapePressed: root.chat.close()
                    }
                    Text {
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        visible: whenInput.text === ""
                        text: root.p.kind === "date" ? "2026-12-15" : root.p.kind === "time" ? "14:05" : "2026-12-15 14:05"
                        color: Colors.fg2
                        font.family: root.mono; font.pixelSize: 12
                    }
                }
                Btn {
                    text: "Send"
                    primary: true
                    onClicked: if (whenInput.text.trim()) root.chat.answer(root.message.id, whenInput.text.trim(), root.p.kind)
                }
            }

            // ── confirmation: Undo, or how it went ──────────────────────
            RowLayout {
                visible: root.kind === "confirmation" && (undo.visible || undoState.text !== "")
                spacing: 8
                Btn {
                    id: undo
                    visible: root.p.undo_available === true && root.p.status !== "undone"
                    text: "Undo"
                    opacity: root.busy ? 0.5 : 1
                    onClicked: if (!root.busy) root.run(["undo", root.p.action_id])
                }
                Text {
                    id: undoState
                    visible: text !== ""
                    text: root.p.undo_error || ""
                    color: root.p.undo_error ? Colors.red : Colors.fg2
                    font.family: root.mono; font.pixelSize: 11
                }
            }

            // ── job ─────────────────────────────────────────────────────
            ColumnLayout {
                id: job
                visible: root.kind === "job"
                Layout.fillWidth: true
                spacing: 8

                readonly property bool draft: root.p.status === "draft"
                readonly property var online: (root.chat ? root.chat.runners : [])
                    .filter(function (r) { return r.online }).map(function (r) { return r.host })
                property string host: ""
                property bool remember: false
                readonly property string picked: online.indexOf(host) >= 0 ? host : (online.length ? online[0] : "")

                Text {
                    visible: root.p.request !== undefined && root.p.request !== ""
                    Layout.fillWidth: true
                    text: root.p.request || ""
                    wrapMode: Text.Wrap
                    color: Colors.fg1
                    font.family: root.mono; font.pixelSize: 12
                }
                Text {
                    visible: !job.draft
                    Layout.fillWidth: true
                    text: root.p.status ? root.upper(root.said(root.p.status)) + (root.p.host ? " on the " + root.p.host.toUpperCase() : "")
                                        : "This job is gone."
                    color: root.p.status === "failed" ? Colors.red : root.p.status === "done" ? Colors.green : Colors.accent
                    font.family: root.mono; font.pixelSize: 12; font.weight: Font.DemiBold
                }
                Text {
                    visible: !job.draft && !!(root.p.waiting || root.p.outcome)
                    Layout.fillWidth: true
                    text: root.p.waiting || root.p.outcome || ""
                    wrapMode: Text.Wrap
                    color: Colors.fg1
                    font.family: root.mono; font.pixelSize: 12
                }
                Flow {
                    visible: !job.draft && (root.p.links || []).length > 0
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: root.p.links || []
                        Btn {
                            required property var modelData
                            text: (modelData.label || "Link") + (modelData.title ? " · " + modelData.title : "")
                            onClicked: root.openLink(modelData.url)
                        }
                    }
                }

                // drafted: where to run it, Remember, Start
                Text {
                    visible: job.draft && job.online.length === 0
                    text: root.chat && root.chat.runners.length ? "No runner is online." : "Looking for runners…"
                    color: Colors.fg2
                    font.family: root.mono; font.pixelSize: 11
                }
                RowLayout {
                    visible: job.draft && job.online.length > 0
                    spacing: 6
                    Repeater {
                        model: job.online
                        Btn {
                            required property string modelData
                            text: modelData === "pc" ? "PC" : "VPS"
                            primary: job.picked === modelData
                            onClicked: job.host = modelData
                        }
                    }
                    // Remember for this chat
                    Row {
                        spacing: 6
                        leftPadding: 6
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14; height: 14; radius: 4
                            color: job.remember ? Colors.accent : "transparent"
                            border.width: 1
                            border.color: job.remember ? Colors.accent : Qt.rgba(1, 1, 1, 0.3)
                            Text { anchors.centerIn: parent; visible: job.remember; text: "✓"; color: Colors.bg0; font.pixelSize: 10 }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Remember for this chat"
                            color: Colors.fg1
                            font.family: root.mono; font.pixelSize: 11
                        }
                        MouseArea {
                            width: parent.width; height: parent.height
                            x: -parent.leftPadding
                            cursorShape: Qt.PointingHandCursor
                            onClicked: job.remember = !job.remember
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Btn {
                        text: "Start"
                        primary: true
                        opacity: root.busy ? 0.5 : 1
                        onClicked: if (!root.busy && job.picked)
                            root.run(["start-job", root.p.job_id, job.picked, job.remember ? "--remember" : "--forget"])
                    }
                }
            }

            // ── tickets ─────────────────────────────────────────────────
            ColumnLayout {
                visible: root.kind === "tickets"
                Layout.fillWidth: true
                spacing: 6

                Text {
                    visible: root.p.unavailable === true
                    text: "The board can't be read right now."
                    color: Colors.fg2
                    font.family: root.mono; font.pixelSize: 12
                }
                Text {
                    visible: root.p.unavailable !== true && (root.p.tickets || []).length === 0
                    text: "Nothing is ready."
                    color: Colors.fg2
                    font.family: root.mono; font.pixelSize: 12
                }
                Repeater {
                    model: root.p.tickets || []
                    RowLayout {
                        required property var modelData
                        readonly property bool ready: modelData.state === "ready"
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            text: "#" + modelData.number
                            color: Colors.accent
                            font.family: root.mono; font.pixelSize: 12; font.weight: Font.Bold
                        }
                        Text {
                            Layout.fillWidth: true
                            text: modelData.title || ""
                            elide: Text.ElideRight
                            color: ready ? Colors.fg0 : Colors.fg2
                            font.family: root.mono; font.pixelSize: 12
                        }
                        Text {
                            visible: !ready
                            text: modelData.state === "started" ? (modelData.stage ? "started · " + root.said(modelData.stage) : "started")
                                : modelData.state === "moved" ? "moved" : "gone"
                            color: modelData.state === "started" ? Colors.green : Colors.fg2
                            font.family: root.mono; font.pixelSize: 11
                        }
                        Btn {
                            visible: ready && root.p.unattended === true
                            text: "Unattended"
                            opacity: root.busy ? 0.5 : 1
                            onClicked: if (!root.busy)
                                root.run(["start-ticket", root.p.project, root.p.action, String(modelData.number), "--unattended"])
                        }
                        Btn {
                            visible: ready
                            text: "Start"
                            primary: true
                            opacity: root.busy ? 0.5 : 1
                            onClicked: if (!root.busy)
                                root.run(["start-ticket", root.p.project, root.p.action, String(modelData.number)])
                        }
                    }
                }
                Text {
                    visible: (root.p.more || 0) > 0
                    text: "+" + root.p.more + " more on the board"
                    color: Colors.fg2
                    font.family: root.mono; font.pixelSize: 11
                }
            }

            // ── ticket edit ─────────────────────────────────────────────
            ColumnLayout {
                visible: root.kind === "ticket_edit"
                Layout.fillWidth: true
                spacing: 6

                Text {
                    visible: !!root.p.title
                    Layout.fillWidth: true
                    text: root.p.title || ""
                    elide: Text.ElideRight
                    color: Colors.fg1
                    font.family: root.mono; font.pixelSize: 12
                }
                Text {
                    visible: root.p.status === undefined || root.p.status === null
                    text: "This edit is gone."
                    color: Colors.fg2
                    font.family: root.mono; font.pixelSize: 12
                }
                // the proposed change, scrollable
                Rectangle {
                    visible: proposal.text !== ""
                    Layout.fillWidth: true
                    implicitHeight: Math.min(proposal.implicitHeight + 16, 220)
                    radius: 8
                    color: Qt.rgba(0, 0, 0, 0.25)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.08)
                    Flickable {
                        anchors { fill: parent; margins: 8 }
                        contentHeight: proposal.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Text {
                            id: proposal
                            width: parent.width
                            text: {
                                var out = []
                                if (root.p.new_title) out.push("Title: " + root.p.new_title)
                                if (root.p.comment) out.push(root.p.comment)
                                if (root.p.body) out.push(root.p.body)
                                if (root.p.append) out.push("Added to the description:\n" + root.p.append)
                                return out.join("\n\n")
                            }
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: Colors.fg0
                            font.family: root.mono; font.pixelSize: 12
                        }
                    }
                }
                RowLayout {
                    spacing: 6
                    Btn {
                        visible: root.p.status === "proposed"
                        text: "Apply"
                        primary: true
                        opacity: root.busy ? 0.5 : 1
                        onClicked: if (!root.busy)
                            root.run(["ticket-edit", root.message.conversation_id, root.message.id, "apply"])
                    }
                    Btn {
                        visible: root.p.status === "proposed"
                        text: "Discard"
                        opacity: root.busy ? 0.5 : 1
                        onClicked: if (!root.busy)
                            root.run(["ticket-edit", root.message.conversation_id, root.message.id, "discard"])
                    }
                    Text {
                        visible: !!root.p.status && root.p.status !== "proposed"
                        text: root.p.error ? root.said(root.p.status) + ": " + root.p.error : root.said(root.p.status)
                        color: root.p.error || root.p.status === "failed" ? Colors.red
                             : root.p.status === "applied" ? Colors.green : Colors.fg2
                        font.family: root.mono; font.pixelSize: 11
                    }
                    Btn {
                        visible: !!root.p.url && root.p.status === "applied"
                        text: "Open the ticket"
                        onClicked: root.openLink(root.p.url)
                    }
                }
            }

            // ── a PC session's question ─────────────────────────────────
            ColumnLayout {
                id: herdQ
                readonly property var q: root.p.question || null
                readonly property bool open: !!q && root.chat && root.chat.openHerdId === root.message.id
                                              && !q.answer_note
                visible: root.kind === "herd" && !!q
                Layout.fillWidth: true
                spacing: 6

                Text {
                    visible: !!(herdQ.q && (herdQ.q.header || herdQ.q.text))
                    Layout.fillWidth: true
                    text: herdQ.q ? [herdQ.q.header, herdQ.q.text].filter(function (x) { return x }).join(" · ") : ""
                    wrapMode: Text.Wrap
                    color: Colors.fg0
                    font.family: root.mono; font.pixelSize: 12; font.weight: Font.DemiBold
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: herdQ.q ? herdQ.q.options || [] : []
                        Btn {
                            required property string modelData
                            readonly property bool can: herdQ.open && !root.busy
                            text: modelData
                            primary: root.chat && root.chat.herdSent[root.message.id] === modelData
                            opacity: can || primary ? 1 : 0.45
                            onClicked: if (can) root.chat.answerSession(root.message, modelData)
                        }
                    }
                }
                Text {
                    visible: !!(herdQ.q && herdQ.q.answer_note)
                    Layout.fillWidth: true
                    text: herdQ.q ? herdQ.q.answer_note || "" : ""
                    wrapMode: Text.Wrap
                    color: Colors.fg2
                    font.family: root.mono; font.pixelSize: 11; font.italic: true
                }
            }
        }
    }
}
