export ICLOUD="~/Library/Mobile\ Documents/com~apple~CloudDocs"

if [ -d "$(eval echo ${ICLOUD//>/})" ]; then
  alias icloud="cd $ICLOUD"
  alias work="cd $ICLOUD/Work/"
fi

export DROPBOX="$HOME/Dropbox"

# if [ -d $DROPBOX ]; then
# fi

export PATH="/usr/local/opt/gnu-sed/libexec/gnubin:$PATH"

# T3 Code: no product usage events.
export T3CODE_TELEMETRY_ENABLED=false

###################################

alias ap='ansible-playbook'

###################################

justified_db_restore() {
  local date_format="$1"
  local db_name="${2:-justified_prod}" # defaults to justified_prod if not provided

  if [ -z "$date_format" ]; then
    echo "Usage: db_restore_date YYYY-MM-DD [database_name]"
    return 1
  fi

  local encrypted_file="$HOME/Downloads/${date_format}.sql.gz.encrypted"
  local decrypted_file="$HOME/Downloads/out-${date_format}.sql.gz"

  echo "Decrypting: $encrypted_file"
  ./script/db_backup_decrypt -f "$encrypted_file" || return 1

  echo "Restoring to database: $db_name"
  ./script/db_restore restore -f "$decrypted_file" -d "$db_name"
}

###################################

# Color the tmux pane of Claude Code with a random dark color. Reset the pane when Claude exits.
# All colors have OKLCH lightness 0.22 and chroma 0.02. No hue is near the blue terminal background.
claude() {
  local bgs=('#211811' '#1f1910' '#1a1b11' '#151d14' '#101d1a' '#0f1d1f' '#181923' '#1d1821' '#21171c' '#221617')
  [[ -z $TMUX_PANE ]] && { command claude "$@"; return; }
  tmux set -p -t "$TMUX_PANE" window-style "bg=${bgs[RANDOM % $#bgs + 1]}"
  { command claude "$@" } always { tmux set -pu -t "$TMUX_PANE" window-style }
}

###################################
