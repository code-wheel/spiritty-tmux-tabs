# tmux-sessiontabs

**Every session, one glance, one click.** A tmux plugin that renders all
your sessions as a Chrome-style tab strip on its own status line — the
session you're in highlighted, every other one a click away.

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
- **Agent state on the tabs** (optional, on by default) — if
  [runwatch](https://github.com/YOURUSER/runwatch) (formerly
  tmux-aquarium) is running, every tab with agents carries the worst
  state in that session: `◐` working, `❓` an agent needs you, `🔄`
  spinning without progress, `✖` error (red), `✔` answered (green until
  you visit). You see that *another* session needs you without leaving
  this one. Glyphs follow the shared `@runwatch_glyph_*` options, so tabs,
  segment, and window titles always agree. The old `@aquarium_glyph_*`
  names still work when the new ones are unset. Costs a cached file read;
  prints nothing if runwatch isn't installed.

## Install

Requires [TPM](https://github.com/tmux-plugins/tpm) and tmux ≥ 3.2
(clickable tabs need ≥ 3.4; older tmux still renders the strip).

```tmux
set -g @plugin 'YOURUSER/tmux-sessiontabs'
```

Press `prefix + I`. The tab strip appears on status line 1; the plugin
raises `status` to 2 if needed (an explicit `status off` is respected).

> **Control-mode clients** (iTerm2's `tmux -CC` integration, rootshell,
> and other apps with a "tmux mode") never render tmux's status bar —
> they draw their own native frame from tmux's window list, so the tab
> strip only appears in regular terminal clients. Attach with a plain
> `tmux attach` from those apps to get the strip. Pairing with
> runwatch's `@runwatch_titles label` puts agent state and task
> labels into *window names*, which control-mode apps do display in
> their native tabs.

## Options

Defaults shown:

```tmux
set -g @sessiontabs_line '1'                # which status-format line (1-4)
set -g @sessiontabs_style 'dim'             # inactive tabs; any tmux style,
                                            # commas fine: 'bg=#3b4252,fg=#81a1c1'
set -g @sessiontabs_current_style 'reverse' # this client's session
set -g @sessiontabs_runwatch 'on'           # agent-state glyphs from runwatch
                                            # (old name @sessiontabs_aquarium
                                            # works when this one is unset)
set -g @sessiontabs_click 'on'              # click a tab to switch (tmux >= 3.4)
set -g @sessiontabs_separators 'flat'       # 'powerline': angled tab edges —
                                            # needs a Nerd/Powerline font and
                                            # explicit bg= in both tab styles
set -g @sessiontabs_spark '0'               # activity-sparkline ticks on each
                                            # tab (session's agents max-merged;
                                            # '0' disables)
set -g @sessiontabs_info 'on'               # right-click a tab: menu of its
                                            # agents with state + reason (the
                                            # closest tmux gets to a tooltip);
                                            # pick one to jump to it
set -g @sessiontabs_first ''                # pin this session's tab to the
                                            # front regardless of name order —
                                            # e.g. runwatch's 'dashboard'
                                            # session as a table of contents
set -g @sessiontabs_exclude ''              # hide this session's tab entirely
                                            # — e.g. runwatch's viewer
                                            # session, which must never be
                                            # entered from inside itself
```

The defaults (`dim` / `reverse`) follow whatever status bar theme you
already have; set explicit colors for a stronger tab look.

## Clicking

The plugin binds `MouseDown1Status` with a guard: clicks on the window
list, `status-left`, and `status-right` keep tmux's default behavior;
only clicks landing on a session tab switch sessions. Set
`@sessiontabs_click off` if you manage that binding yourself.

## Pairs well with

- [runwatch](https://github.com/YOURUSER/runwatch) (formerly
  tmux-aquarium) — the tab glyphs come from its cache
  (`~/.cache/runwatch/`, or the old `~/.cache/tmux-aquarium/` if runwatch
  hasn't moved it yet), refreshed on its watch interval and hidden
  automatically when the watcher goes stale.
- [tmux-tips](https://github.com/YOURUSER/tmux-tips) — this repo ships a
  `tips.txt` so the tab-strip hotkeys can appear in your tips rotation.

## Development

```sh
tests/run.sh    # stub caches, throwaway tmux servers
```

## License

[MIT](LICENSE)
