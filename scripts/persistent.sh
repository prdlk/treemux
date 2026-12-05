#!/usr/bin/env bash

# Persistent sidebar (@treemux-persistent on): while it is on, every window
# of every session has a sidebar, like workmux's global agent sidebar. The
# sidebar keys toggle it for all windows at once; hooks (sidebar.tmux) give
# new windows and sessions one and keep each window's sidebar following a
# live pane. Windows for which @treemux-persistent-skip (a tmux format)
# expands to something other than "" or 0 get none.
#
# Usage:
#   persistent.sh toggle <args> <pane_id>  the sidebar keys (via toggle.sh)
#   persistent.sh off                      close every sidebar
#   persistent.sh sync [<window_id>]       hooks: give the window (all) its sidebar
#   persistent.sh start                    plugin load: on in a new server

CURRENT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

source "$CURRENT_DIR/helpers.sh"
source "$CURRENT_DIR/variables.sh"
source "$CURRENT_DIR/tree_helpers.sh"

# 1 on, 0 off, unset in a server that has not loaded the plugin yet
ENABLED_OPTION="@-treemux-persistent-enabled"
# the toggle.sh args the sidebars are opened with (the sidebar key's)
ARGS_OPTION="@-treemux-persistent-args"

enabled() {
	[ "$(tmux show-option -gqv "$ENABLED_OPTION")" = 1 ]
}

# Sidebar pane ids in treemux's registry (entries can outlive their panes).
registered_sidebars() {
	tmux show-options -g | awk -v prefix="${REGISTERED_SIDEBAR_PREFIX}-" \
		'index($1, prefix) == 1 { print substr($1, length(prefix) + 1) }'
}

# Drop a sidebar from the registry: its own entry and every pane's
# registration that points at it.
forget_sidebar() {
	local sidebar="$1" name value
	tmux set-option -gqu "${REGISTERED_SIDEBAR_PREFIX}-${sidebar}"
	while read -r name value; do
		value="${value#\"}"
		[ "${value%%,*}" = "$sidebar" ] && tmux set-option -gqu "$name"
	done < <(tmux show-options -g | \grep "^${REGISTERED_PANE_PREFIX}-")
}

# The stored args with field 14 (focus) set to $1.
args_with_focus() {
	tmux show-option -gqv "$ARGS_OPTION" | awk -F, -v OFS=, -v focus="$1" '{ $14 = focus; print }'
}

window_has_sidebar() {
	local window="$1" sidebars id
	sidebars="$(registered_sidebars)"
	while read -r id; do
		\grep -qxF "$id" <<<"$sidebars" && return 0
	done < <(tmux list-panes -t "$window" -F '#{pane_id}' 2>/dev/null)
	return 1
}

# Give a window its sidebar, following <pane> when it is one of the window's
# panes, else the active one. A sidebar whose pane is gone (it exited, or it
# was the window's last pane besides sidebars) is closed first, so a window
# never ends up holding only sidebars. With <focus> "focus" the sidebar gets
# focus.
sync_window() {
	enabled || return 0
	# Hooks fire in bursts and the kill-pane below fires them again: one sync
	# per window at a time. The lock goes with the fd, closed on return.
	local lock="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/treemux-persistent-${1#@}.lock" lock_fd
	exec {lock_fd}>"$lock"
	if command -v flock >/dev/null 2>&1; then
		flock "$lock_fd"
	fi
	sync_window_locked "$@"
	exec {lock_fd}>&-
}

sync_window_locked() {
	local window="$1" pane="$2" focus="$3"
	enabled || return 0

	local skip
	skip="$(tmux display-message -p -t "$window" "$(get_tmux_option "@treemux-persistent-skip" "")" 2>/dev/null)" || return 0
	[ -n "$skip" ] && [ "$skip" != 0 ] && return 0

	local sidebars sidebar="" main="" active="" first="" real=" "
	local id is_active width role
	local -A widths=()
	sidebars="$(registered_sidebars)"
	while read -r id is_active width role; do
		if \grep -qxF "$id" <<<"$sidebars"; then
			sidebar="$id"
		elif [ "$role" != sidebar ]; then # not workmux's sidebar
			real+="$id "
			widths[$id]="$width"
			[ -z "$first" ] && first="$id"
			[ "$is_active" = 1 ] && active="$id"
		fi
	done < <(tmux list-panes -t "$window" -F '#{pane_id} #{pane_active} #{pane_width} #{@workmux_role}' 2>/dev/null)

	if [ -n "$sidebar" ]; then
		local owner
		owner="$(tmux show-option -gqv "${REGISTERED_SIDEBAR_PREFIX}-${sidebar}")"
		if [[ -n "$owner" && "$real" == *" $owner "* ]]; then
			[ "$focus" = focus ] && tmux select-pane -t "$sidebar"
			return 0
		fi
		forget_sidebar "$sidebar"
		tmux kill-pane -t "$sidebar"
	fi

	if [[ -n "$pane" && "$real" == *" $pane "* ]]; then
		main="$pane"
	else
		main="${active:-$first}"
	fi
	[ -n "$main" ] || return 0
	[ "${widths[$main]}" -ge "$MINIMUM_WIDTH_FOR_SIDEBAR" ] || return 0
	# the sidebar's watcher outlives this script: keep the lock out of it
	TREEMUX_DIRECT=1 "$CURRENT_DIR/toggle.sh" "$(args_with_focus "$focus")" "$main" {lock_fd}>&-
}

sync_all() {
	local window
	for window in $(tmux list-windows -a -F '#{window_id}'); do
		sync_window "$window" "" ""
	done
}

off() {
	tmux set-option -gq "$ENABLED_OPTION" 0
	local panes id
	panes="$(tmux list-panes -a -F '#{pane_id}')"
	for id in $(registered_sidebars); do
		forget_sidebar "$id"
		\grep -qxF "$id" <<<"$panes" && tmux kill-pane -t "$id"
	done
}

# On: this window first (its sidebar takes focus with the focus key), the
# rest in the background so the key returns at once. On and this window
# already has one: off everywhere. On but none here (too narrow before, or
# a sidebar was killed): open this one.
toggle() {
	local args="$1" pane="$2" window focus
	window="$(tmux display-message -p -t "$pane" '#{window_id}')"
	focus="$(cut -d',' -f14 <<<"$args")"
	if enabled; then
		if window_has_sidebar "$window"; then
			off
		else
			sync_window "$window" "$pane" "$focus"
		fi
		return
	fi
	tmux set-option -gq "$ARGS_OPTION" "$args"
	tmux set-option -gq "$ENABLED_OPTION" 1
	sync_window "$window" "$pane" "$focus"
	sync_all </dev/null &>/dev/null &
}

# A new server (option unset) starts with the sidebar on; a config reload
# keeps whatever state it is in, but takes the reloaded options (position,
# width, ...) for the sidebars opened from now on.
start() {
	tmux set-option -gq "$ARGS_OPTION" "$(tmux show-option -gqv "${VAR_KEY_PREFIX}-$(tree_key)")"
	[ -n "$(tmux show-option -gqv "$ENABLED_OPTION")" ] && return
	tmux set-option -gq "$ENABLED_OPTION" 1
	sync_all
}

case "$1" in
	toggle) toggle "$2" "$3" ;;
	off) off ;;
	sync) if [ -n "$2" ]; then sync_window "$2" "" ""; else sync_all; fi ;;
	start) start ;;
	*)
		echo "Usage: $0 toggle <args> <pane_id> | off | sync [<window_id>] | start" >&2
		exit 2
		;;
esac
exit 0
