# Distribution Plugin

This plugin packages and distributes the Salesforce Claude Code Multi-Agent System to new orgs, teams, or git repositories.

## Purpose

Enable any Salesforce team to adopt the 4-stream Claude Code agent system in under 5 minutes by providing:
- A portable package of all `.claude/` configuration
- A bootstrap script for new projects
- An adaptation guide for different org types

---

## Distribution Package Contents

When distributing to a new team or org, include these directories and files:

```
.claude/
├── settings.json          # Permissions and model config
├── agents/                # 4 sub-agent definitions
├── commands/              # 7 slash commands
├── skills/                # 5 skill directories with SKILL.md files
├── hooks/                 # 4 hook scripts (chmod +x required)
└── plugins/               # This file + README.md

CLAUDE.md                  # Project context (customize per org)
reports/                   # 10 report specs (output/ excluded from package)
docs/salesforce-claude-agents-guide.html
README.md
```

---

## Bootstrap Script

Run this in any Salesforce DX project to adopt the agent system:

```bash
#!/bin/bash
# bootstrap-claude-agents.sh
# Usage: bash bootstrap-claude-agents.sh <source-repo-path> <target-project-path>

SOURCE=${1:-"."}
TARGET=${2:-"."}

echo "Bootstrapping Claude Code agents from $SOURCE to $TARGET..."

# Copy .claude directory
cp -r "$SOURCE/.claude" "$TARGET/"
chmod +x "$TARGET/.claude/hooks/"*.sh

# Copy report specs (not output)
mkdir -p "$TARGET/reports/output"
cp "$SOURCE/reports/"*.md "$TARGET/reports/"
touch "$TARGET/reports/output/.gitkeep"

# Copy docs
mkdir -p "$TARGET/docs"
cp "$SOURCE/docs/salesforce-claude-agents-guide.html" "$TARGET/docs/"

# Copy CLAUDE.md and README
cp "$SOURCE/CLAUDE.md" "$TARGET/CLAUDE.md"

echo ""
echo "Bootstrap complete. Next steps:"
echo "1. Edit CLAUDE.md with your org-specific settings"
echo "2. Update .claude/settings.json if you need different permissions"
echo "3. Run 'claude' in $TARGET to start"
```

---

## Customizing CLAUDE.md for Your Org

Before distributing to a new org, update these values in `CLAUDE.md`:

```markdown
# Customize these for your org:
- **SF API Version**: (check `sfdx-project.json`)
- **Project name**: (your project name)
- **Metadata root**: (usually `force-app/main/default/`)
- **Scratch org config**: (path to scratch def JSON)
- **Manifest**: (path to `package.xml`)
```

---

## Org Type Adaptation Guide

### Vanilla Sales/Service Cloud Org
- Remove OmniStudio-specific SOQL from reverse-engineer agent
- Focus security analysis on sharing rules, flows, and process builders
- Update `metadata-patterns/SKILL.md` to match your field naming conventions

### Experience Cloud Org
- Add `ExperienceBundle`, `Network`, `NavigationMenu` to retrieve metadata types
- Add Experience Cloud security checks to `security-analysis/SKILL.md`
- Add community component patterns to `lwc-patterns/SKILL.md`

### Revenue Cloud / Industries Org (this template)
- Already pre-configured for `omnistudio` namespace
- `ProcessIntegrationProviderAdvanced` pattern in `apex-best-practices/SKILL.md`
- OmniStudio SOQL limitations already documented

### CPQ Org
- Add `SBQQ__*` object queries to reverse-engineer agent SOQL
- Add CPQ-specific pricing and quoting patterns to skills
- Add `sbaa__Approval__c` flows to process-flow analysis

### Financial Services Cloud
- Add `FinancialAccount`, `AssetsAndLiabilities` to data dictionary queries
- Add FSC sharing patterns to security analysis skill

---

## GitHub Actions Integration

Add to `.github/workflows/claude-pr-review.yml` for automatic PR review:

```yaml
name: Claude PR Review
on:
  pull_request:
    paths:
      - 'force-app/**'

jobs:
  review:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0

      - name: Setup Salesforce CLI
        run: npm install -g @salesforce/cli

      - name: Setup Claude Code
        run: npm install -g @anthropic-ai/claude-code
        env:
          ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}

      - name: Run PR Review Agent
        run: |
          sf org login sfdx-url --sfdx-url-stdin <<< "${{ secrets.SF_AUTH_URL }}"
          claude --non-interactive "/sf-pr-review" \
            --output reports/output/pr-review-${{ github.head_ref }}-$(date +%Y%m%d).md
        env:
          ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}

      - name: Upload Review Report
        uses: actions/upload-artifact@v4
        with:
          name: pr-review-report
          path: reports/output/pr-review-*.md
```

---

## Package Export (Zip)

Create a portable zip of the agent configuration:

```bash
# Create distribution package
zip -r salesforce-claude-agents-v1.0.zip \
  .claude/ \
  CLAUDE.md \
  reports/*.md \
  docs/salesforce-claude-agents-guide.html \
  README.md \
  --exclude "reports/output/*" \
  --exclude ".claude/hooks/*.log"

echo "Package created: salesforce-claude-agents-v1.0.zip"
echo "Size: $(du -sh salesforce-claude-agents-v1.0.zip | cut -f1)"
```

---

## Version History

| Version | Date | Changes |
|---------|------|---------|
| 1.0 | 2026-06-24 | Initial release — 4 streams, 5 skills, 7 commands, 10 report specs |

---

## Future Plugin Roadmap

| Plugin | Status | Description |
|--------|--------|-------------|
| `jira-integration` | Planned | Auto-create Jira issues from org-analysis findings |
| `confluence-export` | Planned | Push generated reports to Confluence spaces |
| `github-pr` | Planned | Native GitHub PR creation from new-dev agent |
| `slack-notify` | Planned | Send analysis summary to Slack channel on completion |
| `copado-integration` | Planned | Trigger pipeline validations from pr-review agent |
