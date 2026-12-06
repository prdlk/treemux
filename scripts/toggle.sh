#!/usr/bin/env bash

CURRENT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

source "$CURRENT_DIR/helpers.sh"
source "$CURRENT_DIR/variables.sh"

# script global vars
ARGS="$1"               # example args format: "nvim,,,python3,right,20,0.5,2,5,0,focus"
PANE_ID="$2"
# Fields, comma separated: nvim command ("nvim" or "NVIM_APPNAME=nvim-treemux
# nvim"), tree init file, editor init file, python (unused), position
# ("right"), size ("20"), editor position ("top"), editor size ("70%"), open
# focus ("editor"), refresh intervals focused / inactive pane / inactive
# window ("0.5", "2", "5"), debug pane ("0"), focus ("focus"), tree client
# ("nvim-tree" or "neo-tree"). One `read`, no subshell per field: toggling
# is on the key path.
IFS=, read -r NVIM_COMMAND TREE_NVIM_INIT_FILE EDITOR_NVIM_INIT_FILE _ POSITION SIZE \
	EDITOR_POSITION EDITOR_SIZE OPEN_FOCUS REFRESH_INTERVAL REFRESH_INTERVAL_INACTIVE_PANE \
	REFRESH_INTERVAL_INACTIVE_WINDOW ENABLE_DEBUG_PANE FOCUS TREE_CLIENT _ <<<"$ARGS"

# If you add arguments, make sure you change from kill_sidebar() as well.

# Everything the toggle decides on, from one tmux process: the pane's and
# window's widths and the pane's directory, the persistent switch, this
# pane's sidebar registration and, if it is a sidebar itself, its main pane,
# then the window's panes, each with its @treemux-nvim-addr (set on a
# sidebar in the same command list that splits it, so a sidebar has one from
# the start). An unset option prints no line, so each of those two is closed
# by a "." line, as is the pane list.
{
	read -r PANE_WIDTH WINDOW_WIDTH PANE_CURRENT_PATH
	read -r PERSISTENT
	REGISTRATION=""
	while IFS= read -r line && [[ $line != . ]]; do REGISTRATION="$line"; done
	MAIN_PANE_OF_SIDEBAR=""
	while IFS= read -r line && [[ $line != . ]]; do MAIN_PANE_OF_SIDEBAR="$line"; done
	WINDOW_PANES=" "
	WINDOW_SIDEBAR=""
	while read -r id addr && [[ $id != . ]]; do
		WINDOW_PANES+="$id "
		[[ -n $addr && -z $WINDOW_SIDEBAR ]] && WINDOW_SIDEBAR="$id"
	done
} < <(tmux display -p -t "$PANE_ID" '#{pane_width} #{window_width} #{pane_current_path}' \; \
	display -p '#{@treemux-persistent}' \; \
	show -gqv "${REGISTERED_PANE_PREFIX}-${PANE_ID}" \; display -p . \; \
	show -gqv "${REGISTERED_SIDEBAR_PREFIX}-${PANE_ID}" \; display -p . \; \
	list-panes -t "$PANE_ID" -F '#{pane_id} #{@treemux-nvim-addr}' \; display -p .)

# Root dir is either the current dir or git root dir.
get_nvimtree_root_dir() {
	if command -v \git &> /dev/null
	then
		git_root_dir="$(\git -C "$PANE_CURRENT_PATH" rev-parse --show-toplevel 2>/dev/null)"
		if [ -z "$git_root_dir" ]
		then
			echo "$PANE_CURRENT_PATH"
		else
			echo "$git_root_dir"
		fi
	else
		echo "$PANE_CURRENT_PATH"
	fi
}

# Per-root width memory (directory_widths.txt), unless it is /dev/null
width_memory_enabled() {
	! [[ $SIDEBAR_DIR/directory_widths.txt -ef /dev/null ]]
}

sidebar_registration() {
	echo "$REGISTRATION"
}

sidebar_pane_id() {
	echo "${REGISTRATION%%,*}"
}

register_sidebar() {
	local sidebar_id="$1"
	tmux set-option -gq "${REGISTERED_SIDEBAR_PREFIX}-${sidebar_id}" "$PANE_ID" \; \
		set-option -gq "${REGISTERED_PANE_PREFIX}-${PANE_ID}" "${sidebar_id},${ARGS}"
}

registration_not_for_the_same_command() {
	local registered_args="${REGISTRATION#*,}"
	[[ $ARGS != $registered_args ]]
}

sidebar_exists() {
	[[ $WINDOW_PANES == *" ${REGISTRATION%%,*} "* ]]
}

has_sidebar() {
	[ -n "$REGISTRATION" ] && sidebar_exists
}

# $1: the sidebar to close, by default this pane's own
kill_sidebar() {
	local sidebar_pane_id="${1:-${REGISTRATION%%,*}}"
	if width_memory_enabled; then
		# get data before killing the sidebar
		local sidebar_width
		sidebar_width="$(tmux display -p -t "$sidebar_pane_id" '#{pane_width}')"
		$CURRENT_DIR/save_sidebar_width.sh "$(get_nvimtree_root_dir)" "$sidebar_width"
	fi

	# kill the sidebar. It is a full-height column at the window's left or
	# right edge (split_sidebar_left/right): tmux hands its space to the
	# neighbouring column, which need not hold the current pane, so nothing
	# is resized here.
	tmux kill-pane -t "$sidebar_pane_id"
}

sidebar_left() {
	[[ $POSITION =~ "left" ]]
}

no_focus() {
	if [[ $FOCUS =~ (^focus) ]]; then
		return 1
	else
		return 0
	fi
}

size_defined() {
	[ -n $SIZE ]
}

desired_sidebar_size() {
	local half_pane="$((PANE_WIDTH / 2))" stored="" size="$SIZE"
	# a percentage ("12.5%") is of the window's width
	width_in_columns "$size" "$WINDOW_WIDTH"
	size="$REPLY"
	if width_memory_enabled; then
		stored="$(width_from_sidebar_file "$NVIMTREE_ROOT_DIR" 2>/dev/null)"
	fi
	if [ -n "$stored" ]; then
		# use stored sidebar width for the directory
		echo "$stored"
	elif size_defined && [ $size -lt $half_pane ]; then
		echo "$size"
	else
		echo "$half_pane"
	fi
}

split_sidebar_left() {
	local sidebar_size=$(desired_sidebar_size)

	# A socket path that does not exist yet (what `mktemp -u` gave, without
	# starting a process)
	nvim_addr="${TMPDIR:-/tmp}/kiyoon-tmux-treemux-$PANE_ID.$RANDOM$RANDOM"

    common_args="'+let g:nvim_tree_remote_tmux_pane=\"$PANE_ID\"' \
			'+let g:nvim_tree_remote_tmux_split_position=\"$EDITOR_POSITION\"' \
			'+let g:nvim_tree_remote_tmux_split_size=\"$EDITOR_SIZE\"' \
			'+let g:nvim_tree_remote_tmux_focus=\"$OPEN_FOCUS\"' \
			'+let g:nvim_tree_remote_tmux_editor_init_file=\"$EDITOR_NVIM_INIT_FILE\"' \
			'+let g:nvim_tree_remote_treemux_path=\"$CURRENT_DIR/..\"' \
            "

    if [[ -n "$TREE_NVIM_INIT_FILE" ]]
    then
        common_args="$common_args -u '$TREE_NVIM_INIT_FILE' "
    fi

    if [[ "$TREE_CLIENT" == "nvim-tree" ]]
    then
        common_args="$common_args '+lua require(\"nvim-tree.api\").tree.open({current_window = true})'"
    elif [[ "$TREE_CLIENT" == "neo-tree" ]]
    then
        # HACK: using `:Neotree current` command makes the tree incompletely initialized.
        # So we open on the side and close the default empty window instead.
        common_args="$common_args +Neotree '+lua vim.api.nvim_win_close(1000, false)'"
    else
        echo "Unknown TREE_CLIENT: $TREE_CLIENT"
        exit 1
    fi

    # -bf: a full-height column at the window's left edge, whatever panes sit
    # left of the current one (anchor_sidebar.sh keeps it there)
    # (@treemux-nvim-addr in the same command list: see split_sidebar_right)
    local sidebar_id="$(tmux split-window -h -b -f -t "$PANE_ID" -l "$sidebar_size" -c "$NVIMTREE_ROOT_DIR" -P -F "#{pane_id}" \
        "$NVIM_COMMAND '$NVIMTREE_ROOT_DIR' --listen '$nvim_addr' ${common_args}" \; \
        set-option -p @treemux-nvim-addr "$nvim_addr")"

	if [[ $ENABLE_DEBUG_PANE -eq 0 ]]
	then
		"$CURRENT_DIR/tree/watch_and_update.sh" "$PANE_ID" "$sidebar_id" "$NVIMTREE_ROOT_DIR" "$nvim_addr" "$REFRESH_INTERVAL" "$REFRESH_INTERVAL_INACTIVE_PANE" "$REFRESH_INTERVAL_INACTIVE_WINDOW" &>/dev/null &
	else
		local sidebar_id2="$(tmux split-window -h -l "$sidebar_size" -c "$NVIMTREE_ROOT_DIR" -P -F "#{pane_id}" \
			"'$CURRENT_DIR/tree/watch_and_update.sh' '$PANE_ID' '$sidebar_id' \
			'$NVIMTREE_ROOT_DIR' '$nvim_addr' "$REFRESH_INTERVAL" "$REFRESH_INTERVAL_INACTIVE_PANE" "$REFRESH_INTERVAL_INACTIVE_WINDOW"; \
			sleep 100")"
	fi
	echo "$sidebar_id"
}

split_sidebar_right() {
	local sidebar_size=$(desired_sidebar_size)

	# A socket path that does not exist yet (what `mktemp -u` gave, without
	# starting a process)
	nvim_addr="${TMPDIR:-/tmp}/kiyoon-tmux-treemux-$PANE_ID.$RANDOM$RANDOM"

    common_args="'+let g:nvim_tree_remote_tmux_pane=\"$PANE_ID\"' \
			'+let g:nvim_tree_remote_tmux_split_position=\"$EDITOR_POSITION\"' \
			'+let g:nvim_tree_remote_tmux_split_size=\"$EDITOR_SIZE\"' \
			'+let g:nvim_tree_remote_tmux_focus=\"$OPEN_FOCUS\"' \
			'+let g:nvim_tree_remote_tmux_editor_init_file=\"$EDITOR_NVIM_INIT_FILE\"' \
			'+let g:nvim_tree_remote_treemux_path=\"$CURRENT_DIR/..\"' \
            "
    if [[ "$TREE_CLIENT" == "nvim-tree" ]]
    then
        common_args="$common_args '+lua require('nvim-tree.api').tree.open({current_window = true})'"
    elif [[ "$TREE_CLIENT" == "neo-tree" ]]
    then
        # HACK: using `:Neotree current` command makes the tree incompletely initialized.
        # So we open on the side and close the default empty window instead.
        common_args="$common_args +Neotree '+lua vim.api.nvim_win_close(1000, false)'"
    else
        echo "Unknown TREE_CLIENT: $TREE_CLIENT"
        exit 1
    fi

    # -f: a full-height column at the window's right edge, whatever panes sit
    # right of the current one (anchor_sidebar.sh keeps it there)
    # @treemux-nvim-addr, set by the tree's nvim once it runs, is set in the
    # same command list: before the split's focus change runs tmux hooks that
    # check for a sidebar (tmux.conf's even-out would spread it like any pane)
    local sidebar_id="$(tmux split-window -h -f -t "$PANE_ID" -l "$sidebar_size" -c "$NVIMTREE_ROOT_DIR" -P -F "#{pane_id}" \
        "$NVIM_COMMAND '$NVIMTREE_ROOT_DIR' --listen '$nvim_addr' ${common_args}" \; \
        set-option -p @treemux-nvim-addr "$nvim_addr")"

	if [[ $ENABLE_DEBUG_PANE -eq 0 ]]
	then
		"$CURRENT_DIR/tree/watch_and_update.sh" "$PANE_ID" "$sidebar_id" "$NVIMTREE_ROOT_DIR" "$nvim_addr" "$REFRESH_INTERVAL" "$REFRESH_INTERVAL_INACTIVE_PANE" "$REFRESH_INTERVAL_INACTIVE_WINDOW" &> /dev/null &
	else
		local sidebar_id2="$(tmux new-window -c "$NVIMTREE_ROOT_DIR" -P -F "#{pane_id}" \
			"'$CURRENT_DIR/tree/watch_and_update.sh' '$PANE_ID' '$sidebar_id' \
			'$NVIMTREE_ROOT_DIR' '$nvim_addr' "$REFRESH_INTERVAL" "$REFRESH_INTERVAL_INACTIVE_PANE" "$REFRESH_INTERVAL_INACTIVE_WINDOW"; \
			sleep 100 \
			")"
		tmux join-pane -hb -l "$sidebar_size" -t "$PANE_ID" -s "$sidebar_id2"
	fi
	echo "$sidebar_id"
}

# The sidebar's full-height split takes its columns from every column of the
# window in proportion. A pane marked with the pane option
# @treemux-keep-width gets its width back afterwards, so
# the columns come out of the others. Closing needs nothing: tmux hands the
# sidebar's columns to its neighbouring column.
kept_widths() {
	tmux list-panes -t "$PANE_ID" -F '#{pane_id} #{pane_width} #{@treemux-keep-width}' | awk '$3 == 1 { print $1, $2 }'
}

restore_widths() {
	local id width
	while read -r id width; do
		[ -n "$id" ] && tmux resize-pane -t "$id" -x "$width"
	done <<<"$1"
}

create_sidebar() {
	local position="$1" # left / right
	local kept="$(kept_widths)"
	local sidebar_id="$(split_sidebar_${position})"
	restore_widths "$kept"
	register_sidebar "$sidebar_id"
	# explicit target: the persistent sidebar opens in windows that are not
	# the current one
	if no_focus; then
		tmux select-pane -t "$PANE_ID"
	fi
}

current_pane_is_sidebar() {
	[ -n "$MAIN_PANE_OF_SIDEBAR" ]
}

# The pane the sidebar was opened for is still in this window.
main_pane_in_window() {
	[[ $WINDOW_PANES == *" $MAIN_PANE_OF_SIDEBAR "* ]]
}

current_pane_too_narrow() {
	[ $PANE_WIDTH -lt $MINIMUM_WIDTH_FOR_SIDEBAR ]
}

execute_command_from_main_pane() {
	# execute the same command as if from the "main" pane
	$CURRENT_DIR/toggle.sh "$ARGS" "$MAIN_PANE_OF_SIDEBAR"
}

exit_if_pane_too_narrow() {
	if current_pane_too_narrow; then
		display_message "Pane too narrow for the sidebar"
		exit
	fi
}

# A window has at most one sidebar, a full-height column at its edge,
# whichever pane it was opened for. Toggling from another pane of the window
# (or from a sidebar whose pane is gone) closes that one rather than opening
# a second beside it.
toggle_sidebar() {
	if has_sidebar; then
		kill_sidebar
		# if using different sidebar command automatically open a new sidebar
		# if registration_not_for_the_same_command; then
		# 	create_sidebar
		# fi
	elif [ -n "$WINDOW_SIDEBAR" ]; then
		kill_sidebar "$WINDOW_SIDEBAR"
	else
		exit_if_pane_too_narrow
		NVIMTREE_ROOT_DIR="$(get_nvimtree_root_dir)"

		if sidebar_left; then
			create_sidebar "left"
		else
			create_sidebar "right"
		fi
	fi
}

# The tmux version is checked once, when sidebar.tmux binds the keys.
main() {
	# persistent.sh opens single sidebars through here (TREEMUX_DIRECT)
	if [[ "${PERSISTENT:-off}" == on && -z "$TREEMUX_DIRECT" ]]; then
		exec "$CURRENT_DIR/persistent.sh" toggle "$ARGS" "$PANE_ID"
	elif current_pane_is_sidebar && main_pane_in_window; then
		execute_command_from_main_pane
	else
		toggle_sidebar
	fi
}
main
