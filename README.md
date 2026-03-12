# copilot-bridge

An MCP (Model Context Protocol) server that lets Claude delegate tasks to GitHub Copilot as an autonomous subagent. Copilot runs with full tool access (file read/write, bash, code execution), streams all events in real-time, and supports concurrent sessions and mid-task steering.

```
Claude Code  ──MCP──▶  copilot-bridge  ──SDK──▶  GitHub Copilot CLI
```

## Prerequisites

- **Node.js v22.16.0+**
- **Claude Code** — [claude.ai/code](https://claude.ai/code)
- **GitHub CLI** authenticated with a Copilot subscription

```bash
brew install gh    # macOS — https://cli.github.com for others
gh auth login
```

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/Khairul989/copilot-bridge/main/scripts/install.sh | bash
```

Restart Claude Code when done.

### Manual install

Download the binary for your platform from [Releases](https://github.com/Khairul989/copilot-bridge/releases/latest):

| Platform | File |
|----------|------|
| macOS (Apple Silicon) | `copilot-bridge-macos-arm64.tar.gz` |
| macOS (Intel) | `copilot-bridge-macos-x64.tar.gz` |
| Linux (arm64) | `copilot-bridge-linux-arm64.tar.gz` |
| Linux (x64) | `copilot-bridge-linux-x64.tar.gz` |

```bash
tar -xzf copilot-bridge-<platform>.tar.gz
cd copilot-bridge-<platform>
./install.sh
```

## Uninstall

```bash
claude mcp remove copilot-bridge
rm ~/.local/bin/copilot-bridge ~/.local/bin/copilot-bridge-bin
```

## Tools

| Tool | Description |
|------|-------------|
| `copilot_list_models` | List available models with tier, context window, and policy |
| `copilot_delegate` | Spawn an autonomous Copilot agent to work on a task |
| `copilot_poll` | Drain buffered events from a session (supports `wait_ms` long-polling) |
| `copilot_steer` | Send a follow-up message to a running or idle session |
| `copilot_status` | Lightweight status check without draining the event buffer |
| `copilot_abort` | Terminate a session immediately |
| `copilot_list` | List all active and recently completed sessions |

## Usage

Once registered, Claude can delegate work to Copilot autonomously:

> "Ask the Copilot subagent (using gpt-5.1-codex) to refactor src/utils.ts to use async/await."

You can also steer mid-task:

> "Tell the agent to also add JSDoc comments while it's at it."

## Configuration

| Variable | Default | Description |
|----------|---------|-------------|
| `COPILOT_DEFAULT_MODEL` | `claude-sonnet-4-5` | Fallback model when none specified |
| `COPILOT_DEFAULT_TIMEOUT_MS` | `300000` (5 min) | Per-session task timeout |
| `COPILOT_SESSION_TTL_MS` | `600000` (10 min) | How long completed sessions stay in memory |
