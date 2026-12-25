# Tests

Headless spec suite for emojis.nvim. The tokenizer/ops/scope layers are pure
functions on strings — trivially testable without a UI — and everything above
them is tested against real buffers, real keymaps and the real `:Emojis`
command, with only the two optional picker backends and the ripgrep process
replaced by doubles.

`commands_spec.lua` calls `emojis.setup()`, which registers `:Emojis` via
`lib.nvim.bindings.usercmd.composer` — a real runtime dependency as of that
migration, not an optional extra. Check out `lib.nvim` as a sibling of this
repo (same convention as every other `StefanBartl/*.nvim` repo's test suite)
and add it to the runtimepath.

`picker_spec.lua` (via `ui.kit.select`'s `respect_override` passthrough to
`vim.ui.select`), `overlay_spec.lua` and `overlay_modes_spec.lua`
(`overlay.open("grid")` actually opens the float) all need a real `ui.kit`,
which moved out of `lib.nvim` into the separate `ui.nvim` repo in the 2026-09
migration — check that out as a sibling too.

## Run

The suite runs on [testing.nvim](https://github.com/WKDSteve/testing.nvim) (dialect `h`: the
specs run on `harness.lua`). From the repo root, with `testing.nvim`, `lib.nvim` and `ui.nvim`
checked out as siblings (or found via `$TESTING_NVIM_DIR`, `$LIB_NVIM_DIR`, `$UI_NVIM_DIR`,
`.deps/<name>` or `stdpath("data")/lazy/<name>`):

```sh
bash scripts/test.sh                       # every spec
bash scripts/test.sh --file config         # only spec files whose name contains "config"
bash scripts/test.sh --json ir.json        # also write the machine-readable result
```

It prints one line per spec file and exits non-zero on any failure or when a dependency is missing
(`EMOJIS_TESTS_OK` on a full green run). `TESTS/minimal_init.lua` puts the plugin and its
dependencies on the runtimepath and redirects the frecency store before any spec runs; the in-memory
clipboard comes from testing.nvim. The specs run in discovery order (sorted by path), each file in
an nvim of its own (`isolated = "file"`).

## No subprocesses, no network

Nothing in this suite spawns a process. The three places the plugin would are
each cut at one seam, replaced *before* the code under test runs:

| Real thing | Seam | Spec |
| --- | --- | --- |
| `rg`, via `vim.system` | `vim.system` / `vim.fn.executable` | `search_run_spec.lua` |
| `rg`, on a Neovim without `vim.system` | `vim.fn.jobstart` | `search_run_spec.lua` |
| telescope.nvim / fzf-lua | `lib.nvim.pick.testing.fake()`, told which engines are there | `picker_engine_spec.lua`, `picker_usage_spec.lua` |
| telescope.nvim / fzf-lua installed or not | `package.loaded["telescope.pickers"]`, `package.loaded["fzf-lua"]` | `health_spec.lua`, `picker_engine_spec.lua` (an old lib.nvim) |

The same technique covers the "dependency is not installed" branches: a
`package.preload` entry that raises makes `require` fail, which is how the
`ui.kit`-less overlay, the `lib.nvim`-less `util/lib.lua` fallbacks and the
missing-composer health branch are reached on a machine that *has* all three.

Writes to disk stay inside `vim.fn.tempname()` directories. The frecency store
is redirected to a temp file by `minimal_init.lua` before any spec runs, so a suite run
never mutates the developer's real usage history under `stdpath("data")`.

## Layout

| File | Covers |
| --- | --- |
| `harness.lua` | Shared assertions (`eq`, `ok`), the assertion counter, `scratch(ft)` buffers, and `notices(fn)` — which captures what `emojis.util.notify` said. |
| `minimal_init.lua` | Runtimepath and dependency lookup (fatal when one is missing), frecency store redirection (the fake clipboard comes from testing.nvim). |
| `patterns_spec.lua` | Tokenizer: base matching, VS16, skin tone, ZWJ chains, flag pairing, `match_at` anchoring, `encode`/`codepoint` round-trips. |
| `ops_spec.lua` | `clear`/`replace`/`unreplace`/`wrap`/`count`/`list` on string arrays: space-collapse rules, stray VS16, default arguments, unknown `:token:` handling. |
| `checkbox_spec.lua` | Checkbox cycle/add/remove: line-scoped find, wrap in both directions, ambiguous-set resolution, indentation, VS16 glyphs. |
| `scope_spec.lua` | Scope resolution: `%`, `line`, `word` (including tabs and line edges), `visual`, range override and clamping, `cwd`. |
| `config_spec.lua` | DEFAULTS catalog: `picks`/`names` stay in sync, no codepoint collisions. |
| `config_merge_spec.lua` | The runtime store: merge semantics (lists replace, maps merge), validation fallbacks, `get()` before `setup()`, `checkbox_sets()` ordering and refusals. |
| `insert_spec.lua` | `core.insert`: byte-exact insertion next to multibyte neighbours, cursor advance, rejections, frecency recording (and opting out of it). |
| `nav_spec.lua` | `first`/`next`: byte columns, wrap-around, counted walks, and which of them report "no emoji found". |
| `util_lib_spec.lua` | The guarded `lib.nvim` bridge and `util/notify.lua`, each on both paths (helper present / absent). |
| `autodoc_spec.lua` | `plugin/emojis_autodoc.lua`: the missing `doc/tags` is written whatever the folder of the checkout is called. |
| `actions_spec.lua` | The buffer-facing handlers: all four `edit` actions, the `word` sub-range arithmetic, the quickfix shape, `count` wording, every checkbox branch and refusal. |
| `commands_spec.lua` | `:Emojis` end to end: unreplace, first/next, wrap, the preview extmarks, `next [count]`, the two `!` variants, `word` scope. |
| `commands_dispatch_spec.lua` | The dispatch layer: validation refusals, the NO_SCOPE bypass, routing to picker/overlay/nav/search, range precedence, and completion at each position. |
| `search_spec.lua` | `build_cmd()` glob/no_ignore flags; `apply_across_files()` confirm-gated cwd clear/replace against real files. |
| `search_files_spec.lua` | cwd clear/replace: the listed file and no namesake, and every other byte kept (CRLF, BOM, final newline). |
| `insert_mode_spec.lua` | Picker and overlay opened from insert mode, typed into a child Neovim: the emoji goes where the cursor was, and the mode goes on after a pick and after a cancel, also when the line changed, moved down or went away meanwhile, and not when the menu ended while another window was current; from normal and visual mode, too. |
| `search_run_spec.lua` | `run()`/`finish()`: the guards before the spawn, the chunked line collector (both transports), the four result shapes, the ripgrep pattern. |
| `picker_spec.lua` | Insert picker: engine selection falls back to `vim.ui.select`, with and without `ui.kit`. |
| `picker_engine_spec.lua` | The engine matrix against the stand-in of `lib.nvim.pick`: which engine is asked for, what it is handed, explicit-engine misses, an engine that does not open, a place that is gone, a line that changed meanwhile, a buffer that is not modifiable, a lib.nvim without `pick.serves` (all but that last one need a lib.nvim that has it). |
| `frecency_spec.lua` | The usage store: path, persistence, degraded files, decay arithmetic, `reset()`, and one pinned bug. |
| `overlay_spec.lua` | Quick-insert overlay: grid/grid_keys/list modes, frecency reordering, config validation. |
| `overlay_modes_spec.lua` | The overlay driven by its own keymaps: grid motion, hotkeys, the `/` filter, list mode, `entries()` limits and the two "nothing to show" paths. |
| `api_spec.lua` | The public Lua API: idempotent `setup()`, delegation, `cascade_groups()`, the three `checkbox_target()` branches — one of which is a pinned bug. |
| `bindings_spec.lua` | usrcmds/keymaps/autocmds: declaring vs. binding, per-action overrides, each declared `rhs`, and `bindings.setup()` as a whole. |
| `health_spec.lua` | `:checkhealth emojis` against a `vim.health` recorder, with every optional dependency driven from both sides, plus the Neovim-version gate driven from a stubbed `vim.fn.has`. |

## Coverage

Every module under `lua/emojis/` has assertion-backed coverage. Deliberately
left out, with the reason:

- **`lua/emojis/@types.lua`** — `---@class`/`---@alias` annotations only, no
  runtime code.
- **`lua/emojis/config/DEFAULTS.lua`** — a declarative table. Its *shape* is
  asserted (`config_spec.lua`: every pick's glyph decodes to a `names` entry
  with a matching label, and no two glyphs collide on one codepoint), but not
  each of its ~60 entries individually.
- **`plugin/emojis.lua`** — a three-line `vim.g.loaded_emojis` guard (the suite
  starts with `-u NONE`, so it is not even sourced).
- **The real picker backends** — optional; `picker_engine_spec.lua` covers
  everything the plugin hands to `lib.nvim.pick` and everything it does with
  what comes back. The engines themselves are in the sheets `emojis.telescope`,
  `emojis.insert-search`, `emojis.fzf` and `emojis.insert-fzf`, which are
  skipped where the engine (or a lib.nvim with `pick.serves`) is missing.
- **The real `rg` process** — every branch around it is covered from recorded
  stdout, including the chunk boundaries neither transport protects against;
  actually running ripgrep would test ripgrep.
- **`overlay`'s float geometry** — the window is really opened and its rendered
  lines are asserted; its theming/border is `ui.kit`'s surface, which has its
  own suite in ui.nvim.

## Bugs found here

Four defects came out of writing this suite. All are **fixed**
and their assertions stayed on as regression guards:

1. **`emojis/init.lua`, the visual branch** (`api_spec.lua`) — **fixed.**
   `checkbox_target()` read the `'<`/`'>` marks, which Neovim only sets when
   the Visual area is *left*. The preset binds `toggle` in visual mode
   (`mode = { "n", "x" }`), so the mapping ran before that: a first selection
   refused ("no previous visual selection"), and every later one silently
   toggled the lines of the *previous* selection. It now reads `getpos("v")`
   (the live selection's anchor) plus the cursor and feeds both through the
   explicit-range path, so buffer-bounds clamping stays in `scope.resolve`.
   `:'<,'>Emojis toggle` was never affected — it arrives as an explicit range.
2. **`overlay/frecency.lua`, `save()`** (`frecency_spec.lua`) — **fixed.**
   `vim.fn.mkdir(parent, "p")` was called outside any pcall, so a parent that
   cannot be created (classically: it already exists as a file) raised a raw
   `E739` out of `record()` and therefore out of every emoji insertion — which
   the module's own doc rules out: "losing a usage histogram must never break
   emoji insertion". The mkdir is guarded now and a failure just skips the
   save, like every other failure in that module.
3. **`search.lua`, the `file:line:text` split** (`search_run_spec.lua`) — the
   greedy `^(.+):%d+:` lets a `:<digits>:` token inside the *matched text* win
   over the real separator. This plugin's own shortcode vocabulary contains one
   (`:100:` for 💯), so such a line is attributed to a non-existent file and to
   the wrong line number; for `clear`/`replace` that parse then feeds
   `fn.readfile`, which raises `E484` on the invented path.
4. **`search.lua`, `RG_PATTERN`** (`search_run_spec.lua`) — **fixed.** The
   ripgrep pattern left out Misc Technical (U+2300-23FF: ⌚ ⏳ ⏰ …), so
   `cwd`-scoped actions silently skipped glyphs every buffer-scoped action
   finds. It takes the emojis of that block now, by their Unicode properties.

A fifth, smaller one has since been **fixed**, its assertion in
`health_spec.lua` turned into a regression guard: `health.check()` reported a
missing `lib.nvim` composer as an error and then called
`composer.checkhealth()` unconditionally, so on the machine that needed that
message most the report raised right after emitting it. The call is guarded
now, like every other optional dependency the same check probes.

### Re-audit

A later pass re-checked every skip reason above against the current source
(no module was added or grew real branches since the original suite; only
`init.lua`, `overlay/frecency.lua` and `health.lua` changed, for the two fixes
already covered above) and specifically re-checked the four bug shapes this
campaign keeps finding elsewhere: a preflight check that calls back into its
own "missing" dependency (only the already-guarded `composer.checkhealth()`
call above — no other one exists here), a non-idempotent augroup (this plugin
has no autocmds at all — `bindings/autocmds.lua` is a deliberate empty stub),
byte-vs-display-column confusion in the buffer-mutating paths (every one of
them already carries an exact-resulting-line assertion, per the house rule
below), and Windows path/separator bugs (none of the path-handling code
compares `/` against `\` or parses a drive letter's colon; `search.lua`'s
`file:line:text` split has its own, unrelated, already-pinned bug above). None
of the four turned up a new instance. The one real gap found: `health.lua`'s
Neovim-version gate (`vim.fn.has("nvim-0.11")`) only ever hit its `ok` branch —
the suite runs on a current Neovim, so the `warn` branch for an old one was
never reached. Closed by driving `vim.fn.has` by hand, the same way the
ripgrep-present/-absent pair just above it already does.

## Adding a spec

Create `<name>_spec.lua` returning `function(H) … end` (use `H.eq` / `H.ok` /
`H.scratch` / `H.notices`); testing.nvim discovers it by its `_spec.lua` suffix.

Two house rules the existing specs follow:

- **Assert the result, not the absence of an error.** For anything that touches
  a buffer, that means the exact resulting line — emoji are multi-byte, and a
  byte-vs-character mistake produces a wrong line, not a crash.
- **Leave the world as you found it.** A spec that calls `config.setup(...)`
  ends with `config.setup({})`; one that replaces a function or a
  `package.loaded` entry restores it, including on failure.
