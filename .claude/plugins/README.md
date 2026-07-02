# Plugins

This directory is for Claude Code plugin extensions that add custom capabilities to the agent system.

## Adding a Plugin

Create a `.md` file here with a plugin definition. Plugins can provide:
- Additional tools or tool wrappers
- Custom data sources
- External service integrations (Jira, Confluence, GitHub, Slack)

## Planned Plugins

| Plugin | Purpose | Status |
|--------|---------|--------|
| `jira-integration.md` | Create Jira tickets from org analysis findings | Planned |
| `confluence-export.md` | Publish reverse engineering docs to Confluence | Planned |
| `github-pr.md` | Auto-post PR review results as GitHub PR comments | Planned |
| `slack-notify.md` | Send org health summary to a Slack channel | Planned |

## MCP Extensions

If your team uses additional MCP servers, add them to `.claude/settings.json` under `mcpServers`.
