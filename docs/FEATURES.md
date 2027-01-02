# Features

Everything `emojis.nvim` does, in one file — a single `:Emojis` command
plus a handful of internal areas (scopes, overlay, checkboxes), so a
theme split would only add navigation for its own sake. See
[`docs/FEATURES_FORMAT.md`](https://github.com/WKDSteve/docmap.nvim/blob/main/docs/FEATURES_FORMAT.md)
(in `docmap.nvim`) for the format this file follows.

## `:Emojis` — the single entry point

One command, `[action] [scope]`, dispatching to a shared `execute()`
function. Bare `:Emojis` is `:Emojis clear %` (remove every emoji in the
buffer). Actions: `clear`, `replace`, `unreplace`, `wrap`, `list`,
`count`, `insert`, `overlay`, `toggle`, `first`, `next`, `unicode`. Scopes: `%`
(buffer, default), `line`, `word`, `visual`, `cwd` (project-wide via
ripgrep). An explicit Vim range (`:'<,'>Emojis`, `:10,20Emojis`) overrides
the scope keyword, except `cwd`, which searches the project either way. Built via `lib.nvim.bindings.usercmd.composer` — one route per
action, forwarding to `emojis.commands`'s `execute()`.

- **Module:** `lua/emojis/commands.lua` (`M.execute`),
  `lua/emojis/bindings/usrcmds.lua`
- **Usercmds:** `:[range]Emojis [action] [scope]`
  ([BINDINGS.md](BINDINGS.md#user-commands))
- **Config:** `opts.default_scope` (default `"%"`), `opts.command`
  (default `"Emojis"`, renameable)

## Pure UTF-8 emoji detection

Emoji detection runs on a pure UTF-8 byte tokenizer, no external library
and no shell-out for the buffer/line/word/visual scopes. VS16 sequences
(e.g. `⚠️`) are correctly treated as **one** emoji, not two — a fixed bug
relative to the plugin this replaced, which counted them twice and turned
one glyph into two `replace` placeholders.

- **Module:** `lua/emojis/core/patterns.lua`
- **Config:** none

## Clear / replace / unreplace / wrap / list / count

`clear` removes emojis in scope, collapsing the surrounding double space
(`SPACE EMOJI SPACE` → one space, not two) on both
sides of a removed emoji or emoji run — a fixed bug relative to the old
behavior. `replace` swaps emojis for `:name:` placeholders; `unreplace`
reverses it. `wrap` surrounds emojis with a configurable marker without
removing them. `list` collects every emoji in scope into the quickfix
list; `count` reports how many there are.

- **Module:** `lua/emojis/core/ops.lua`, `lua/emojis/actions.lua`
- **Usercmds:** `:Emojis clear|replace|unreplace|wrap|list|count [scope]`
  ([commands.md](commands.md))
- **Config:** `opts.names` (codepoint → `:name:` map, derived from
  `opts.picks`), `opts.wrap.prefix`/`opts.wrap.suffix` (default `"[["`/
  `"]]"`)

## Change preview before clear/replace

`preview.enable = true` briefly highlights (default 150ms,
`preview.hl_group`, default `"IncSearch"`) the emojis about to be
affected before `clear`/`replace` actually mutates the buffer — a look-
before-you-leap step, off by default. The mutation is deferred (non-
blocking), so the buffer's current text is re-checked right before it
writes: an edit landing in the same range during the preview window (you
typing, an LSP formatter, another autocmd) makes the write skip itself and
report "buffer changed since the scan, skipped" instead of silently
overwriting it.

- **Module:** `lua/emojis/actions.lua`
- **Config:** `opts.preview.enable` (default `false`),
  `opts.preview.duration_ms` (default `150`), `opts.preview.hl_group`
  (default `"IncSearch"`)

## Project-wide `cwd` scope via ripgrep

`clear`/`replace`/`list`/`count` accept `cwd` as a scope, searching the
whole project asynchronously via ripgrep instead of just the open buffer.
`clear cwd`/`replace cwd` ask for confirmation once, before anything is
written (default: No) — `list cwd` first is the recommended dry run. Buffers
already open with unsaved changes are skipped, not overwritten, and
counted as "skipped" in the summary. A file that fails mid-batch (deleted,
made read-only, ... between the scan and the write) does not abort the
rest of the batch — it is reported on its own and counted as "failed" in
the summary, and every other file is still attempted. Extra arguments
after `cwd` pass through to ripgrep as `--glob` filters.

- **Tab:** true
- **Module:** `lua/emojis/search.lua`
- **Usercmds:** `:Emojis clear|replace|list|count cwd [glob...]`
  ([commands.md](commands.md))
- **Config:** `opts.search.cmd` (default `"rg"`),
  `opts.search.extra_args`, `opts.search.no_ignore` (default `false`,
  set `true` to also search gitignored files via `--no-ignore`)

### Why a confirmation gate, and why it defaults to cancel

`cwd` is the one scope that touches files outside the current buffer,
including files not currently open in the editor — an accidental
`:Emojis clear cwd` without the gate could silently rewrite the whole
project. Defaulting the confirmation dialog to "cancel" means a stray
`<CR>` doesn't accidentally confirm a project-wide rewrite; running
`list cwd` first to see the blast radius before ever reaching for
`clear cwd`/`replace cwd` is the documented, recommended order.

## Insert picker

`:Emojis insert` opens a fuzzy picker at the cursor over the full catalog
(450+ entries, `opts.picks`), inserting the chosen glyph. Engine
auto-detected (`picker.engine = "auto"`): the engine set in pickers.nvim
(snacks.nvim and its own list included), else telescope.nvim or fzf-lua if
installed, else the `select` fallback (ui.nvim's `ui.kit` chooser when it is
there, else `vim.ui.select`). They are opened through `lib.nvim.pick`;
with pickers.nvim installed the list has its extras as well (the hint at its
cheatsheet, which takes one row of the list on fzf-lua, and `<Esc>` twice to
leave fzf). Every insertion — from here and from the
overlay — is recorded for frecency-based overlay reordering.

The glyph goes to the place in the text where the menu was opened. That holds
when the text around it changes, another window is entered or a second menu is
opened before the pick. When the line is deleted or replaced by then, nothing is
inserted and a message names the glyph. A list of telescope or fzf-lua closes
before the glyph is inserted, so there the same message also comes when its
window shows another buffer or another window is current.

A menu opened from insert mode, `<C-o>` included, goes back to it: behind the
glyph after a pick, at the same place in the text after a cancel. When the line
is gone or you are somewhere else by then, a cancel leaves you in normal mode,
also when you come back later.

Known: on a line that holds nothing but its automatic indent, Neovim takes the
indent away when the menu opens, and the place with it. Only the line number is
left then. With a line added above meanwhile the glyph is refused, and with that
very line deleted and an empty one in its stead it goes there.

In a buffer that is not modifiable no menu opens, and a message says why.

### Bigger catalog, German search, usage order (2026-11-18)

The catalog (`lua/emojis/catalog.lua`) grew from 60 to 450+ glyphs, grouped
developer-first: status and signals, traffic-light circles and squares,
arrows (emoji and plain text such as `→ ⇒ ↳`), media/loop controls, time,
dev tools, docs, review hands, then faces, symbols, nature, food, places.
Each glyph carries English and German search terms, shown after a `·`, and,
not shown, its section's and the ASCII spelling of umlauts. telescope matches
all of them. fzf-lua matches the shown text only: `ampel` finds the two
traffic lights that show the word, not the coloured circles of that section,
and `gruen` is no more than these letters in this order, so type `grün`
(`"auto"` opens fzf-lua when pickers.nvim is set to it).
With `picker.frecency` (default on) the list is ordered by usage, and
uses from other commands count too: `toggle`/`add` (the state left in the
buffer), `unicode name` and `unicode search` (a look, half a use) and
`unicode search!` (an insertion). Glyphs used that way outside the catalog
join the list, ranked by their usage. With `picker.buffer_boost` (default
on) glyphs that already occur in the current buffer get a small bonus,
capped below one real use, so a file's own status marks come first.

- **Module:** `lua/emojis/picker.lua`
- **Usercmds:** `:Emojis insert`
- **Keymaps:** `<C-e>` (normal, insert — `keymaps.preset = true`)
- **Config:** `opts.picker.engine` (`"auto"`|`"telescope"`|`"fzf-lua"`|
  `"select"`, default `"auto"`), `opts.picker.frecency` (default `true`),
  `opts.picker.buffer_boost` (default `true`),
  `opts.picks` (`{ glyph, label, search terms? }`)

## Quick-insert overlay

`:Emojis overlay [grid|grid_keys|list]` opens a small float holding
~20 curated emojis (`opts.overlay.picks`, `opts.overlay.limit`), meant to
be opened and dismissed in a second or two — unlike `insert`, which
searches the full catalog. `grid` mode: `h`/`j`/`k`/`l`/arrows move,
`<CR>` inserts. `grid_keys`: same grid, plus a direct hotkey per cell —
one keypress inserts. The hotkeys, in cell order, are
`asdfghjkl;qwertyuiopzxcvbnm,.` (29 cells; a later cell has none). `list`: one
glyph per row with its shortcode via ui.nvim's `ui.kit` chooser. `<Esc>` closes
without inserting, `q` too in `grid` mode (in `grid_keys` `h`/`j`/`k`/`l` from 6
to 9 cells on and `q` from 11 cells on are cell hotkeys; move with the arrows).
The mode argument overrides `opts.overlay.mode` for that one invocation.

### Type-to-filter in the grid (2026-08-24)

`/` in either grid mode prompts for a filter and re-renders with only the
matching emojis; an empty query widens back to the full set. It matches the
shortcode, and the glyph itself, so pasting an emoji narrows to it. Closes
the flag/option audit's entry — the grid had no way to narrow at all, so
finding one glyph in a full grid meant scanning it by eye. (`list` mode, the
`ui.kit` chooser, has no filter of its own.)

A prompt behind `/` rather than a live input line: the grid is a
fixed-layout hotkey surface — in `grid_keys` the printable keys are
insert actions — so an input line would make it a different widget. `/` is
the obvious key for "narrow this" and is not a hotkey.

Filtering re-opens the float rather than patching the buffer in place: the
cell byte-spans and the per-cell hotkeys are both derived from the item list,
so rebuilding is the only way to keep all three in step. The unfiltered set
is kept in state, so a second filter widens from the original list instead of
compounding onto the first.

- **Module:** `lua/emojis/overlay/init.lua`
- **Usercmds:** `:Emojis overlay [grid|grid_keys|list]`
  ([commands.md](commands.md))
- **Keymaps:** `<leader>ee` (normal — `keymaps.preset = true`)
- **Config:** `opts.overlay.mode` (default `"grid"`),
  `opts.overlay.columns` (default `5`), `opts.overlay.limit` (default
  `20`), `opts.overlay.title`, `opts.overlay.theme` (any `ui.kit`
  theme arg), `opts.overlay.picks` (replaces, does not merge with, the
  default list)

## Frecency-based overlay reordering

With `overlay.frecency = true` (default), every insertion — overlay and
insert-picker alike — is counted and the overlay grid re-sorts most-used-
first with a 30-day recency half-life. Ties keep the configured order, so
the grid doesn't shuffle unpredictably under the cursor. Only ever
*reorders* `overlay.picks` — never adds or removes glyphs beyond what was
configured. Usage is persisted as JSON under
`stdpath("data")/emojis.nvim/frecency.json`; `require("emojis.overlay.frecency").reset()`
clears the history.

- **Module:** `lua/emojis/overlay/frecency.lua`
- **Config:** `opts.overlay.frecency` (default `true`); recording stays on
  while this or `opts.picker.frecency` is `true`

## Emoji checkboxes

`:Emojis toggle [set]` cycles a glyph found anywhere on the line (not
just under the cursor) one step through a named set, e.g.
`🔲 1. Hallo` → `✅ 1. Hallo`. Unlike other actions, the second argument is
a **set name**, not a scope, and the scope is always a line range — an
explicit Vim range, or else the cursor line/visual selection — never
`word`, `%`, or `cwd`, since a checkbox belongs to a whole line and
defaulting wider would silently flip every box in the file. With no `set`
given, uses `checkbox.default_set`; when that is `""` (the default),
searches through `checkbox.order` (defaults: `checkbox`, `status`,
`review` — deliberately disjoint, so an unqualified toggle stays
unambiguous). `checkbox_add`/`checkbox_remove` (Lua API only) add or strip
a checkbox from a line that doesn't have one yet, rather than cycling an
existing one.

- **Module:** `lua/emojis/core/checkbox.lua`
- **Usercmds:** `:[range]Emojis toggle [set]` ([commands.md](commands.md))
- **Keymaps:** `<leader>et` (normal, visual — `keymaps.preset = true`)
- **Config:** `opts.checkbox.sets` (default `checkbox`/`status`/
  `review`), `opts.checkbox.default_set` (default `""` = search every
  set), `opts.checkbox.order` (search order; sets omitted here are still
  searched, appended in name-sorted order)

## cascade.nvim bridge

`require("emojis").cascade_groups()` returns `config.checkbox.sets` in
[cascade.nvim](https://github.com/WKDSteve/cascade.nvim)'s
`cycle.groups` format, so the same glyph vocabulary drives both plugins
without listing it twice — cascade's `<C-y>` cycles the glyph the cursor
is *on* (cursor-precise), `:Emojis toggle`/`<leader>et` cycles whichever
configured glyph is anywhere on the line (line-scoped). A pure data
function — never `require("cascade")` itself, so it's safe to call
whether or not cascade.nvim is installed.

- **Module:** `lua/emojis/init.lua` (`M.cascade_groups`)
- **Config:** none — reads `opts.checkbox.sets`

## Unicode toolkit (`unicode`)

`:Emojis unicode name|search|table|digraphs` — a `chrisbra/unicode.vim`
replacement, for any Unicode character, not just emoji. `name` reports the
character under the cursor (codepoint, glyph, name, any digraph that
produces it), optionally saving one representation into a register.
`search[!]` finds characters by name substring or an exact `U+xxxx`/
`0xNNNN`/decimal value, via `vim.ui.select`; with `!`, picking a result
inserts its glyph instead of just reporting it. `table` and `digraphs` open
a scratch buffer listing the full name table / every digraph Neovim knows.

The name lookup has two tiers: a glyph in the plugin's own `opts.names`
catalog resolves instantly (no network), reusing the same
`emojis.util.lib.utf8_decode`/`emojis.core.patterns.encode` UTF-8 machinery
the emoji tokenizer already had — the "hard half" of `:UnicodeName` this
feature reused rather than rebuilt. Anything else is looked up in the
Unicode Character Database's own `UnicodeData.txt`, downloaded once per
machine (`curl`) and cached under `stdpath("cache")/emojis/`. A codepoint
inside a large contiguous block the UCD represents as a `<Label, First>`/
`<Label, Last>` pair (CJK Unified Ideographs, Hangul Syllables, Tangut, ...)
gets a synthesized "PREFIX-HEX" name (e.g. `CJK UNIFIED IDEOGRAPH-4E2D`) —
the same convention real Unicode-aware tools use for these blocks, rather
than storing tens of thousands of individual rows. `digraphs` needs no
download at all: it reads Neovim's own `vim.fn.digraph_getlist()` directly.

The download runs in the background (the editor never waits for `curl`;
the command answers once the file is there, and a second command meanwhile
joins the same download). It is atomic (written to a temp file, renamed into place only
once it passes a minimum-size check) and bounded (`curl --max-filesize`),
and a cached file that parses as corrupt or incomplete is deleted and
reported rather than silently trusted for the rest of every session —
retrying the command is enough to recover. `name`'s register-save refuses
`reg = "="`: the expression register evaluates its contents as Vimscript on
every read, and the name text can originate from that downloaded/cached
data. `table`/`digraphs` render any control-character codepoint (several
real UCD rows, and several of Neovim's own built-in digraphs, are C0/C1
control characters) through `vim.fn.strtrans()` rather than embedding it
raw, which `nvim_buf_set_lines` rejects for an embedded newline.

- **Module:** `lua/emojis/unicode/init.lua` (dispatch, `info`,
  `name_at_cursor`, `search`, `table_open`, `digraphs_open`),
  `lua/emojis/unicode/data.lua` (UCD fetch/cache/parse),
  `lua/emojis/unicode/digraphs.lua` (`vim.fn.digraph_*` wrapper)
- **Usercmds:** `:Emojis unicode name [reg [type]]`,
  `:Emojis unicode search[!] <query>`, `:Emojis unicode table`,
  `:Emojis unicode digraphs` ([commands.md](commands.md#unicode-toolkit))
- **Config:** none — reads `opts.names` for the curated fast path; the UCD
  cache path is fixed (`stdpath("cache")/emojis/UnicodeData.txt`)

## Cursor navigation (`first` / `next`)

`:Emojis first` jumps the cursor to the first emoji in the buffer;
`:Emojis next` jumps to the next one, wrapping to the top at the end of
the buffer. Pure navigation — neither mutates the buffer.

- **Module:** `lua/emojis/nav.lua`
- **Usercmds:** `:Emojis first`, `:Emojis next`

## Which-key group labeling

When `keymaps.preset = true`, the `<leader>e` group is automatically
labeled in which-key.nvim if installed — an optional dependency, silently
skipped if which-key isn't present. The group label is one field
(`which_key = { group = "Emojis" }`) in the keymap spec; the individual
keys need no registration, which-key reads them from each mapping's `desc`.

- **Module:** `lua/emojis/bindings/keymaps.lua`
- **Config:** `opts.keymaps.preset` (default `false`)

## Lua API for scripts and tests

`require("emojis").ops()` exposes the pure clear/count/list/replace
functions directly on plain string arrays, with no Neovim API calls — for
use in headless scripts and tests without a real buffer.

- **Module:** `lua/emojis/core/ops.lua`, `lua/emojis/init.lua` (`M.ops`)
- **Docs:** [api.md](api.md)

## `:checkhealth emojis`

Checks `lib.nvim` (required — the `:Emojis` command layer depends on it),
ui.nvim (for the overlay), ripgrep availability (for `cwd` scope), picker
engine detection, which-key and cascade.nvim, and whether the Unicode name
data is already cached or `curl` is available to fetch it.

- **Module:** `lua/emojis/health.lua`
