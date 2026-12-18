---
name: trello-investigate
description: Open one tmux window with its own worktree and Claude session for each Justified Trello card in "In Progress" that is assigned to the user (pieter/pierot), and start an investigation of that card. Use when the user asks to start, pick up, open or investigate their Trello cards, "my cards", or the cards in "In Progress". Not for reading or fixing one card in the current session.
---

# Trello cards to Claude sessions

Each card gets a window in the tmux session `justified`, a worktree on
`fix/<slug>`, and a Claude session that investigates the card and writes a plan.
Your job ends when the sessions run. Do not investigate the cards yourself.

## 1. Find the cards

Trello works only in the signed-in Chrome: curl returns 401 and there is no MCP.

Load the Chrome tools in one ToolSearch call: `tabs_context_mcp`, `navigate`,
`computer`, `javascript_tool`, `browser_batch`, `tabs_close_mcp`. Open
https://trello.com/b/38Bc08yC/justified, wait 6 seconds, then run:

```js
const list = [...document.querySelectorAll('[data-testid="list"]')].find(l =>
  l.querySelector('[data-testid="list-name"], h2')?.textContent.trim() === 'In Progress');
list ? [...list.querySelectorAll('[data-testid="list-card"]')].map(c => {
  const [, , id, slug] = c.querySelector('a[href*="/c/"]').pathname.split('/');
  const members = [...new Set([...c.querySelectorAll('[title*="("]')]
    .map(m => m.title.match(/\(([^)]+)\)/)?.[1]))];
  return { id, slug, members };
}).filter(c => !c.members.length || c.members.includes('pierot'))
  .map(c => `${c.id} ${c.slug.replace(/^\d+-/, '')} ${c.members.join('+') || 'NO-MEMBERS'}`)
  .join('\n') : 'list not found';
```

- The output is `<card id> <slug> <members>`. The slug comes from the card URL,
  because the Chrome tool blocks some card titles as cookie data.
- The board front can omit members. For each `NO-MEMBERS` card, open
  `https://trello.com/c/<id>` and read the "Leden" section in a screenshot.
- "Bord niet gevonden" or HTTP 429 is the Trello rate limit. Wait and retry.

Close the tab. If no card is assigned to `pierot`, say so and stop.

## 2. Open the windows

Put one `open_card` line per card at the end of this block and run it in one Bash
call with a timeout of 120 seconds per card. The cards run one after the other,
because `wt` copies the ignored files into each new worktree.

```bash
R=/Users/pieterm/Work/jackjoe/justified
open_card() { # card id, slug
  local branch="fix/$2" pane i
  if git -C "$R" show-ref --quiet "refs/heads/$branch"; then
    echo "SKIPPED, branch exists: $branch"; return
  fi
  pane=$(tmux new-window -d -P -F '#{pane_id}' -t justified: -c "$R")
  sleep 4
  tmux send-keys -t "$pane" -l "wt_claude $branch"
  tmux send-keys -t "$pane" Enter
  for i in $(seq 1 24); do
    sleep 5
    tmux capture-pane -p -t "$pane" | grep -q 'INSERT' && break
  done
  if ! tmux capture-pane -p -t "$pane" | grep -q 'INSERT'; then
    echo "NOT READY: $pane $branch"
    tmux capture-pane -p -t "$pane" | grep -v '^\s*$' | tail -20; return
  fi
  tmux send-keys -t "$pane" -l "Investigate: https://trello.com/c/$1 Be critical, test it, validate it. Your plan should only fix what is described."
  sleep 1
  tmux send-keys -t "$pane" Enter
  sleep 10
  echo "STARTED: $(tmux display-message -p -t "$pane" '#{window_index}') $branch"
  tmux capture-pane -p -t "$pane" | grep -v '^\s*$' | cut -c1-160 | head -8
}
open_card <card id> <slug>
```

- `wt_claude` is a zsh function of the user. It needs an interactive shell, so it
  runs through `send-keys` and not directly in the Bash tool.
- `INSERT` is the vim mode line of Claude Code. It shows that the prompt accepts
  text. Text that arrives earlier goes to the shell.
- `-d` keeps the user on the current window.
- An existing branch means that the card was started before. A second prompt would
  repeat that work, so report the card and let the user decide.
- For `NOT READY`, read the pane output and report the cause. Do not approve a
  prompt in that pane for the user.

## 3. Report

Give a table with window, card link and branch. List the skipped cards and the
cards that did not start.

The branches start from the local `develop`. Run
`git fetch origin develop && git rev-list --count develop..origin/develop` and
report the number when it is not 0.
