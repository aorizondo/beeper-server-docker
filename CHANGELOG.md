# Changelog

## 0.2.0 — 2026-12-07

- Node 22.23.5 in the image, running `beeper-mcp` (`ARG BEEPER_MCP_PKG`, a local `vendor/` tarball allowed before it is on npm) as its own HTTP server on port 8000: MCP at `/v1/mcp`, JSON API at `/api`, a web UI at `/`, setup from the browser.
- `start.sh` supervises `beeper-mcp serve` on 8000 when `BEEPER_MCP_API_KEY` is set (the server refuses to start without it); nothing listens there otherwise. Keys and tokens travel only in the environment, never in argv.
- New `EXPOSE 8000` and a `HEALTHCHECK` for `/v1/info` plus `/healthz` when the MCP is on.
- Optional web UI login (`BEEPER_UI_PASSWORD`, strongly recommended when exposed), `BEEPER_UI=0` to disable the UI.
- Security defaults from beeper-mcp: the UI is off without a password on the `0.0.0.0` bind (`BEEPER_UI_OPEN=1` to override), the UI and cookie-authenticated `/api` only accept `Host` names in `BEEPER_MCP_ALLOWED_HOSTS` plus localhost (421 otherwise), `BEEPER_TRUST_PROXY=1` for a reverse proxy, and setup over MCP is `0` by default (`1`, `full` opt-in).
- Everything runs as uid/gid 10001; `start.sh` fixes an existing `/data` volume once and drops privileges, and `beeper-setup` drops too. Compose keeps only `CHOWN`/`DAC_OVERRIDE`/`SETUID`/`SETGID` and `no-new-privileges`.
- `BEEPER_MCP_UPLOAD_DIR`, `BEEPER_MCP_MAX_UPLOAD_BYTES` and `BEEPER_MCP_MAX_REPLAY_MS` pass through; a limited `BEEPER_ACCESS_TOKEN` is the recommended token, with the newest Beeper CLI target in `/data/.beeper/targets/` as fallback (each `beeper-setup login` revokes the previous token, so a fixed `desktop.json` could hold a dead one). Needs beeper-mcp ≥ 0.1.1, which reads the CLI's `auth.accessToken`.
- Image workflow: pull requests only build; a published GitHub release `vX.Y.Z` also tags the image `X.Y.Z` (prereleases don't move `latest`).
- Docker Compose and docs: the web UI, the MCP URL, the OpenCode remote config, read-only mode, the token choice and the post-upgrade `/data` ownership migration.

## 0.1.1 — 2026-11-25

- Beeper Server 4.3.229 → 4.3.352. Its built-in MCP (`/v0/mcp`) gains the tools added in 4.3.326: `download_attachment`,
  `upload_file`, `search_contacts`, `start_chat`, `edit_message`, `delete_message` and `react`; `send_message` takes an attachment.

## 0.1.0 — 2026-10-25

- One image with Beeper Server 4.3.229, bbctl v0.15.0 and Beeper CLI 0.6.2, all pinned and checksum-verified.
- `start.sh` supervises the server and the bridges in `BRIDGES`, restarting each one with backoff.
- `beeper-setup` drives the setup: `login`, `bridges`, `pair` (WhatsApp pairing code via the bridge bot), `link` and `status`.
- Docker Compose file, panel deployment notes, and a GitHub Actions workflow that builds a private GHCR image.
