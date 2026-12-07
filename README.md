# beeper-server-docker

Run **Beeper Server** — the headless edition of [Beeper](https://www.beeper.com) — 24/7 in **one
container**, together with **bbctl** self-hosted bridges, the **Beeper CLI** and **beeper-mcp** (MCP
with events, a JSON API and a small web UI). It gives AI agents and automations a single API, MCP
server and event stream for all your chats (WhatsApp, Telegram, Signal, Instagram, Messenger…), and
gives you a browser page to set it up. Beeper Desktop does not need to be open, and you don't run Matrix
servers or databases.

```
            Beeper cloud (your account, homeserver, cloud bridges)
                ▲                         ▲
   outbound     │                         │  outbound
┌───────────────┴─────────────────────────┴──────────────┐
│ container                                              │
│  beeper-server   ← client: sees every account, E2EE    │
│  bbctl bridges   ← e.g. sh-whatsapp: extra numbers     │
│  beeper CLI      ← login, verify, link (CLI or web UI) │
│  beeper-mcp      ← MCP + events, API and web UI        │
└───────────────┬────────────────────────────────────────┘
                │ :23373  Client API /v1 · MCP /v0/mcp · events /v1/ws
                │ :8000   web UI / · API /api · MCP /v1/mcp (Bearer)
        your agent / app / browser (same private network)
```

| Inside the image | What it does |
| --- | --- |
| `beeper-server` | Beeper client without a UI. It sees every account in your Beeper account and exposes the Client API (`/v1`), an MCP server (`/v0/mcp`) and a WebSocket of events (`/v1/ws`) on port 23373. |
| `bbctl` | Runs the **self-hosted bridges** listed in `BRIDGES`, for example `sh-whatsapp`. Per Beeper, *"accounts bridged with self-hosting are free and do not count against your account limits"*: use them for extra numbers. |
| `beeper` (CLI) | Login, device verification, account linking and status. |
| `beeper-mcp` | An MCP server that also pushes Beeper events, plus a JSON API and a web UI with the setup steps, on port 8000. Started only when `BEEPER_MCP_API_KEY` is set. |

Beeper Server and the bridges both connect **out** to Beeper. The container needs no inbound port,
domain or TLS certificate to work. Port 8000 is only for clients and browsers on the same private
network.

## Requirements

- A Beeper account, and another device already signed in to it (Beeper Desktop or the phone app), to
  verify the new device.
- An x86_64 Linux host with Docker. Plan for 0.5–1 GB of RAM: measured at about 200 MB idle, 360 MB
  with five accounts, and peaks of about 500 MB while a new account syncs its history.

## Quick start (Docker Compose)

```sh
git clone https://github.com/aorizondo/beeper-server-docker && cd beeper-server-docker
printf 'BEEPER_MCP_API_KEY=%s\nBEEPER_UI_PASSWORD=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 16)" > .env
docker compose up -d --build
```

Then open **http://localhost:8000/**, log in with `BEEPER_UI_PASSWORD`, and follow the page: sign
Beeper Server in (code by email, then verify the device), link accounts, sign `bbctl` in and pair
WhatsApp numbers. The API key from `.env` is what agents use; copy it from there.

Accounts already connected to your Beeper account through Beeper's cloud bridges show up by
themselves.

Prefer a terminal? The same steps are in `beeper-setup` (see below):

```sh
docker exec -it beeper beeper-setup login you@example.com
docker exec -it beeper beeper-setup status
```

Step-by-step guide with what each step shows: [docs/SETUP.md](docs/SETUP.md).

## Deploy on a panel (Easypanel, Coolify, Dokploy…)

1. **Source:** an app from this Git repository (`main`, `Dockerfile`), or the image you build from it.
2. **Volume:** one at `/data`. It holds everything: the server database and encryption keys, and the
   CLI and bbctl logins.
3. **Environment:** `BRIDGES=sh-whatsapp`, or leave it empty; `BEEPER_MCP_API_KEY` (required for the
   MCP and the web UI) and `BEEPER_UI_PASSWORD` (the UI login).
4. **Resources:** a memory limit of 1 GB, and an init process if the panel offers one (Easypanel: *tini*).
5. **No domain and no published port.** Other services on the panel's network reach Beeper at
   `http://<service-host>:23373` and beeper-mcp at `http://<service-host>:8000` (`/` for the UI,
   `/v1/mcp` for agents). Hostnames with `_` are rejected by some HTTP clients, so prefer the alias with
   `-`. Publish 8000 only if you want the UI from your browser: then put it behind HTTPS and set
   `BEEPER_MCP_ALLOWED_HOSTS` to your domain (plus `BEEPER_TRUST_PROXY=1` when the proxy is the one
   terminating TLS).
6. Open the UI (or the service's **console** and `beeper-setup login you@example.com`).
   The image drops to uid 10001 by itself, so there is nothing to configure for that; if the panel lets
   you, drop all capabilities except `CHOWN`, `DAC_OVERRIDE`, `SETUID` and `SETGID`.

## Setup: web UI, or `beeper-setup`

The **web UI** at `http://<host>:8000/` is the main path: Beeper login and device verification, linking
accounts, `bbctl` login, WhatsApp pairing codes and status.

`beeper-setup` in a terminal does the same, for when you have no browser at hand:

| Command | Step |
| --- | --- |
| `beeper-setup login <email>` | 1. Sign Beeper Server in (emailed code) and verify it as a trusted device (emoji comparison) |
| `beeper-setup bridges <email>` | 2. Sign bbctl in; the bridges in `BRIDGES` start within a minute |
| `beeper-setup pair <bridge> <+phone>` | 3. Link a WhatsApp number on a self-hosted bridge with a pairing code ([how it works](docs/BRIDGE-BOT.md)) |
| `beeper-setup link [bridge]` | 3. Link an account on a cloud or on-device bridge (QR or login steps in the terminal) |
| `beeper-setup status` | Server state, verification, bridges and connected accounts |

## Using it from agents and apps

[docs/USING.md](docs/USING.md) covers:
- MCP tools (search, list and send messages…);
- the Client API;
- live events (`message.upserted`);
- forwarding events to webhooks with `beeper watch --webhook`;
- waking an [opencode-apex](https://github.com/aorizondo/opencode-apex) agent with a relay.

## MCP with events, API and web UI (beeper-mcp)

Beeper Server already has its own MCP (`/v0/mcp`), but it has no push events and no API. `beeper-mcp`
runs in the container as one Node process on **port 8000** and serves three things:

| Path | What |
| --- | --- |
| `/` | A **web UI** with the setup steps (Beeper login and verification, linking accounts, `bbctl` login, WhatsApp pairing, status) and the connected chats. Needs `BEEPER_UI_PASSWORD`, see below. |
| `/v1/mcp` | The **MCP** (Streamable HTTP): tools plus push events from Beeper's WebSocket. `Authorization: Bearer $BEEPER_MCP_API_KEY`. |
| `/api` | A small **JSON API** for the UI's own calls: same Bearer key, or the UI session cookie. |
| `/healthz` | Health check, open (no key). |

**Enable it:** set `BEEPER_MCP_API_KEY`. Without it nothing listens on 8000 (one line in the logs says
why); the server itself refuses to start unauthenticated.

```sh
# docker compose: put this in .env next to the compose file (openssl rand -hex 32)
BEEPER_MCP_API_KEY=<random>
BEEPER_UI_PASSWORD=<random>     # the web UI login: without it there is no UI here
```

**The UI needs a password.** The container binds `0.0.0.0`, and beeper-mcp only serves the UI without a
password on a loopback bind (or with `BEEPER_UI_OPEN=1`, which says so in the logs). So with no
`BEEPER_UI_PASSWORD` the page is off and `/api` answers Bearer only: the MCP and the API keep working,
the browser does not. Open **http://localhost:8000/** (or your own host, see
`BEEPER_MCP_ALLOWED_HOSTS`), log in, and do the setup there.

Agents use the MCP at `http://<host>:8000/v1/mcp` with `Authorization: Bearer <key>`; those requests are
not tied to a host name. OpenCode:

```jsonc
"mcp": { "servers": { "beeper-mcp": {
  "type": "remote",
  "url": "http://beeper:8000/v1/mcp",
  "headers": { "Authorization": "Bearer {env:BEEPER_MCP_API_KEY}" },
  "oauth": false
} } }
```

| Env | Default | |
| --- | --- | --- |
| `BEEPER_MCP_API_KEY` | *(empty)* | Turns beeper-mcp on. Bearer key for `/v1/mcp` and `/api`. |
| `BEEPER_UI_PASSWORD` | *(empty)* | Web UI login. Without it the UI is off on `0.0.0.0` (see above). |
| `BEEPER_UI` | `1` | `0` disables the web UI; MCP and API keep working. |
| `BEEPER_UI_OPEN` | *(unset)* | `1` serves the UI with no password even on `0.0.0.0`: only on a port nobody else can reach. |
| `BEEPER_MCP_ALLOWED_HOSTS` | *(unset)* | Comma list of `host` or `host:port` accepted for the UI and cookie-authenticated `/api`, besides localhost/127.0.0.1/[::1]. Other `Host` gets **421** (DNS-rebinding guard). Bearer requests are not restricted. |
| `BEEPER_TRUST_PROXY` | *(unset)* | `1` only behind a reverse proxy: then `X-Forwarded-For`/`X-Forwarded-Proto` are honoured. |
| `BEEPER_MCP_SETUP` | `0` | Setup tools over **MCP**: `0` none, `1` all except account-destroying ones, `full` also recovery-key reset and remove-login. The UI and `/api` always have every setup action. |
| `BEEPER_MCP_HOST` | `0.0.0.0` in the image | Address beeper-mcp binds to. |
| `BEEPER_MCP_PORT` | `8000` | Where beeper-mcp listens. |
| `BEEPER_MCP_READONLY` | `0` | `1` exposes read-only tools only (no sending, no archive…). |
| `BEEPER_ACCESS_TOKEN` | *(unset)* | **Preferred:** a dedicated limited token (read-only or read+write). |
| `BEEPER_TOKEN_FILE` | newest `/data/.beeper/targets/*.json` | Fallback: the **full-access** token written by `beeper-setup login`. |
| `BEEPER_MCP_UPLOAD_DIR` | *(unset)* | Directory for uploads by local file path. Unset disables them; never point it at `/data`. |
| `BEEPER_MCP_MAX_UPLOAD_BYTES` | beeper-mcp's own | Cap for one upload. |
| `BEEPER_MCP_MAX_REPLAY_MS` | beeper-mcp's own | How far back an events stream may replay. |
| `BBCTL_BIN` | `bbctl` on PATH | What the UI's `bbctl` login runs. |

The container logs which token source it uses (`[mcp] token source: …`) and the UI state (password,
open, or off), never the token or the password. Health: `/healthz`, also probed by the image's
`HEALTHCHECK` when the MCP is enabled.

**Before the package is published** on npm, build with a local tarball:

```sh
mkdir -p vendor && cp /path/to/beeper-mcp-0.1.0.tgz vendor/
docker build --build-arg BEEPER_MCP_PKG=/tmp/vendor/beeper-mcp-0.1.0.tgz -t beeper .
```

(`vendor/` is in the build context; only `.gitkeep` is committed.)

## Security and terms

- **Whoever has the API token can read and send in all your chats.** Keep port 23373 on a private
  network. Never put it behind a public domain without an extra auth layer.
- **The web UI and the MCP on 8000 are the same access.** Keep `BEEPER_MCP_API_KEY` secret, always set
  `BEEPER_UI_PASSWORD` when 8000 leaves loopback (`BEEPER_UI_OPEN=1` is for a port only you can reach),
  keep 8000 on the private network, and prefer `BEEPER_MCP_READONLY=1` and a limited token where sending
  is not needed. Behind a proxy, list its hostname in `BEEPER_MCP_ALLOWED_HOSTS` and set
  `BEEPER_TRUST_PROXY=1`.
- **Never give a chatbot agent `BEEPER_MCP_SETUP=full`.** That exposes recovery-key reset and
  remove-login as MCP tools; keep the default `0` (no setup tools) and do the setup from the UI, whose
  actions are authenticated by your own login.
- **Nothing runs as root.** The container starts as root only to give `/data` to the unprivileged user
  `10001` (a one-time `chown` on an existing volume, logged as `[start] /data is not owned by
  10001:10001`) and drops straight after; server, bridges, CLI and MCP run as `beeper`. The Compose file
  drops all capabilities except the four needed for that drop.
- `/data` holds your encryption keys and logins: back it up and protect it like a password store.
- Beeper's terms: personal use. Automating at scale can get accounts suspended, and WhatsApp's own
  terms apply to bridged numbers.
- Beeper Server is not documented on developers.beeper.com yet: its behaviour may change between versions.

## Updating

Versions and checksums are pinned in the `ARG`s of the [Dockerfile](Dockerfile). The comment above
each one says where to read the new values. `NODE_VERSION` tracks the latest 22.x (beeper-mcp needs
Node 22 or newer; don't jump major) and `BEEPER_MCP_PKG` pins beeper-mcp itself. Rebuild, and the volume
keeps every login — the first start after a rebuild chowns `/data` to `10001` if it is still owned by
root.

## Image

GitHub Actions builds `ghcr.io/aorizondo/beeper-server`. It is **private**: Beeper Server, bbctl and
the CLI are Beeper's software, so this repository ships only the recipe that downloads and verifies them.
Build your own image from this repo, or fork it and let the workflow publish to your account.

Tags: every push to `main` publishes `latest` and the Beeper Server version (e.g. `4.3.352`). A
published GitHub release `vX.Y.Z` also publishes `X.Y.Z` (a prerelease publishes only that tag). Pull
requests only build the image.

> **A package published from a public repository starts out public.** After the first run, open
> *Package settings → Change visibility* and set it to **Private**: later builds keep that setting.
> Visibility can't be changed through the API.

## Troubleshooting

[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md): verification that never shows up, bbctl login
hanging, self-hosted bridges missing from `accounts add`, pairing codes expiring, noisy logs.

## License

The files in this repository are under the [MIT license](LICENSE). Beeper Server, bbctl, the Beeper CLI
and the bridges they download are covered by their own licenses and terms.
