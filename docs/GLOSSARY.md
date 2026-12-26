# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in emojis.nvim and where to read
more. How to use the commands is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Unicode](#unicode)
- [Neovim](#neovim)
- [Tools and libraries](#tools-and-libraries)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Action** | The first argument of `:Emojis`: what to do (`clear`, `replace`, `list`, `count`, `insert`, ...). Without one it is `clear`. | [commands.md](commands.md#overview) |
| **Scope** | Where an action works: `%` (current buffer, the default), `line`, `word`, `visual` or `cwd` (the whole project). An explicit range overrides it. | [commands.md](commands.md#overview) |
| **`:name:` / `:U+XXXX:`** | The placeholders `replace` writes and `unreplace` turns back. A name is used for the exact form the catalog holds, anything else gets the codepoint form. | [commands.md](commands.md#fixed-bug-double-space) |
| **Wrap marker** | What `wrap` puts around each emoji instead of removing it: `[[` and `]]` by default. | [configuration.md](configuration.md) |
| **Picks** | The `{ glyph, label, search terms }` entries `insert` offers; `overlay.picks` is the shorter set of the overlay and replaces the default list. | [configuration.md](configuration.md#insert-picker-search-terms-and-usage) |
| **Overlay** | A small float with the curated emojis, for inserting one quickly; its mode is `grid`, `grid_keys` or `list`. | [commands.md](commands.md#quick-insert-overlay) |
| **Frecency** | Ordering by how often and how recently you used a glyph: a use counts half after 30 days. It reorders the overlay and the insert picker and is stored under `stdpath("data")`. | [configuration.md](configuration.md#overlay) |
| **Buffer boost** | A small bonus in the insert picker for glyphs the current buffer already contains (`picker.buffer_boost`). | [configuration.md](configuration.md#insert-picker-search-terms-and-usage) |
| **Emoji checkbox, set** | A glyph that `toggle` steps through a named set, such as `checkbox`, `status` or `review`. | [commands.md](commands.md#emoji-checkboxes) |
| **Cascade groups** | The checkbox sets in the form cascade.nvim cycles, from `require("emojis").cascade_groups()`. | [configuration.md](configuration.md#cascadenvim-bridge) |
| **Preview** | Optional (`preview.enable`): the affected emojis are highlighted for a moment before `clear` or `replace` changes the buffer. | [commands.md](commands.md#fixed-bug-double-space) |

## Unicode

| Term | Meaning here | More |
| --- | --- | --- |
| **Unicode toolkit** | `:Emojis unicode`: name, search and list any character, not only emojis, and the digraphs. | [commands.md](commands.md#unicode-toolkit) |
| **UCD** (`UnicodeData.txt`) | The name table of the Unicode Character Database, downloaded once with `curl` for `search`, `table` and names your own catalog does not have. | [commands.md](commands.md#unicode-toolkit) |
| **VS16** (variation selector 16) | The invisible character that asks for the emoji look, as in `⚠️`. It is counted as part of the emoji before it. | [UTS #51](https://unicode.org/reports/tr51/) |
| **ZWJ sequence** | Several emojis joined by a zero width joiner into one, such as a family. It counts as one emoji, as a flag or a skin tone variant does. | [UTS #51](https://unicode.org/reports/tr51/) |

## Neovim

| Term | Meaning here | More |
| --- | --- | --- |
| **Digraph** | A two-key `<C-k>` shortcut for a character; `:Emojis unicode digraphs` lists them. | [`:help digraphs`](https://neovim.io/doc/user/digraph/) |
| **Quickfix list** | Neovim's list of positions in files; `list` fills it. | [`:help quickfix`](https://neovim.io/doc/user/quickfix/) |
| **Health check** | `:checkhealth emojis`: reports dependencies, optional tools and the configuration. | [FEATURES.md](FEATURES.md#checkhealth-emojis) |

## Tools and libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **ripgrep** (`rg`) | Runs the `cwd` scope. It respects ignore files unless `search.no_ignore` is set or the command has a `!`. | [ripgrep](https://github.com/BurntSushi/ripgrep) |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, keymaps, file writes, curl. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **ui.nvim** | Its `ui.kit` draws the overlay of `:Emojis overlay` and the emoji picker when no other picker takes over. | [ui.nvim](https://github.com/WKDSteve/ui.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
