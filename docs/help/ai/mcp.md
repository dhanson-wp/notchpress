---
title: Connect an AI app
summary: NotchPress has a built-in MCP server, so Claude, ChatGPT, Codex, Cursor, and other MCP apps can draft posts into the notch with the subscription you already pay for. Add NotchPress to the app's MCP settings, and nothing an AI asks to publish goes out until you click Publish.
section: ai
order: 1
since: 0.1.0
verified: 0.6.1
covers: [Sources/NPAI/MCP/*.swift, Sources/NotchPress/Services/MCPHost.swift, Sources/NotchPress/Settings/AIAppsSettings.swift, Sources/NotchPress/Composer/Banners.swift]
aliases: [mcp, claude, chatgpt, cursor, codex, ai agent, model context protocol, claude desktop]
related: [start/agent-install, publishing/publish, help/troubleshooting]
---

# Connect an AI app

NotchPress has a built-in MCP server, so Claude, ChatGPT, Codex, Cursor, and other MCP apps can draft posts into the notch with the subscription you already pay for. Add NotchPress to the app's MCP settings, and nothing an AI asks to publish goes out until you click Publish.

MCP (Model Context Protocol) is the standard way AI apps talk to other apps. NotchPress doesn't sell AI and doesn't need its own.

The AI can draft as much as it likes. Publishing is different: when an AI app asks to publish, the draft waits in the notch until you click **Publish**. To let it go straight through instead, turn off **Ask me in the notch before an AI app publishes** in **Settings > AI apps**.

## What the AI can do

| Tool | What it does |
| --- | --- |
| `list_sites` | Lists your sites, the post formats and taxonomies each one supports, and whether it has Jetpack Social or a newsletter. |
| `list_drafts` | Lists drafts waiting in NotchPress. |
| `get_draft` | Reads one draft in full. |
| `create_draft` | Starts a new draft and shows it in the notch. Never publishes. |
| `update_draft` | Changes the fields you name and leaves the rest alone. |
| `attach_media` | Adds a file from your Mac or a public URL to a draft. |
| `search_terms` | Finds tags, categories, and other terms your site already uses. |
| `publish_draft` | Sends a draft to your site. Usually waits for your click in the notch. |

The AI writes post text in light Markdown, the same way you do in the composer.

## Before you start

1. Move NotchPress to your Applications folder.
2. Open it at least once and add a site.
3. Leave it running. If it's closed, AI apps can still see the tools, but every call answers "Open NotchPress first."

Every setup on this page points at the same command:

```
/Applications/NotchPress.app/Contents/MacOS/NotchPress --mcp
```

That command doesn't open a second copy of the app. It's a small bridge that passes messages between the AI app and the NotchPress that's already running.

## Claude Desktop

1. In Claude Desktop, open **Settings > Developer > Edit Config**. That opens `~/Library/Application Support/Claude/claude_desktop_config.json`.
2. Add NotchPress under `mcpServers`:

```json
{
  "mcpServers": {
    "notchpress": {
      "command": "/Applications/NotchPress.app/Contents/MacOS/NotchPress",
      "args": ["--mcp"]
    }
  }
}
```

3. Save the file and quit Claude Desktop completely (Command-Q), then open it again.
4. Ask something like "Draft a short post for my blog about today's release notes." You'll see the draft land in the notch.

If the file already lists other servers, add the `notchpress` entry next to them inside the same `mcpServers` block.

> **Tip:** **Settings > AI apps** in NotchPress has a **Copy setup for Claude Desktop** button that copies this block for you.

## Claude Code

Run this once in Terminal:

```sh
claude mcp add --scope user notchpress -- /Applications/NotchPress.app/Contents/MacOS/NotchPress --mcp
```

`--scope user` makes NotchPress available in every project. Leave it off to add it to the current project only. Run `claude mcp list` to check it's connected.

## Cursor

1. Open `~/.cursor/mcp.json` (or **Cursor Settings > MCP > Add new MCP server**).
2. Add:

```json
{
  "mcpServers": {
    "notchpress": {
      "command": "/Applications/NotchPress.app/Contents/MacOS/NotchPress",
      "args": ["--mcp"]
    }
  }
}
```

3. Save. Cursor picks up the change in a few seconds. If it doesn't, restart Cursor.

## ChatGPT desktop app and Codex

The ChatGPT desktop app, the Codex CLI, and the Codex IDE extension share one MCP setup, so you only add NotchPress once.

In the ChatGPT desktop app, open **Settings > MCP servers > Add server**. Choose STDIO, paste the command `/Applications/NotchPress.app/Contents/MacOS/NotchPress` (with `--mcp` as the argument), and save.

Or from Terminal:

```sh
codex mcp add notchpress -- /Applications/NotchPress.app/Contents/MacOS/NotchPress --mcp
```

Or by hand in `~/.codex/config.toml`:

```toml
[mcp_servers.notchpress]
command = "/Applications/NotchPress.app/Contents/MacOS/NotchPress"
args = ["--mcp"]
```

ChatGPT on the web can't reach apps on your Mac, so this only works in the desktop app and Codex. Your plan and workspace settings decide whether MCP servers are available to you.

## Other MCP apps

Any app that can launch a local (stdio) MCP server works. Give it the command `/Applications/NotchPress.app/Contents/MacOS/NotchPress` with the argument `--mcp`.

## Connect over HTTP instead

If an app can only connect to MCP servers over HTTP, you can point it at NotchPress directly. NotchPress listens on your Mac only (127.0.0.1), on a port the system picks each time it starts. It writes the current port and a private access token to:

```
~/Library/Application Support/NotchPress/mcp-endpoint.json
```

Only your user account can read that file. Use `http://127.0.0.1:<port>/mcp` as the server URL and send the token as `Authorization: Bearer <token>`. Because the port and token change when NotchPress restarts, the stdio command is the better choice whenever an app supports it. Treat the token like a password and don't paste it into anything you share.

## Troubleshooting

**Every tool says "Open NotchPress first."** NotchPress isn't running, or it was force-quit before it could update the endpoint file. Open it and try again. You don't need to restart the AI app.

**The AI app says the server failed to start.** Check the path. NotchPress has to be in `/Applications`, and the path is case-sensitive. You can test it in Terminal: run `/Applications/NotchPress.app/Contents/MacOS/NotchPress --mcp` and type `{"jsonrpc":"2.0","id":1,"method":"ping"}` then Return. You should get a reply back. Press Control-D to stop.

**A draft says "waiting for approval."** That's on purpose. Look at the notch and click **Publish**, or open the draft to change it first.

**"NotchPress rejected the connection."** Quit and reopen NotchPress so it writes a fresh token.

The bridge writes its messages to standard error, so they show up in the AI app's MCP logs (in Claude Desktop, `~/Library/Logs/Claude/`). It never logs your token or your API keys.

## Protocol details

For people building MCP clients: NotchPress supports MCP 2026-07-28 (stateless requests with `_meta` and `server/discover`) and the earlier 2025-11-25, 2025-06-18, 2025-03-26, and 2024-11-05 versions through `initialize`. Over HTTP it follows Streamable HTTP: POST with JSON replies, `202` for notifications, `405` for GET and DELETE, a bearer token on every request, and `403` for any `Origin` that isn't localhost.
