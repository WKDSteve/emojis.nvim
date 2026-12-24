-- TESTS/search_files_spec.lua — which file cwd clear/replace changes, and which bytes of it.

return function(H)
  local eq = H.eq
  local search = require("emojis.search")
  require("emojis.config").setup({})

  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")

  ---@param name string
  ---@param bytes string
  ---@return string path
  local function put(name, bytes)
    local path = dir .. "/" .. name
    local fd = assert(io.open(path, "wb"))
    fd:write(bytes)
    fd:close()
    return path
  end
  ---@param path string
  ---@return string
  local function bytes_of(path)
    local fd = assert(io.open(path, "rb"))
    local bytes = fd:read("*a")
    fd:close()
    return bytes
  end
  ---@param path string
  local function clear(path)
    H.notices(function()
      search.apply_across_files("clear", { path .. ":1:x" }, function()
        return 1
      end)
    end)
  end

  -- the name is a name, not a pattern
  do
    local listed = put("note[12].md", "a 🚀 b\n")
    local other = put("note1.md", "keep 🚀 this\n")
    vim.cmd("edit " .. vim.fn.fnameescape(other))
    local buf = vim.api.nvim_get_current_buf()
    clear(listed)
    eq(bytes_of(other), "keep 🚀 this\n", "files: an open file whose name the listed one matches stays as it is")
    eq(bytes_of(listed), "a b\n", "files: the listed file is the one that changes")
    vim.api.nvim_buf_delete(buf, { force = true })
  end

  -- only the emoji goes, every other byte stays
  for what, case in pairs({
    ["CRLF line ends"] = { "a 🚀 b\r\nc\r\n", "a b\r\nc\r\n" },
    ["a missing final newline"] = { "a 🚀 b", "a b" },
    ["a BOM"] = { "\239\187\191a 🚀 b\n", "\239\187\191a b\n" },
    ["a plain file"] = { "a 🚀 b\n\n", "a b\n\n" },
  }) do
    local path = put("bytes.txt", case[1])
    clear(path)
    eq(bytes_of(path), case[2], "files: " .. what .. " is kept")
  end

  -- a file that cannot be renamed over (open in another program, on Windows) is written in place
  do
    local path = put("open.txt", "a 🚀 b\r\n")
    local mutate = require("lib.nvim.cross.fs.mutate")
    local real = mutate.rename_file
    mutate.rename_file = function()
      return false, "EPERM: operation not permitted"
    end
    local fine = pcall(clear, path)
    mutate.rename_file = real
    eq(fine, true, "files: a refused rename raises nothing")
    eq(bytes_of(path), "a b\r\n", "files: a file that is open elsewhere is written in place")
    eq(#vim.fn.glob(path .. ".*", false, true), 0, "files: and no temp file stays")
  end

  -- a write-protected file stays (Windows has no such mode bits; root may write anyway)
  if vim.fn.has("win32") == 0 then
    local path = put("protected.txt", "a 🚀 b\n")
    vim.fn.setfperm(path, "r--r--r--")
    if vim.fn.filewritable(path) == 0 then
      clear(path)
      eq(bytes_of(path), "a 🚀 b\n", "files: a write-protected file is not replaced")
    end
  end

  vim.fn.delete(dir, "rf")
end
