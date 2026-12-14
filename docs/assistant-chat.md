# Assistant chat popup (SUPER+I)

Ask the personal assistant (`assistant.draculhome.org`) from the desktop without opening a
browser. **SUPER+I** opens a small glass popup over the current workspace with the text box
focused; the reply streams in place, and everything it shows is handled there: Undo, a
question's options or a date / time box, a builder job's runner pick and Start, a tickets
card's Start / Unattended, a ticket edit's Apply / Discard, and a PC session's replies and
option buttons. It is a desktop client of the assistant's JSON API, like the phone's quick
sheet (personal-assistant#20, D-135).

| key | does |
|---|---|
| SUPER+I | open / close |
| ⏎ | send |
| ⇧⏎ | newline |
| esc | close |

Each opening is a **new conversation**: the first message creates it, the next ones post to
it, and closing forgets it. A reply still being written when it closes finishes on the
server and is in the web chat's history. While the conversation holds a job, tickets, a
ticket edit or a PC session's message, the popup reloads it every 5 s so their state stays
current. An error (the API, the network, a missing token) is one red line under the list; it
never closes the popup.

## Files (`quickshell/.config/quickshell/`)

| file | what it is |
|---|---|
| `AssistantChat.qml` | the popup: its own layer-shell window with exclusive keyboard focus, the message list, the status line and the composer; runs `pa-chat` |
| `AssistantCard.qml` | one message, drawn by its `kind` (text, question, confirmation, job, tickets, ticket_edit, herd, error) |
| `shell.qml` | `GlobalShortcut { name: "chat" }` toggles it |
| `hypr/.config/hypr/hyprland.lua` | `bind(mainMod .. " + I", "Assistant: Chat", global("quickshell:chat"))` |

It uses the shell's own look (`Glass`, `Colors`, `Btn`, `Kbd`, like the agent board).

## The helper it needs: `pa-chat`

The popup never talks to the API itself. Every call goes through **`pa-chat`**, a one-file
Python helper in the personal-assistant repo (`ops/desktop/pa_chat.py`, its README says
more). It holds the service token, reads it from `~/.config/assistant/token.env` (the
`assistant` skill's file, chmod 600, refused otherwise), and prints one JSON object per line;
the token is never on a command line and QML never sees it. Install it once:

```sh
ln -s ~/projects/personal/personal-assistant/ops/desktop/pa_chat.py ~/.local/bin/pa-chat
```

`~/.local/bin` has to be on the `PATH` Quickshell starts with; when it isn't, the popup says
"pa-chat isn't on the PATH".

Replies are Markdown that `pa-chat` has already reduced to a safe subset (no raw HTML, no
images, links only to `http(s)://` and `obsidian://`); the popup draws that with Qt's
Markdown and opens only those links, in the browser or Obsidian. A reply still streaming is
shown as plain text until the transcript replaces it.

## Testing against another server

`PA_BASE` and `PA_CHAT_CMD` in Quickshell's environment point it elsewhere: a loopback base
such as the assistant's verify stack (`PA_BASE=http://127.0.0.1:<port>`) needs no token, and
`PA_CHAT_CMD=/path/to/pa_chat.py` runs a helper that isn't on the `PATH`.
