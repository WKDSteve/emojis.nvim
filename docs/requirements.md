# Requirements

| | |
| --- | --- |
| Neovim | **0.11+** |
| [lib.nvim](https://github.com/WKDSteve/lib.nvim) | required — `:Emojis` is registered through `lib.nvim.bindings.usercmd.composer`, with no fallback, and the opt-in preset's keymap registry (`bindings/keymaps.lua`) bare-requires `lib.nvim.bindings.keymap` directly for its which-key-aware API, also with no fallback. (`notify`/`map` in `util/lib.lua` specifically stay soft — native fallback if `lib.nvim` were somehow missing — but only for the plugin's own internal, primitive call sites such as the overlay's grid keys; treat the dependency as required overall.) |

Optional, detected at runtime and degrading to nothing when absent:

| | |
| --- | --- |
| `ripgrep` (`rg`) | The project-wide `cwd` scope. Every other scope works without it |
| [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) or [fzf-lua](https://github.com/ibhagwan/fzf-lua) | A live-search picker for `:Emojis insert` (`picker.engine = "auto"`), opened through `lib.nvim.pick`, otherwise falls back to the `ui.kit` chooser or `vim.ui.select`. With pickers.nvim set to an engine (`fzf-lua` or snacks.nvim, say), `"auto"` opens that one. Needs a lib.nvim with `lib.nvim.pick.serves`; with an older one the picker uses `vim.ui.select` and says once what is missing |
| [cascade.nvim](https://github.com/WKDSteve/cascade.nvim) | Cursor-precise checkbox cycling over the same glyph sets, via `require("emojis").cascade_groups()` |
| [ui.nvim](https://github.com/WKDSteve/ui.nvim) | `ui.kit` draws the `:Emojis overlay` (grid, list and filter prompt) and, when available, gives the picker's `select` mode (and the `telescope`/`fzf-lua`/`auto` fallback chain) its themed UI — lazily required, so nothing loads it until one of those runs; without it the overlay warns instead of opening, and the picker falls back further to plain `vim.ui.select` |
| `curl` | `:Emojis unicode name`/`search`/`table` for a character outside your own `config.names` catalog — downloads the UCD's `UnicodeData.txt` once per machine, cached under `stdpath("cache")/emojis/`. Without it, those three report why and do nothing else; `:Emojis unicode digraphs` and a curated-catalog glyph's `name` need no download at all |

`rg` and `curl` are declared in [install.json](install.json) and read by
lib.nvim's [deps module](https://github.com/WKDSteve/lib.nvim/blob/main/lua/lib/nvim/deps/README.md):
`:Lib deps show emojis.nvim` says what is missing and why it matters, and
`:Lib deps install emojis.nvim` offers to install it, asking first.

Verify all of the above any time with `:checkhealth emojis` — see
[installation.md](installation.md) for plugin-manager setup.
