# Commands

## Overview

```
:Emojis [action] [scope]
:[range]Emojis [action]
```

Without arguments: `:Emojis` -> `:Emojis clear %` (removes all emojis in the buffer).

| Action | Description |
|---|---|
| `clear` | Removes all emojis in the scope (default) |
| `replace` | Replaces emojis with `:name:` placeholders |
| `unreplace` | Replaces `:name:`/`:U+XXXX:` placeholders back with emojis |
| `wrap` | Wraps emojis with the `config.wrap` marker, without removing them |
| `list` | Collects all emojis in the scope into the quickfix list |
| `count` | Counts the emojis in the scope and reports the result |
| `insert` | Opens a picker at the cursor for inserting an emoji; searches labels and English/German terms (`ampel`, `pfeil`), most-used first |
| `overlay` | Opens the quick-insert overlay (see below) |
| `toggle` | Cycles the emoji checkbox on the cursor line / range (see below) |
| `first` | Jumps to the first emoji in the buffer (cursor navigation) |
| `next` | Jumps to the next emoji, wrapping to the top at the end of the buffer. `:Emojis next 3` jumps three forward. `count` must be a positive integer (a non-positive one is rejected) and is capped at 1000. |
| `unicode` | Unicode toolkit: `name`\|`search`\|`table`\|`digraphs` (see below) |

| Scope | Description |
|---|---|
| `%` | The entire current buffer (default) |
| `line` | The current cursor line |
| `word` | The contiguous, whitespace-free chunk of text under the cursor |
| `visual` | The last / current visual selection |
| `cwd` | Project-wide via ripgrep (async; `list`/`count`/`clear`/`replace`) |

An explicit Vim range (`:'<,'>Emojis`, `:10,20Emojis`) overrides the scope keyword (`cwd` too).

Built via `lib.nvim.bindings.usercmd.composer`: one route per action, forwarding to
the same dispatch function as before this migration (`emojis.commands`'
`execute()`, unchanged). An unknown action now reports composer's own
"unknown subcommand" usage block instead of the plain `unknown action %q`
error string; `insert`/`first` ignore a second argument, `next` takes a
count there and rejects anything that is not an integer.

## Quick-insert overlay

```
:Emojis overlay [grid|grid_keys|list]
```

A small float holding the ~20 emojis a developer actually reaches for, ordered
by how often *you* use them. Unlike `insert` (which searches the full catalog),
the overlay is meant to be opened and dismissed in a second or two.

The second argument is an interaction **mode**, not a scope. Omit it to use
`config.overlay.mode`:

| Mode | Behaviour |
|---|---|
| `grid` | 2D grid; `h`/`j`/`k`/`l` or arrows move, `<CR>` inserts (default) |
| `grid_keys` | Same grid, plus a direct hotkey per cell — one keypress inserts |
| `list` | One glyph per row with its shortcode, via the `ui.kit` chooser of ui.nvim |

In the two grid modes `/` prompts for a filter (shortcode, or a pasted glyph).
`<Esc>` closes without inserting, and so does `q` in `grid` mode. In
`grid_keys` the cell hotkeys win: they include `h`, `j`, `k`, `l` and `q`, so
move with the arrow keys there (a 30th and later cell has no hotkey, so `/` always filters).

```
        ╭─ Emojis ─────────────────────╮
        │  ✅    ❌    ⚠️    🐛    🔥  │
        │  🚀    💡    📝    🔧    ⚙️  │
        │  📌    🎯    🔒    ❓    ❗  │
        │  👀    👍    ✨    💥    🎉  │
        ╰──────────────────────────────╯
```

Every insertion — from the overlay *and* from the `insert` picker — is recorded,
and the recorded counts reorder the grid (most-used first, with recency decay).
The overlay only ever **reorders** `config.overlay.picks`; it never adds glyphs
you did not configure. See
[`docs/configuration.md`](configuration.md#overlay) to pin your own set, change
the column count, or turn the usage tracking off.

## Emoji checkboxes

```
:Emojis toggle [set]
:[range]Emojis toggle [set]
```

Cycles an emoji "checkbox" glyph one step through a configured set, e.g.
`🔲 1. Hallo` → `✅ 1. Hallo` → back again. Unlike the other actions, the
second argument here is a **set name**, not a scope — and unlike them, the
scope is always a line range (an explicit Vim range, or else the cursor
line/visual selection), never `word`, `%`, or `cwd`: a checkbox belongs to a
whole line, and defaulting to the whole buffer would silently flip every box
in the file.

The glyph is found anywhere on the line, not just under the cursor — the
cursor can sit at the end of the text you're writing:

```vim
:Emojis toggle            " cycle default_set (every configured set when it is ""), cursor line
:Emojis toggle status     " cycle only the "status" set (🔴 -> 🟡 -> 🟢)
:'<,'>Emojis toggle       " cycle every line in the visual selection
:Emojis! toggle           " cycle backward (🟢 -> 🟡 -> 🔴)
:Emojis next 3            " jump three emoji forward
:Emojis! clear cwd        " ...also in files the ignore rules would skip
```

Bound to `<leader>et` (normal and visual mode) when `keymaps.preset = true`.

Sets are configured under `config.checkbox.sets`; see
[`docs/configuration.md`](configuration.md#checkboxes) to add your own or
change the search order. The same sets can drive
[cascade.nvim](https://github.com/WKDSteve/cascade.nvim)'s cursor-precise
`<C-y>` cycling via `require("emojis").cascade_groups()` — see
[`docs/configuration.md#cascadenvim-bridge`](configuration.md#cascadenvim-bridge).

## Unicode toolkit

```
:Emojis unicode name [reg [type]]
:Emojis unicode search[!] <name substring | U+xxxx | 0xNNNN | decimal>
:Emojis unicode table
:Emojis unicode digraphs
```

A `chrisbra/unicode.vim` replacement: `:UnicodeName`, `:UnicodeSearch`,
`:UnicodeTable`, `:Digraphs`. The second positional here is a **sub-action**,
not a scope.

| Sub-action | Behaviour |
|---|---|
| `name` | Reports the character under the cursor: codepoint (hex), glyph, name, and any digraph that produces it. With `reg`, also saves one representation into that register — `type` picks which (`value`\|`hex`\|`name`\|`html`\|`digraph`\|`regex`, default `name`). `reg = "="` is refused: the expression register evaluates whatever is written to it as Vimscript the next time anything reads `@=`, and the name text can come from downloaded/cached data. |
| `search` | Looks up characters by name substring (case-insensitive), or by an exact `U+xxxx`/`0xNNNN`/decimal value. A name search returns at most 200 matches. Results open in `vim.ui.select`; picking one reports it. With `!`, picking one **inserts** the glyph at the cursor instead. |
| `table` | Opens a scratch buffer listing the whole loaded name table, one line per character. |
| `digraphs` | Opens a scratch buffer listing every digraph Neovim itself knows (`vim.fn.digraph_getlist`) — needs no download. |

The name lookup has two tiers. Any glyph in the `config.names` map (see
[`docs/configuration.md`](configuration.md)) resolves instantly, no network involved. Anything else is looked up in the
Unicode Character Database's own `UnicodeData.txt`, downloaded once per
machine via `curl` into `stdpath("cache")/emojis/UnicodeData.txt` and cached
there — `search`/`table` need this the first time they run; `name` only
needs it for a character outside your own catalog. Without `curl` on
`$PATH`, or before the first successful download, these three report why
and do nothing else; `digraphs` is unaffected (it never needs the UCD). The
download runs in the background: the editor stays usable, the command
answers once the file is there, and running one again meanwhile joins the
same download instead of starting a second `curl`. The
download is written to a temp file and only renamed into place once it
passes a size check, and a cached file that turns out corrupt or incomplete
(an interrupted download, disk corruption, ...) is deleted and reported
rather than trusted — so a bad cache means "retry the command", not "wrong
forever until you find and delete the file yourself".

```vim
:Emojis unicode name              " report the character under the cursor
:Emojis unicode name z value      " ...and save its decimal codepoint to @z
:Emojis unicode search rocket     " find every "rocket"-named character
:Emojis unicode search! U+1F680   " insert 🚀 at the cursor
:Emojis unicode table             " browse the full name table
:Emojis unicode digraphs          " browse every <C-k> digraph
```

## Fixed bug: double space

When removing emojis, the old version left two spaces behind:
`SPACE EMOJI SPACE` -> `SPACE SPACE`. `emojis.nvim` collapses the spaces on
both sides of a removed emoji (or emoji run) down to **one** space:

```
" 🚀 "        ->  " "
"a 🚀 b"      ->  "a b"
" 🚀🔥 "      ->  " "
```

`replace` followed by `unreplace` gives back the same bytes. A `:name:` is only
used for the form the catalog writes (`⚠️` becomes `:warning:`); anything else
takes the codepoint form, such as `:U+26A0:` for a `⚠` without the selector and
`:U+1F44D+1F3FD:` for a skin tone, a ZWJ sequence or a flag.

In addition, VS16 emojis (e.g. ⚠️) are correctly treated as **one** emoji —
previously they were counted twice and turned into `:warning::U+FE0F:` by
`replace`.

Optional (`preview.enable = true`): before `clear`/`replace`, the affected
emojis are briefly highlighted (default 150 ms) with `preview.hl_group`
before the buffer is changed. The write is skipped (and reported) instead
of applied if the buffer's text in that range changed during the highlight
window.

## Project-wide clear/replace (`cwd` scope)

`:Emojis clear cwd` / `:Emojis replace cwd` search the project asynchronously
via ripgrep and ask for confirmation once, **before** anything is written
(default: No). Recommended workflow:

```vim
:Emojis list cwd         " dry run: check first what would be affected
:Emojis clear cwd        " then apply (confirm the dialog)
```

Buffers that are already open with unsaved changes are skipped (not
overwritten) and counted as "skipped" in the summary. A file that fails
mid-batch (removed, made read-only, ... after the scan) is reported on its
own, counted as "failed", and does not stop the rest of the batch. So is a
binary file (one with a NUL byte), which is never rewritten.

`list cwd` puts the matching lines into the quickfix list; `count cwd` reports
the number of emojis on them.

Additional arguments after the `cwd` keyword are passed through to ripgrep
as extra `--glob` filters (e.g. `*.md` for Markdown files only).
`search.no_ignore = true` also searches gitignored files (`--no-ignore`).

## Usage examples

```vim
:Emojis                  " clean the whole buffer (= clear %)
:Emojis clear line       " only the current line
:'<,'>Emojis clear       " clean the marked block (range overrides scope)
:Emojis replace %        " emojis -> :name: in the whole buffer
:Emojis unreplace %      " :name: -> emojis in the whole buffer
:Emojis list %           " buffer's emojis into the quickfix list
:Emojis count cwd        " count project-wide (async, rg)
:Emojis count cwd *.md   " count only in Markdown files (extra rg --glob)
:Emojis list cwd         " project-wide into the quickfix list
:Emojis clear cwd        " remove project-wide (confirmation dialog)
:Emojis replace cwd      " project-wide -> :name: (confirmation dialog)
:Emojis insert           " emoji picker at the cursor
:Emojis first            " jump to the first emoji in the buffer
:Emojis next             " jump to the next emoji (wraps at the end)
:Emojis wrap %           " wrap emojis with [[ ]] (marker configurable)
```
