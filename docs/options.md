## Options

Customise `treemux` by placing options in `.tmux.conf` and reloading Tmux
environment.

> What if I want to use `neo-tree` instead of `nvim-tree`? (default: nvim-tree)

    set -g @treemux-tree-client 'neo-tree'

> Can I change the refresh rate? (default: 0.5, 2, 5)

    set -g @treemux-refresh-interval 0.1			# the focus is on the main pane or the side Nvim-Tree.
    set -g @treemux-refresh-interval-inactive-pane 1		# the focus is not on the pane but you're still in the same window.
    set -g @treemux-refresh-interval-inactive-window 3		# you left the window.

> Can I have the sidebar on the right? (supports left/right)

    set -g @treemux-tree-position 'right'

> Can I have the editor on the bottom? (supports top/bottom/left/right)

    set -g @treemux-editor-position 'bottom'

> I don't like the default 'prefix + Tab' key binding. Can I change it to be
'prefix + e'?

    set -g @treemux-tree 'e'

> How can I change the default 'prefix + Backspace' to be 'prefix + w'?

    set -g @treemux-tree-focus 'w'

> The default sidebar width is 40 columns. I want the sidebar to be wider by
default!

    set -g @treemux-tree-width 60

A percentage is of the window's width, with up to two decimals:

    set -g @treemux-tree-width '12.5%'

> The default editor size is 70%. I want the nvim editor pane to be wider by
default!

    set -g @treemux-editor-size '80%'

> When I open a file from the tree, the focus moves to the editor. I want to 
stay in the tree!

    set -g @treemux-open-focus 'tree'

> Specify Neovim path or set NVIM_APPNAME environment variable to separate the environment from the main nvim config (default: `nvim`)

    set -g @treemux-nvim-command '/path/to/nvim'  
    set -g @treemux-nvim-command 'NVIM_APPNAME=nvim-treemux nvim'

> Specify Python path with `pynvim` installed (default: `/usr/bin/python3`)

    set -g @treemux-python-command '/path/to/python3'

> Dev debug mode which will open another pane for debugging.

    set -g @treemux-enable-debug-pane 1

> I want the sidebar in every window, like a global sidebar. (default: off)

    set -g @treemux-persistent 'on'

While it is on (from server start), every window of every session gets a
sidebar following its active pane, and new windows and sessions get one too.
The sidebar keys turn it off, or back on, in every window. A sidebar is
closed when it is the last pane in its window (besides workmux's sidebar), so
the window closes with its last real pane.

> Some windows should not get the persistent sidebar (a tmux format; a window
for which it expands to something other than empty or `0` is skipped).

    set -g @treemux-persistent-skip '#{@my_popup_session}'

> Opening the sidebar shrinks every column of the window. Can one pane keep
its width? (a pane option)

    tmux set-option -p -t %3 @treemux-keep-width 1

The marked pane gets its width back right after the sidebar opens, so the
sidebar's columns come from the other panes. Closing the sidebar already
leaves it alone (the columns go to the sidebar's neighbouring column).
