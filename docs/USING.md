# Using it from agents and apps

Everything is served by Beeper Server on port **23373**. Clients on the same private network use
`http://<host>:23373`. Every endpoint except `/v1/info` and the OAuth endpoints needs
`Authorization: Bearer <token>`.

The MCP with events, the JSON API and the setup web UI (`beeper-mcp`) are a separate listener on port
**8000**, with their own API key: see
[beeper-mcp: web UI, MCP with events, and API](#beeper-mcp-web-ui-mcp-with-events-and-api-port-8000).

## The token

- **Limited token (recommended):** create one through Beeper's OAuth flow (`/oauth/*`, see the
  [Beeper Desktop API docs](https://developers.beeper.com)) with only the scopes a client needs, and
  pass it to the client — for `beeper-mcp`, as `BEEPER_ACCESS_TOKEN`.
- **Full access token (fallback):** `beeper-setup login` stores one in
  the newest file in `/data/.beeper/targets/` (field `auth.accessToken`). It can read and send in every chat: use
  it only as the fallback, and treat it like a password.

## MCP, Beeper's own (`/v0/mcp`, streamable HTTP)

| Tools |
| --- |
| `search`, `search_chats`, `get_chat`, `list_messages`, `search_messages`, `get_accounts`, `search_docs` |
| `send_message`, `archive_chat`, `set_chat_reminder`, `clear_chat_reminder`, `focus_app` |

OpenCode example (remote MCP server):

```jsonc
"mcp": { "servers": { "beeper": {
  "type": "remote",
  "url": "http://beeper:23373/v0/mcp",
  "headers": { "Authorization": "Bearer {env:BEEPER_ACCESS_TOKEN}" },
  "oauth": false
} } }
```

Put an **approval rule** on `send_message`: it sends from your real accounts.

## beeper-mcp: web UI, MCP with events, and API (port 8000)

`/v0/mcp` above is Beeper's own MCP: tools only, nothing is pushed, no setup page. The image also ships
`beeper-mcp`, one Node process on port **8000** that serves:

| Path | What |
| --- | --- |
| `/` | **Web UI**: setup (Beeper login and device verification, linking accounts, `bbctl` login, WhatsApp pairing, status) and the chats. Requires `BEEPER_UI_PASSWORD` on a `0.0.0.0` bind. |
| `/v1/mcp` | **MCP over Streamable HTTP**, with push events. `Authorization: Bearer <BEEPER_MCP_API_KEY>`. |
| `/api` | **JSON API** behind the UI: the same Bearer key, or the UI session cookie. |
| `/healthz` | Health check, open (no auth); the image's `HEALTHCHECK` probes it. |

Set `BEEPER_MCP_API_KEY` to turn it on: with no key nothing listens on 8000 and the log says so — the
server refuses to start unauthenticated.

**The UI is off without a password here.** The container binds `0.0.0.0`, and beeper-mcp only serves the
page with no password on a loopback bind (or with `BEEPER_UI_OPEN=1`, logged as `web UI: OPEN`). So:
`BEEPER_UI_PASSWORD` set → UI on with login; unset → UI off, `/api` Bearer-only, MCP unaffected;
`BEEPER_UI=0` → UI off always. The log states which of the three you got.

```jsonc
"mcp": { "servers": { "beeper-mcp": {
  "type": "remote",
  "url": "http://beeper:8000/v1/mcp",
  "headers": { "Authorization": "Bearer {env:BEEPER_MCP_API_KEY}" },
  "oauth": false
} } }
```

**Events.** Through this server an agent does not poll: it opens an events stream and OpenCode's
automations can be woken by incoming messages (the stream is an MCP tool result, so the agent gets the
event, not your shell). Use it for "when someone writes in this chat, answer" flows; keep
`beeper watch --webhook` for pushing into n8n or any other HTTP endpoint. One process serves every
client, so several agents and the UI share a single Beeper WebSocket.

**Read-only.** `BEEPER_MCP_READONLY=1` exposes the read tools only — no sending, no archiving, no
reminders. Good default for a shared or always-on agent.

**Setup from the UI.** The page runs the same steps as `beeper-setup`; `beeper-setup` in the console
still works and is what you use with no browser. Over **MCP**, setup tools are off by default
(`BEEPER_MCP_SETUP=0`); `1` exposes them except the account-destroying ones and `full` adds recovery-key
reset and remove-login — do not give `full` to a chatbot agent. The UI and `/api` always have every
setup action.

**Host and proxy guards.** The UI and cookie-authenticated `/api` only answer for localhost/127.0.0.1/
`[::1]` plus whatever you list in `BEEPER_MCP_ALLOWED_HOSTS` (`host` or `host:port`, comma separated);
any other `Host` header gets **421**, which stops DNS rebinding. Bearer requests (`/v1/mcp`, `/api` with
the key) are not Host-restricted. Set `BEEPER_TRUST_PROXY=1` only when a reverse proxy is in front, so
`X-Forwarded-For`/`-Proto` are honoured.

**Which token.** Point `BEEPER_ACCESS_TOKEN` at a **dedicated limited token** (read-only, or read+write)
created through Beeper's OAuth flow (`/oauth/*`, see the [Beeper Desktop API
docs](https://developers.beeper.com)): that is the recommended setup, and the token then lives in one
variable instead of the full-access file. Without it the server falls back to `BEEPER_TOKEN_FILE`
(the newest `/data/.beeper/targets/*.json`; each `beeper-setup login` writes one and revokes the previous token), the **full-access** token from the Beeper login. The log says
which source is used (`[mcp] token source: …`); the token itself is never logged and never on a command
line, only in the environment of the beeper-mcp process.

**Related env:** `BEEPER_MCP_HOST` (`0.0.0.0` in the image), `BEEPER_MCP_PORT` (default `8000`),
`BEEPER_URL` (default `http://127.0.0.1:23373`), `BBCTL_BIN` (`bbctl` on PATH), plus
`BEEPER_UI_PASSWORD`, `BEEPER_UI_OPEN`, `BEEPER_UI`, `BEEPER_MCP_ALLOWED_HOSTS`, `BEEPER_TRUST_PROXY` and
`BEEPER_MCP_SETUP` above, and, for uploads and replays:

| Env | Effect |
| --- | --- |
| `BEEPER_MCP_UPLOAD_DIR` | Directory for uploads by local file path. Leave it unset: path uploads stay disabled (the safest default). Never point it at `/data` — that is where keys and logins live. |
| `BEEPER_MCP_MAX_UPLOAD_BYTES` | Largest single upload accepted. |
| `BEEPER_MCP_MAX_REPLAY_MS` | How far back an events stream may replay. |

## Client API (`/v1`)

The same API as Beeper Desktop: accounts, chats, messages, send, bridges, login sessions. The CLI in
the image is a full client for it:
- `beeper chats list`
- `beeper messages list --chat <id>`
- `beeper send text --to <id> --message …`
- `beeper api get /v1/...`

## Live events (`/v1/ws`)

A WebSocket that pushes `chat.upserted`, `chat.deleted`, `message.upserted` and `message.deleted`.
Subscribe after connecting with `{"type":"subscriptions.set","requestID":"1","chatIDs":["*"]}`.

- **Quick check:** `beeper watch --include-type message.upserted --json`.
- **Forward to a webhook:** `beeper watch --include-type message.upserted --webhook https://… --webhook-secret …`
  posts each event, for example to n8n.
- **Your own messages** come with `isSender: true`. Drop them before waking anyone.

## Waking an agent (opencode-apex)

[opencode-apex](https://github.com/aorizondo/opencode-apex) wakes an OpenCode agent when an outside
program calls its `events.ingest` RPC.

A small relay next to OpenCode:
1. holds the WebSocket open;
2. normalizes each `message.upserted` into `{source: "beeper", type: "message.received", eventID, payload}`;
3. calls `events.ingest`;
4. an apex subscription that filters on the chat id delivers the task to the agent.

The relay design, in any language: the `apex-callbacks` skill shipped with opencode-apex, in its
`references/relays.md`.

Both connections are outbound from the relay: OpenCode and the relay can run anywhere that can reach
port 23373.
