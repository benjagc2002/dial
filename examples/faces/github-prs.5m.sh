#!/bin/sh
# Dial plugin — pull requests waiting for your review.
# Needs the GitHub CLI, signed in:  brew install gh && gh auth login
# Network: this script talks to github.com through `gh`; Dial itself makes no network calls.
command -v gh >/dev/null 2>&1 || { echo "gh (GitHub CLI) is not installed: brew install gh" >&2; exit 1; }

gh search prs --review-requested=@me --state=open --limit 20 \
  --json title,url,repository --jq '
  {
    value: (length | tostring),
    caption: "PRs",
    ring: ([length / 10, 1] | min),
    icon: "arrow.triangle.pull",
    color: "#a78bfa",
    alert: (length > 0),
    detail: [ .[:4][] | { label: .repository.name, value: (.title | .[0:26]) } ],
    open: "https://github.com/pulls/review-requested"
  }'
