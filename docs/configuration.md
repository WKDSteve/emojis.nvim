# Configuration

Full defaults:

```lua
require("emojis").setup({
  default_scope = "%",        -- scope used when none is given
  command       = "Emojis",   -- name of the user command

  -- Entries for the insert picker: { glyph, label, search terms? }. Both
  -- `picks` and `names` are derived internally from the same catalog
  -- (lua/emojis/catalog.lua, 450+ entries, English and German search terms)
  -- — one label feeds both the picker and the replace/unreplace map.
  picks = {
    { "✅", "white_check_mark" }, { "❌", "x" }, { "⚠️", "warning" }, --[[ … ]]
  },

  -- Codepoint -> :name: for replace/unreplace (from the same catalog; setting
  -- `picks` does not change it)
  names = {
    [0x2705] = ":white_check_mark:",
    [0x26A0] = ":warning:",
    -- …
  },

  -- cwd search (ripgrep)
  search = {
    cmd = "rg",
    extra_args = { "--no-heading", "--line-number", "--with-filename", "--color=never" },
    no_ignore = false,  -- true -> --no-ignore (also searches gitignored files)
  },

  -- Opt-in preset keymaps (see "Recommended Keymaps" in docs/keymaps.md)
  keymaps = {
    preset = false,
    -- With preset = true each key can be overridden by action name (a key or
    -- a list of keys) or dropped (false): insert, overlay, toggle, count, list
  },

  -- Marker for the `wrap` action
  wrap = {
    prefix = "[[",
    suffix = "]]",
  },

  -- Opt-in: briefly highlight emojis before clear/replace
  preview = {
    enable = false,
    duration_ms = 150,
    hl_group = "IncSearch",
  },

  -- Insert picker engine: "auto" | "telescope" | "fzf-lua" | "select"
  -- ("auto": telescope.nvim, then fzf-lua, then the ui.kit chooser or
  -- vim.ui.select, whatever engine pickers.nvim is set to)
  picker = {
    engine = "auto",
    frecency = true,   -- order by recorded usage, offer glyphs used elsewhere
    buffer_boost = true, -- small bonus for glyphs already in the buffer
  },

  -- Quick-insert overlay (`:Emojis overlay`)
  overlay = {
    mode = "grid",     -- "grid" | "grid_keys" | "list"
    frecency = true,   -- reorder `picks` by recorded usage
    columns = 5,
    limit = 20,
    title = " Emojis ",
    theme = "rounded", -- any ui.kit theme arg
    -- picks = { { "✅", "white_check_mark" }, … }  -- see below
  },

  -- Emoji checkbox cycles (`:Emojis toggle [set]`)
  checkbox = {
    default_set = "",   -- "" = search every set below; or e.g. "status" (an unusable name degrades to "" with a warning)
    sets = {
      checkbox = { "🔲", "✅" },
      status   = { "🔴", "🟡", "🟢" },
      review   = { "👍", "👎" },
    },
    order = { "checkbox", "status", "review" },  -- search order when default_set = ""
  },
})
```

All fields are optional and are merged with the defaults.

**Validation.** An unknown key (typically a typo, e.g. `overlay = { colums = 5 }`)
is dropped before the merge and reported via `notify.warn`, with a "did you
mean" hint when a known key is close enough — it never silently sits next to
the real option it was meant to override. A recognised key with an
invalid-typed or out-of-range value (`default_scope`, `overlay.mode`,
`overlay.columns`, `overlay.limit`, `preview.duration_ms`, `preview.hl_group`,
`wrap.prefix`/`suffix`, `search.cmd`, `search.extra_args`, `command`,
`checkbox.default_set`) degrades to its default the same
way, also reported.

## Overlay

The overlay shows a small, curated set — the point is that everything is
reachable at a glance, which stops being true much past 20 cells. Use `insert`
when you need the full catalog.

`overlay.picks` takes the same `{ glyph, label }` entries as `picks`, and its
order is the starting order:

```lua
require("emojis").setup({
  overlay = {
    picks = {
      { "✅", "white_check_mark" },
      { "❌", "x" },
      { "🐛", "bug" },
    },
  },
})
```

Unlike most options, `overlay.picks` **replaces** the default list rather than
merging into it, so the example above yields exactly three cells.

With `frecency = true` (the default), every insertion — from the overlay and
from the `insert` picker alike — is counted, and the entries are re-sorted
most-used-first with a 30-day recency half-life. Ties keep your configured
order, so the grid stays stable instead of shuffling under the cursor. Sorting
never adds or removes entries: you always see exactly the glyphs you pinned.

Usage is stored as JSON under `stdpath("data")/emojis.nvim/frecency.json`. Set
`overlay.frecency = false` to stop the overlay's reordering; the file write
stops only when `picker.frecency` is `false` as well (see below). Clear the
history at any time with:

```lua
require("emojis.overlay.frecency").reset()
```

A usage file that is broken (edited by hand, cut off) is copied to
`frecency.json.corrupt` (then `.corrupt.2`, `.corrupt.3`, ...) before a new one
replaces it. If it cannot be read or copied, it is left as it is: usage counts
for the session only, and a warning says so once.

### Insert picker: search terms and usage

`:Emojis insert` matches what you type against a pick's label **and** its
search terms, the optional third field of an entry. The built-in catalog
gives every glyph English and German terms, plus the terms of its section, so
`ampel` finds the traffic-light circles, `pfeil` every arrow, `haken` the
check marks. A German word with an umlaut is also indexed in its ASCII
spelling (`gruen`, `weiss`), so a prompt without umlauts still finds it. A
row's own terms are shown after a `·`; the section words and ASCII spellings
are not shown, to keep the list short, and only the telescope engine searches
them (fzf-lua and the `select` fallback match the shown text, so there they do
not find a row). Your own entries may add terms too, and an optional fourth
field replaces what is shown:

```lua
picks = {
  { "🚢", "ship", "release ausliefern" },
  { "→", "thin_arrow_right" },          -- terms are optional
},
```

With `picker.frecency = true` (the default) the picker is ordered by
recorded usage, and the store learns from more than insertions: a checkbox
state `:Emojis toggle`/`add` leaves in the buffer counts half a use, a glyph
looked up with `:Emojis unicode name` or `unicode search` half a use, one
inserted with `unicode search!` a full one. A glyph used that way that is not
in `picks` joins the list and ranks by its usage among the picks (labelled
from `names`, else `used`). `⚠` and `⚠️` (with and without VS16) count as one glyph. Recording
stays on while `overlay.frecency` or `picker.frecency` is `true`.

With `picker.buffer_boost = true` (the default) the buffer you insert into
counts as well: a glyph that already occurs in it (first 3000 lines) gets a
small bonus — 0.25 for one occurrence, 0.1 more for each further one, capped
at 0.75 — and one `picks` lacks joins the list (labelled from `names`, else
`in_buffer`). The cap stays below one real insertion, so your own usage keeps
the upper hand; the file only adds its own vocabulary, such as the
🟢/🟡/🔴 status marks of a notes file. Besides emoji, the catalog's text
characters count (`→ ⇒ ↳ © •`). Nothing of this is stored.

`:checkhealth emojis` says so when only one of `overlay.frecency` and
`picker.frecency` is off: the usage is still recorded then.

The overlay is drawn with [ui.nvim](https://github.com/WKDSteve/ui.nvim)'s
`ui.kit`, so `theme` accepts any kit theme argument — a preset name
(`"minimal"`, `"rounded"`, `"solid"`, `"double"`, `"ascii"`) or an override
table.

## Checkboxes

`config.checkbox.sets` is a table of named glyph cycles; `:Emojis toggle
[set]` advances the glyph found on the line one step through the named set
(or, with no `set` argument, through `default_set`). Order matters twice:
within a set it is the cycle order (`toggle` wraps from the last state back
to the first), and across sets — when searching all of them — it is the
tie-break for a glyph that happens to appear in more than one.

```lua
require("emojis").setup({
  checkbox = {
    sets = {
      checkbox = { "🔲", "✅", "❌" },  -- override: now 3 states instead of 2
    },
  },
})
```

Like `overlay.picks`, a set you redefine **replaces** the default's states
rather than merging into it — `{ "🔲", "✅", "❌" }` yields exactly three
states, not the default two merged with your three. The defaults
(`checkbox`, `status`, `review`) are deliberately **disjoint** — no glyph
appears in two of them — so `default_set = ""` ("search every set") stays
unambiguous. An overlapping alternative such as the 3-state example above is
meant to *replace* `checkbox` in your own config, not sit beside it.

`order` controls which sets are searched, and in what sequence, when
`default_set = ""`; sets you add but don't list in `order` are still
searched, appended in name-sorted order, so a new set is never silently
unreachable.

`toggle` only ever *cycles* an existing glyph — see `require("emojis").toggle()`
/ `.checkbox_add()` / `.checkbox_remove()` in [`docs/api.md`](api.md) for
adding or stripping a checkbox from a line that doesn't have one yet.

### cascade.nvim bridge

If you also use [cascade.nvim](https://github.com/WKDSteve/cascade.nvim),
`require("emojis").cascade_groups()` returns `config.checkbox.sets` in
cascade's `cycle.groups` format, so the same glyphs drive both plugins
without listing them twice:

```lua
require("cascade").setup({
  cycle = { groups = require("emojis").cascade_groups() },
})
```

The two are complementary, not overlapping: cascade's `<C-y>` cycles the
glyph the cursor is *on* (cursor-precise); `:Emojis toggle` / `<leader>et`
cycles whichever configured glyph is *anywhere on the line* (line-scoped),
so it works with the cursor left at the end of the text. `cascade_groups()`
is a pure data function — it never `require("cascade")` itself, so it's safe
to call whether or not cascade.nvim is installed.
