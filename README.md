# deskblock tabs for tmux

**Every session, one glance, one click.** A tmux plugin that renders all
your sessions as a Chrome-style tab strip on its own status line — the
session you're in highlighted, every other one a click away.

*Part of [deskblock](https://deskblock.com): see at a glance what needs you, on Windows and in tmux. Its sibling,
[deskblock tips](https://github.com/code-wheel/deskblock-tmux-tips), teaches your bindings from the status bar. It was
called tmux-sessiontabs; its options keep their `@sessiontabs_` names, so a setup made for it goes on working.*

```
line 0:   [3] 1:api* 2:worker          ← windows of the current session
line 1:    api   experiments ❓  blog   ← every session; click to switch
```

- **Native and free.** The strip is a pure tmux format string (`#{S:}`
  loop) — no polling, no background process. Clicks use tmux's
  user-defined status ranges.
- **Per-client highlight.** Each attached client sees *its own* session
  highlighted — two terminals attached to different sessions each get the
  right tab lit.
- **Agent state on the tabs** (optional, on by default). Each tab with
  agents shows the worst state in that session: `✖` failed (red), `❓`
  needs you, `✔` done (green until you visit), `◐` working. You see that
  *another* session needs you without leaving this one. The states come
  from pane marks (below), written by anything that knows: deskblock's
  hook, or a screen watcher. Nothing else needs to be installed. With no
  marks set, the tabs just show names.

## Pane marks

Any tool can tell the tabs about an agent by setting these options on
the agent's own pane (`tmux set -p -t <pane> @agent_state working`):

| Pane option | Value |
|---|---|
| `@agent_state` | `working`, `needs-input`, `done`, `failed` or `idle` |
| `@agent_since` | since when, in seconds since 1970 |
| `@agent_name` | which agent: `claude-code`, `codex`, `gemini`, `copilot`... |
| `@agent_by` | who wrote it: `deskblock` (a hook) or a screen watcher's name |
| `@agent_label` | optional: a short description, when the writer has one |

A writer clears them when its agent ends. The plugin reads them with
one `list-panes -a` each status refresh and never writes them.

- **Tab glyph:** the worst state across the session's panes. Order:
  failed, needs-input, done, working. `idle` shows nothing.
- **Green done:** the plugin notes when a client last entered each
  session (`@sessiontabs_visited`, set by its own hooks). A done tab is
  green when some pane became done after that time. A session you are
  looking at counts as visited.
- **Right-click a tab:** one row per agent with its window, label, state,
  how long, and agent name. Pick a row to jump to that pane.

## Install

Requires [TPM](https://github.com/tmux-plugins/tpm) and tmux ≥ 3.2
(clickable tabs need ≥ 3.4; older tmux still renders the strip).

```tmux
set -g @plugin 'code-wheel/deskblock-tmux-tabs'
```

Press `prefix + I`. The tab strip appears on status line 1; the plugin
raises `status` to 2 if needed (an explicit `status off` is respected).

> **Control-mode clients** (iTerm2's `tmux -CC` integration, rootshell,
> and other apps with a "tmux mode") never render tmux's status bar —
> they draw their own native frame from tmux's window list, so the tab
> strip only appears in regular terminal clients. Attach with a plain
> `tmux attach` from those apps to get the strip.

## Options

Defaults shown:

```tmux
set -g @sessiontabs_line '1'                # which status-format line (1-4)
set -g @sessiontabs_style 'dim'             # inactive tabs; any tmux style,
                                            # commas fine: 'bg=#3b4252,fg=#81a1c1'
set -g @sessiontabs_current_style 'reverse' # this client's session
set -g @sessiontabs_agents 'on'             # agent-state glyphs from pane marks
set -g @sessiontabs_click 'on'              # click a tab to switch (tmux >= 3.4)
set -g @sessiontabs_separators 'flat'       # 'powerline': angled tab edges —
                                            # needs a Nerd/Powerline font and
                                            # explicit bg= in both tab styles
set -g @sessiontabs_info 'on'               # right-click a tab: menu of its
                                            # agents (the closest tmux gets
                                            # to a tooltip); pick one to jump
set -g @sessiontabs_first ''                # pin this session's tab to the
                                            # front regardless of name order,
                                            # e.g. a dashboard session
set -g @sessiontabs_exclude ''              # hide this session's tab entirely,
                                            # e.g. a viewer session that must
                                            # never be entered from inside itself
```

Glyphs, one option per state. A space-separated list animates, one frame
per `@sessiontabs_frame_seconds` (default: `status-interval`); working
animates only while its window shows fresh output:

```tmux
set -g @sessiontabs_glyph_failed '✖'
set -g @sessiontabs_glyph_needs_input '❓'
set -g @sessiontabs_glyph_done '✔'
set -g @sessiontabs_glyph_working '◐ ◓ ◑ ◒'
```

The defaults (`dim` / `reverse`) follow whatever status bar theme you
already have; set explicit colors for a stronger tab look.

## Clicking

The plugin binds `MouseDown1Status` with a guard: clicks on the window
list, `status-left`, and `status-right` keep tmux's default behavior;
only clicks landing on a session tab switch sessions. Set
`@sessiontabs_click off` if you manage that binding yourself.

## Pairs well with

- [tmux-tips](https://github.com/YOURUSER/tmux-tips) — this repo ships a
  `tips.txt` so the tab-strip hotkeys can appear in your tips rotation.

## Development

```sh
tests/run.sh    # throwaway tmux server, pane marks set by hand
```

## License

[MIT](LICENSE)
