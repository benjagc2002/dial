#!/bin/sh
# Dial plugin — the latest GitHub Actions run of one repository.
# Needs the GitHub CLI, signed in:  brew install gh && gh auth login
# Network: talks to github.com through `gh`; Dial itself makes no network calls.
REPO="owner/name"     # <- change this to the repository you want to watch

command -v gh >/dev/null 2>&1 || { echo "gh (GitHub CLI) is not installed: brew install gh" >&2; exit 1; }
[ "$REPO" = "owner/name" ] && { echo "Edit ci-status.2m.sh and set REPO=owner/name" >&2; exit 1; }

gh run list --repo "$REPO" --limit 1 --json status,conclusion,workflowName,headBranch,url --jq '
  .[0] // empty |
  (if .status != "completed" then "Running"
   elif .conclusion == "success" then "Passing"
   else "Failing" end) as $state |
  {
    value: $state,
    caption: .headBranch,
    ring: (if $state == "Running" then 0.5 else 1 end),
    icon: (if $state == "Failing" then "xmark.seal" else "checkmark.seal" end),
    color: (if $state == "Failing" then "#ff6b5e" elif $state == "Running" then "#facc15" else "#4ade80" end),
    alert: ($state == "Failing"),
    detail: [ { label: "Workflow", value: .workflowName }, { label: "Repository", value: "'"$REPO"'" } ],
    open: .url
  }'
