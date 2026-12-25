-- Live check through a real terminal (engine "pty" of testing.nvim): `:Emojis insert` with the fzf-lua engine opens
-- fzf in a terminal of the editor, a query typed as terminal bytes finds the glyph, <CR> inserts it at the cursor, and
-- the terminal draws it two cells wide. Needs the fzf program and fzf-lua: without them a skip (so no `feature`: a
-- machine without fzf must not count against the catalog).
return {
  id = "emojis.insert-fzf",
  title = "emojis.nvim: :Emojis insert in fzf-lua's terminal finds a glyph and inserts it two cells wide",
  task = "testing.nvim/pty-engine-fuer-testblaetter-echtes-fzf-lazygit-zellbreite-i",
  engine = "pty",
  sizes = { { rows = 30, cols = 100 } },
  requires = {
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the fzf program is not on PATH" },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not beside this repository",
    },
    {
      lua = [[type(require("lib.nvim.pick").serves) == "function"]],
      reason = "this lib.nvim has no lib.nvim.pick.serves, the engine cannot be asked for",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      -- fzf-lua hands the editor's server to fzf's helper; on POSIX a pty child may only have one by a relative name
      -- (testing.nvim docs/SHEETS.md, Pty sheets), so fzf-lua gets a short one of its own, as in emojis-fzf.sheet.lua;
      -- the last step removes it
      if vim.fn.has("win32") == 0 then
        vim.g.fzf_lua_server = vim.fn.serverstart("/tmp/emojis-pty-fzf-" .. vim.fn.getpid())
      end
      require("emojis").setup({ picker = { engine = "fzf-lua", frecency = false } })
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "abcd" })
      vim.api.nvim_win_set_cursor(0, { 1, 1 })]],
      note = "one line, the cursor on the b",
    },
    { keys = ":Emojis insert<CR>", timeout = 10000 },
    { see = "Insert emoji>", timeout = 15000, note = "fzf runs in a terminal of the editor" },
    {
      keys = "fr\195\182hlich grinsen",
      note = "German terms with an umlaut, typed as terminal bytes; only one glyph has both words",
    },
    { see = "\240\159\152\128  grinning", timeout = 10000, note = "fzf found it" },
    { keys = "<CR>", timeout = 10000 },
    {
      wait = [[vim.api.nvim_get_current_line() == "a\240\159\152\128bcd"]],
      timeout = 10000,
      note = "fzf closed and the glyph is in at the cursor",
    },
    { cell = "a\240\159\152\128bcd", row = 1, col = 1 },
    { cell = "bcd", row = 1, col = 4, note = "the glyph takes cells 2 and 3" },
    {
      lua = [[if vim.g.fzf_lua_server then vim.fn.serverstop(vim.g.fzf_lua_server) end]],
      note = "the socket goes: the child editor is ended from outside and would leave it",
    },
  },
}
