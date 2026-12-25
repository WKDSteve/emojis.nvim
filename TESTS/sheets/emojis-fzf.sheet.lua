-- Live check: `:Emojis insert` with the real fzf-lua and the real fzf program, no telescope (task
-- emojis.nvim/manual-checklist-run; section 4 of ALL/manual-test-checklists/emojis.md). fzf-lua is no dependency of
-- the suite: the sheet runs where fzf-lua is beside this repository or in the lazy directory and `fzf` is on PATH,
-- elsewhere it is a reported skip (TESTS/picker_engine_spec.lua checks the call through a stand-in on every machine).

---The fzf terminal buffer of fzf-lua, nil while there is none.
local FZF_BUF = [[(function()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].buftype == "terminal" and vim.bo[buf].filetype == "fzf" then return buf end
  end
end)()]]

---The text fzf draws, "" while there is no terminal: a wait ends at the first error, so it must not raise.
local FZF_TEXT = [[(function(buf)
  return buf and table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") or ""
end)(]] .. FZF_BUF .. ")"

return {
  id = "emojis.fzf",
  title = "emojis.nvim: :Emojis insert with the real fzf finds by a name fragment and inserts at the cursor",
  task = "emojis.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 120 } },
  requires = {
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the fzf program is not on PATH" },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is neither beside this repository nor in the lazy directory",
    },
    {
      lua = [[type(require("lib.nvim.pick").serves) == "function"]],
      reason = "this lib.nvim has no lib.nvim.pick.serves, the engine cannot be asked for",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")
      -- fzf-lua starts an RPC server when it loads; below the nested temp dirs of a suite run the socket path under
      -- XDG_RUNTIME_DIR is too long for a Unix socket, so it gets a short one first; the last step removes it.
      if vim.fn.has("win32") == 0 then
        vim.g.fzf_lua_server = vim.fn.serverstart("/tmp/emojis-fzf-" .. vim.fn.getpid())
      end
      require("emojis").setup({ picker = { engine = "fzf-lua" } })
      vim.keymap.set({ "n", "i", "x" }, "<F2>", function() require("emojis").insert() end)
      _G.set("abcd")
      vim.api.nvim_win_set_cursor(0, { 1, 1 })]],
      note = "engine fzf-lua; the cursor on the b of abcd",
    },
    { expect = [[not pcall(require, "telescope")]], note = "no telescope in this editor" },

    { input = ":Emojis insert<CR>" },
    { wait = FZF_BUF .. " ~= nil", timeout = 15000, note = "fzf opens in a terminal" },
    { wait = FZF_TEXT .. [[:find("%d+/%d+") ~= nil]], timeout = 30000, note = "fzf lists the catalog" },
    { input = "warn" },
    { wait = FZF_TEXT .. [[:find("warning", 1, true) ~= nil]], timeout = 15000, note = "a name fragment finds it" },
    { input = "<Esc>", note = "cancelled" },
    { wait = FZF_BUF .. " == nil", timeout = 15000 },
    { expect = [[_G.text() == "abcd"]], note = "nothing inserted" },

    { lua = [[vim.cmd("stopinsert") vim.api.nvim_win_set_cursor(0, { 1, 1 })]] },
    { input = ":Emojis insert<CR>" },
    { wait = FZF_TEXT .. [[:find("%d+/%d+") ~= nil]], timeout = 30000 },
    { input = "käfer problem" },
    {
      wait = FZF_TEXT .. [[:find("%f[%d]1/%d+") ~= nil]],
      timeout = 15000,
      note = "one match left",
    },
    { input = "<CR>" },
    { wait = FZF_BUF .. " == nil and " .. [[_G.text() ~= "abcd"]], timeout = 15000, note = "fzf closes, the glyph is in" },
    { expect = [[_G.text() == "a🐛bcd"]], note = "inserted exactly at the cursor" },

    {
      lua = [[vim.cmd("stopinsert") _G.set("ä漢") vim.api.nvim_win_set_cursor(0, { 1, 2 })]],
      note = "Normal mode, the cursor on the 漢",
    },
    { input = "<F2>" },
    { wait = FZF_TEXT .. [[:find("%d+/%d+") ~= nil]], timeout = 15000 },
    { input = "käfer problem" },
    { wait = FZF_TEXT .. [[:find("%f[%d]1/%d+") ~= nil]], timeout = 15000 },
    { input = "<CR>" },
    { wait = FZF_BUF .. " == nil and " .. [[_G.text() ~= "ä漢"]], timeout = 15000 },
    { steady = 100 },
    { expect = [[_G.text() == "ä🐛漢"]] },

    {
      lua = [[vim.cmd("stopinsert") _G.set("ä漢") vim.api.nvim_win_set_cursor(0, { 1, 2 })]],
      note = "Visual mode: nothing is replaced",
    },
    { input = "v" },
    { wait = [[vim.fn.mode() == "v"]] },
    { input = "<F2>" },
    { wait = FZF_TEXT .. [[:find("%d+/%d+") ~= nil]], timeout = 15000 },
    { input = "käfer problem" },
    { wait = FZF_TEXT .. [[:find("%f[%d]1/%d+") ~= nil]], timeout = 15000 },
    { input = "<CR>" },
    { wait = FZF_BUF .. " == nil and " .. [[_G.text() ~= "ä漢"]], timeout = 15000 },
    { steady = 100 },
    { expect = [[_G.text() == "ä🐛漢"]] },

    {
      lua = [[vim.cmd("stopinsert") _G.set("ä漢") vim.api.nvim_win_set_cursor(0, { 1, 2 })]],
      note = "Insert mode goes on behind the glyph",
    },
    { input = "i" },
    { wait = [[vim.fn.mode() == "i"]] },
    { input = "<F2>" },
    { wait = FZF_TEXT .. [[:find("%d+/%d+") ~= nil]], timeout = 15000 },
    { input = "käfer problem" },
    { wait = FZF_TEXT .. [[:find("%f[%d]1/%d+") ~= nil]], timeout = 15000 },
    { input = "<CR>" },
    { wait = FZF_BUF .. " == nil and " .. [[_G.text() ~= "ä漢"]], timeout = 15000 },
    { wait = [[vim.fn.mode() == "i"]] },
    { input = "X" },
    { wait = [[_G.text():find("X", 1, true) ~= nil]] },
    { steady = 100 },
    { expect = [[_G.text() == "ä🐛X漢"]] },
    { input = "<Esc>" },
    {
      lua = [[if vim.g.fzf_lua_server then vim.fn.serverstop(vim.g.fzf_lua_server) end]],
      note = "the socket goes: the child editor is ended from outside and would leave it",
    },
  },
}
