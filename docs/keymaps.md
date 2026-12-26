# Recommended Keymaps

Enable via `require("emojis").setup({ keymaps = { preset = true } })`
(default: `false`). This automatically labels the `<leader>e` group in
which-key, if installed (an optional dependency; the group label is part of
the keymap spec in `lua/emojis/bindings/keymaps.lua`). Full overview:
[`docs/BINDINGS.md`](BINDINGS.md).

| Key | Mode | Action |
|---|---|---|
| `<C-e>` | n, i | Insert picker at the cursor; from insert mode, insert mode goes on behind the emoji |
| `<leader>ee` | n | Quick-insert overlay |
| `<leader>et` | n, x | Toggle emoji checkbox (line / visual range) |
| `<leader>ec` | n | Count emojis in the buffer |
| `<leader>el` | n | Emojis in the buffer -> quickfix |

With `preset = true` one key can be moved or dropped by its action name
(`insert`, `overlay`, `toggle`, `count`, `list`):

```lua
require("emojis").setup({
  keymaps = { preset = true, insert = "<C-y>", count = false },
})
```

Alternatively, set your own keymaps on `:Emojis`:

```lua
vim.keymap.set({ "n", "i" }, "<C-e>", "<cmd>Emojis insert<cr>", { desc = "Emoji: Picker" })
vim.keymap.set("n", "<leader>ee", "<cmd>Emojis overlay<cr>",    { desc = "Emoji: Overlay" })
vim.keymap.set({ "n", "x" }, "<leader>et", function() require("emojis").toggle() end, { desc = "Emoji: Toggle checkbox" })
vim.keymap.set("n", "<leader>ec", "<cmd>Emojis count %<cr>",    { desc = "Emoji: Count" })
vim.keymap.set("n", "<leader>el", "<cmd>Emojis list %<cr>",     { desc = "Emoji: List" })
```
