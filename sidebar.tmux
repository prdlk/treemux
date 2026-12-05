#!/usr/bin/env bash

CURRENT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
SCRIPTS_DIR="$CURRENT_DIR/scripts"

source "$SCRIPTS_DIR/helpers.sh"
source "$SCRIPTS_DIR/variables.sh"
source "$SCRIPTS_DIR/tree_helpers.sh"

set_default_key_binding_options() {
	local nvim_command="$(nvim_command)"
	local tree_nvim_init_file="$(tree_nvim_init_file)"
	local editor_nvim_init_file="$(editor_nvim_init_file)"
	local python_command="$(python_command)"
	local tree_key="$(tree_key)"
	local tree_focus_key="$(tree_focus_key)"
	local tree_position="$(tree_position)"
	local tree_width="$(tree_width)"
	local editor_position="$(editor_position)"
	local editor_size="$(editor_size)"
	local open_focus="$(open_focus)"
	local refresh_interval="$(refresh_interval)"
	local refresh_interval_inactive_pane="$(refresh_interval_inactive_pane)"
	local refresh_interval_inactive_window="$(refresh_interval_inactive_window)"
	local tree_client="$(tree_client)"
	local enable_debug_pane="$(enable_debug_pane)"

	set_tmux_option "${VAR_KEY_PREFIX}-${tree_key}" "${nvim_command},${tree_nvim_init_file},${editor_nvim_init_file},${python_command},${tree_position},${tree_width},${editor_position},${editor_size},${open_focus},${refresh_interval},${refresh_interval_inactive_pane},${refresh_interval_inactive_window},${enable_debug_pane},,${tree_client}"
	set_tmux_option "${VAR_KEY_PREFIX}-${tree_focus_key}" "${nvim_command},${tree_nvim_init_file},${editor_nvim_init_file},${python_command},${tree_position},${tree_width},${editor_position},${editor_size},${open_focus},${refresh_interval},${refresh_interval_inactive_pane},${refresh_interval_inactive_window},${enable_debug_pane},focus,${tree_client}"
}

set_key_bindings() {
	local stored_key_vars="$(stored_key_vars)"
	local key
	for option in $stored_key_vars; do
		key="$(get_key_from_option_name "$option")"
		value="$(get_value_from_option_name "$option")"
		tmux bind-key "$key" run-shell "$SCRIPTS_DIR/toggle.sh '$value' '#{pane_id}'"
	done
}

pathadd() {
	if [ -d "$1" ] && [[ ":$PATH:" != *":$1:"* ]]; then
		NEW_PATH="${PATH:+"$PATH:"}$1"
		tmux set-environment -g PATH "$NEW_PATH"
	fi
}

# Keep the sidebar a full-height column at the window's left or right edge,
# at its configured width, after splits, layout changes and panes closing
# (scripts/anchor_sidebar.sh). Fixed hook indexes, so reloading the config
# replaces these instead of appending copies.
set_anchor_hooks() {
	local hook
	for hook in after-split-window after-select-layout after-kill-pane; do
		tmux set-hook -g "${hook}[73]" "run-shell -b '$SCRIPTS_DIR/anchor_sidebar.sh #{window_id}'"
	done
	# #{window_id} there is the current window, not the exited pane's
	tmux set-hook -g "pane-exited[73]" "run-shell -b '$SCRIPTS_DIR/anchor_sidebar.sh #{hook_window}'"
}

# @treemux-persistent on: a sidebar in every window (scripts/persistent.sh).
# New windows and sessions get one; a closing pane may leave a sidebar with
# nothing to follow, or a window holding only sidebars. after-kill-pane
# names no window (its #{window_id} is the current one), so it syncs them
# all. Index 74, after the anchor hooks. A new server starts with the
# sidebars on.
set_persistent_hooks() {
	local hook window persistent
	persistent="$(get_tmux_option "@treemux-persistent" "off")"
	for hook in after-new-window after-new-session after-kill-pane pane-exited; do
		case "$hook" in
			pane-exited) window="#{hook_window}" ;;
			after-kill-pane) window="" ;;
			*) window="#{window_id}" ;;
		esac
		if [ "$persistent" = on ]; then
			tmux set-hook -g "${hook}[74]" "run-shell -b '$SCRIPTS_DIR/persistent.sh sync $window'"
		else
			tmux set-hook -gu "${hook}[74]"
		fi
	done
	if [ "$persistent" = on ]; then
		"$SCRIPTS_DIR/persistent.sh" start </dev/null &>/dev/null &
	fi
}

main() {
	# Once here rather than on every toggle (toggle.sh is on the key path)
	"$SCRIPTS_DIR/check_tmux_version.sh" "$SUPPORTED_TMUX_VERSION" || return
	set_default_key_binding_options
	set_key_bindings
	set_anchor_hooks
	set_persistent_hooks
	pathadd "$SCRIPTS_DIR/bin"
}
main
