# emojis.nvim — Binding Cheatsheet

Every keymap, user command, and autocommand `emojis.nvim` defines. Kept in
sync with `lua/emojis/bindings/`.

The mappings bind onto the public API (`require("emojis").<fn>`; `<leader>el`
calls the internal `actions.list`) — there is no `<Plug>` indirection. which-key (if installed) only labels the
`<leader>e` prefix as a group; it does not register the individual keys.

## Preset Keymaps

Only active when `keymaps.preset = true` is set (default `false`).

| lhs | mode | action | desc |
| --- | --- | --- | --- |
| `<C-e>` | n, i | `emojis.insert` | Insert picker at cursor (telescope/fzf-lua if available, else the `ui.kit` chooser or vim.ui.select) |
| `<leader>ee` | n | `emojis.overlay` | Quick-insert overlay (frecency-ordered grid) |
| `<leader>et` | n, x | `emojis.toggle` | Toggle emoji checkbox (cursor line, visual range, or the next `N` lines with a count) |
| `<leader>ec` | n | `emojis.count` | Count emojis in buffer |
| `<leader>el` | n | `actions.list` | List emojis in buffer -> quickfix |

**`<leader>et` takes a count**, and it widens the *scope* rather than
repeating the toggle: `3<leader>et` ticks the cursor line and the two below
it, not the cursor line three times (which would be a no-op for every even
count). This has always been the behaviour — it was documented only in a code
comment, which is what the count audit flagged.

## Overlay float

Buffer-local, only inside the window of `:Emojis overlay` (normal mode).

| lhs | layout | action |
| --- | --- | --- |
| `h` `j` `k` `l`, arrows | `grid`, `grid_keys` | Move the selection |
| `<CR>` | all | Insert the selected glyph |
| `<Esc>`, `q` | all | Close without inserting |
| `/` | `grid`, `grid_keys` | Filter the grid |
| `a s d f g h j k l ; q w e r t y u i o p z x c v b n m , .` | `grid_keys` | Insert the cell's glyph; a cell hotkey wins over the movement keys and `q` |

The `list` layout is the `ui.kit` chooser; it moves with `j`/`k` and the arrows.

## User Commands

Always defined, regardless of `keymaps.preset`. Built via
`lib.nvim.bindings.usercmd.composer` (`lua/emojis/commands.lua`) — a required
dependency of the command layer, unlike the soft `lib.nvim.notify`/`map`
helpers in `util/lib.lua`.

| name | args | range | desc |
| --- | --- | --- | --- |
| `:Emojis[!]` | `[action] [scope\|count\|mode\|set\|sub]` | yes | clear / replace / unreplace / wrap / list / count / insert / overlay / toggle / first / next an emoji scope, or a Unicode name/search/table/digraphs lookup (see `doc/emojis.txt`) |

`:Emojis next [count]` jumps that many emoji forward, wrapping past the last
one. It is a positional, not a command count: `:3Emojis next` would be an
address (line 3), which is not what "three emoji onward" means. `count` must
be a positive integer — a non-positive one is rejected (reported, cursor
unmoved) rather than silently treated as one step — and is capped at 1000,
reported when the cap applies, so a mistyped huge count cannot spin the
editor unresponsive.

**The `!` variant** means "the alternate form of this action". The three it
applies to are disjoint, so one bang carries them without ambiguity:

- `:Emojis! toggle` steps the checkbox **backward**. `checkbox.toggle` always
  took a direction, but only the Lua API could reach the backward one.
- `:Emojis! <action> cwd` forces `--no-ignore` for that call, without
  changing `search.no_ignore`. Reaching ignored files used to mean editing
  the config and reloading, for what is usually a one-off question.
- `:Emojis! unicode search <query>` inserts the picked character at the
  cursor instead of just reporting it.

Tab completion: first argument completes `clear count first insert list next
overlay replace toggle unicode unreplace wrap` (alphabetical, one composer
route per action), second argument completes `word line visual % cwd`
(nothing for `insert`/`first`; `next` takes a count); for `overlay` it instead completes
`grid grid_keys list`, for `toggle` the configured `config.checkbox.sets`
names, and for `unicode` it completes `name search table digraphs`.

## Autocommands

`setup()` registers none: emojis.nvim is deliberately free of autocmd-driven
behaviour (e.g. no auto-clear on save), and `lua/emojis/bindings/autocmds.lua`
exists only for structural symmetry with usrcmds/keymaps.

A picker opened from insert mode needs a temporary one to get back there
(`lua/emojis/core/insert.lua`):

| Event | Group | Purpose |
|---|---|---|
| `ModeChanged` `t:*` (once) | `emojis_insert_mode` | Go back to insert mode after a terminal picker |
| `WinEnter` | `emojis_insert_return` | Go back to insert mode once the window is entered again, for a menu that does not report a cancel |
