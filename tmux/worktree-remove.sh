#!/bin/sh
# Remove the worktree of the current directory and its branch, then kill
# tmux window $1. Ask for "yes" first when the worktree has uncommitted
# changes or commits that are on no remote.

window=$1
changes=$(git status --porcelain 2>/dev/null)
unpushed=$(git log --oneline HEAD --not --remotes 2>/dev/null)

if [ -n "$changes" ] || [ -n "$unpushed" ]; then
  [ -n "$changes" ] && printf 'Uncommitted changes:\n%s\n\n' "$changes"
  [ -n "$unpushed" ] && printf 'Commits on no remote:\n%s\n\n' "$unpushed"
  printf 'This work will be lost. Type yes to remove: '
  read -r answer
  [ "$answer" = yes ] || exit 0
fi

if ! { wt remove --foreground -f -D && tmux kill-window -t "$window"; }; then
  printf 'Press Enter'
  read -r _
fi
