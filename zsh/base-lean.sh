#!/usr/bin/env zsh
# Lean ZSH configuration - replaces oh-my-zsh with standalone plugins
# Performance-optimized for fast startup

have() {
  type "$1" &> /dev/null
}

###############################################################################
# THEME & COLORS
###############################################################################

# Single theme for all systems; no platform detection needed
ZSH_THEME="termieter"

# Colors for ls and autocompletion
if have dircolors; then
  eval $( dircolors -b $TRM/zsh/LS_COLORS )
fi

###############################################################################
# COMPLETION SYSTEM - OPTIMIZED
###############################################################################

# Enable completion system
autoload -Uz compinit

# Only regenerate compdump once per day (performance optimization)
# This gives ~50-100ms speedup on subsequent shell loads
if [[ -n ${ZDOTDIR:-$HOME}/.zcompdump(#qN.mh+24) ]]; then
  compinit
else
  compinit -C
fi

# Add external completion paths
fpath=(/usr/local/share/zsh-completions $fpath)

# Completion styling
zstyle ':completion:*' menu yes=long select
zstyle ':completion:*' use-cache yes
zstyle ':completion:*' cache-path "$HOME/.zsh/cache"
zstyle ':completion:*:functions' ignored-patterns '_*'
zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS}

# Speed up git completion
zstyle ':completion:*:*:git:*' verbose no
zstyle ':completion:*:*:git:*' format '%B%d%b'
zstyle ':completion:*:*:git:*' group-name ''
zstyle ':completion:*:*:git:*' list-colors ${(s.:.)LS_COLORS}
zstyle ':completion:*:*:git:*' use-cache yes
zstyle ':completion:*:*:git:*' cache-path "$HOME/.zsh/cache"
# Prioritize branches and tags
zstyle ':completion:*:*:git:*' group-order common-commands branches tags remotes
# Only show branches and tags for checkout/pull/etc
zstyle ':completion:*:*:git-checkout:*' branches true
zstyle ':completion:*:*:git-checkout:*' tags true
zstyle ':completion:*:*:git-pull:*' branches true
zstyle ':completion:*:*:git-merge:*' branches true
# Avoid full status check during completion
zstyle ':completion:*:*:git:*' ignore-line true


###############################################################################
# HISTORY SETTINGS
###############################################################################

# When listing options (by `setopt', `unsetopt', `set -o' or `set +o'),
# those turned on by default appear in the list prefixed with `no'.
setopt notify                  # Report status of background jobs immediately
setopt extendedhistory        # Save timestamp in history
setopt inc_append_history     # Appends every command to history once executed
setopt share_history          # Reloads history whenever you use it
setopt histreduceblanks       # Remove superfluous blanks from commands
setopt histignorespace        # Don't save commands starting with space
setopt histignorealldups      # Don't save duplicates

###############################################################################
# OTHER OPTIONS
###############################################################################

# Disable auto title
DISABLE_AUTO_TITLE="true"

# Show dots while waiting for completion
COMPLETION_WAITING_DOTS="true"

# Autosuggest optimization (if plugin is installed)
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE="20"
ZSH_AUTOSUGGEST_USE_ASYNC=1

###############################################################################
# LOAD PLUGINS
###############################################################################

# Cache the `<bin> init zsh` output keyed on the binary's mtime.
# The output is static shell code, so it can be reused across shells.
# Usage: _cached_init <label> <binary> <init args...>
zmodload zsh/stat
_cached_init() {
  local label="$1" bin="$2"
  shift 2
  # NB: not `path` — that shadows zsh's special $path array
  local bin_path=${commands[$bin]}
  [[ -n "$bin_path" ]] || return 1
  local mtime
  mtime=$(stat "$bin_path")
  mtime=${mtime#*mtime}
  mtime=${mtime%%$'\n'*}
  mtime=${mtime//[!0-9]/}
  [[ -n "$mtime" ]] || return 1
  local cache_file="$HOME/.cache/termieter/${label}-init"
  if [[ -r "$cache_file" ]]; then
    local cached
    IFS= read -r cached < "$cache_file"
    if [[ "$cached" == "# $mtime" ]]; then
      source "$cache_file"
      return 0
    fi
  fi
  local init_out
  if ! init_out=$(command "$bin" "$@"); then
    # Fall back to the inline path on failure
    eval "$(command "$bin" "$@")"
    return 0
  fi
  mkdir -p "$HOME/.cache/termieter"
  local tmp="$cache_file.tmp.$$"
  { printf '# %s\n' "$mtime"
    print -r -- "$init_out"
  } > "$tmp"
  mv "$tmp" "$cache_file"
  source "$cache_file"
}

# Check if starship is available - use it instead of theme if present
if have starship; then
  _cached_init starship starship init zsh
else
  # Load minimal plugins when not using starship

  # Load our custom theme
  if [[ -f "$TRM/zsh/themes/termieter.zsh-theme" ]]; then
    source "$TRM/zsh/themes/termieter.zsh-theme"
  fi

  # History substring search (universal)
  [[ -f "$TRM/zsh/plugins/history-substring-search.zsh" ]] && \
    source "$TRM/zsh/plugins/history-substring-search.zsh"

  # Colored man pages (universal)
  [[ -f "$TRM/zsh/plugins/colored-man-pages.zsh" ]] && \
    source "$TRM/zsh/plugins/colored-man-pages.zsh"

  # Platform-specific plugins
  if [[ $OS == 'OSX' ]]; then
    # fzf integration handled in common.sh
    [[ -f "$TRM/zsh/plugins/mix-fast.zsh" ]] && source "$TRM/zsh/plugins/mix-fast.zsh"
    [[ -f "$TRM/zsh/plugins/git.zsh" ]] && source "$TRM/zsh/plugins/git.zsh"
    [[ -f "$TRM/zsh/plugins/asdf.zsh" ]] && source "$TRM/zsh/plugins/asdf.zsh"
  fi

  # Debian-specific: minimal, no extra plugins needed
fi

###############################################################################
# KEY BINDINGS
###############################################################################

bindkey -e  # Use emacs keybindings

# Alt+Left / Alt+Right as CSI sequences (Ghostty with alt+arrow unbound, kitty)
bindkey '^[[1;3D' backward-word
bindkey '^[[1;3C' forward-word

###############################################################################
# LOAD USER CUSTOMIZATIONS
###############################################################################

# Load base shell configuration
[ -f $TRM/zsh/base.sh ] && source $TRM/zsh/base.sh

# Load user-specific local config
[ -f $HOME/.zshrc.local ] && source $HOME/.zshrc.local

###############################################################################
# ALIASES
###############################################################################

alias reload!='exec zsh'
