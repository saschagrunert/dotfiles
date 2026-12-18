-- Loads the core config modules without plugins and checks their helpers.
-- Run from the repository root: nvim --headless -u NONE -i NONE -l nvim/tests/config.lua

local root = vim.fs.abspath("nvim")
vim.opt.rtp:prepend(root)

-- Keep data (undo, backups) and the compiled word lists out of the real dirs
local tmp = vim.fn.tempname()
for _, var in ipairs({ "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME" }) do
  vim.env[var] = tmp .. "/" .. var:lower()
end
local spelldir = vim.fn.stdpath("config") .. "/spell"
vim.fn.mkdir(spelldir, "p")
local add = spelldir .. "/test.add"
local spl = add .. ".spl"
vim.fn.writefile({ "nvimtestword" }, add)

local notices = {}
vim.notify = function(message)
  table.insert(notices, message)
end

for _, module in ipairs({ "config.options", "config.keymaps", "config.autocmds", "config.commands" }) do
  local ok, err = pcall(require, module)
  assert(ok, module .. " failed to load: " .. tostring(err))
end
local commands = require("config.commands")

-- Spell word lists
local function mtime(path)
  local stat = assert(vim.uv.fs_stat(path), path .. " is missing")
  return stat.mtime.sec + stat.mtime.nsec / 1e9
end
local function reload_options()
  package.loaded["config.options"] = nil
  require("config.options")
end
assert(vim.uv.fs_stat(spl), "A missing .add.spl should be compiled at startup")
vim.uv.fs_utime(add, 1000, 1000)
vim.uv.fs_utime(spl, 2000, 2000)
reload_options()
assert(mtime(spl) == 2000, "An up to date .add.spl must not be rebuilt")
vim.uv.fs_utime(add, 3000, 3000)
reload_options()
assert(mtime(spl) > 3000, "A stale .add.spl should be rebuilt")
print("Spell checks passed")

-- Keymaps
assert(vim.fn.maparg("<leader>e", "n") ~= "", "<leader>e should not depend on an LSP client")

-- Quickfix and location list toggle
local function find_list_win(loclist)
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local info = vim.fn.getwininfo(win)[1]
    if info.quickfix == 1 and info.loclist == (loclist and 1 or 0) then
      return win
    end
  end
end

vim.fn.setqflist({ { filename = "a", lnum = 1, text = "qf" } })
commands.toggle_list("c")
assert(find_list_win(false), "toggle_list should open the quickfix list")
vim.cmd("wincmd p")
commands.toggle_list("c")
assert(not find_list_win(false), "toggle_list should close the quickfix list")

local first = vim.api.nvim_get_current_win()
vim.fn.setloclist(first, { { filename = "a", lnum = 1, text = "first" } })
commands.toggle_list("l")
local first_list = vim.fn.getloclist(first, { winid = 0 }).winid
assert(first_list ~= 0, "toggle_list should open the location list")
vim.api.nvim_set_current_win(first)
vim.cmd("vsplit")
local second = vim.api.nvim_get_current_win()
vim.fn.setloclist(second, {}, "f")
vim.fn.setloclist(second, { { filename = "b", lnum = 1, text = "second" } })
commands.toggle_list("l")
assert(vim.fn.getloclist(second, { winid = 0 }).winid ~= 0, "Another window's location list must not block opening")
assert(vim.api.nvim_win_is_valid(first_list), "Opening a location list must keep the other one")
vim.api.nvim_set_current_win(second)
commands.toggle_list("l")
assert(vim.fn.getloclist(second, { winid = 0 }).winid == 0, "toggle_list should close the location list")
assert(vim.api.nvim_win_is_valid(first_list), "Closing a location list must keep the other one")
vim.cmd("only")
vim.fn.setqflist({}, "f")
print("List toggle checks passed")

-- Buffer helpers
local function listed()
  local bufs = vim.tbl_filter(function(b)
    return vim.bo[b].buflisted
  end, vim.api.nvim_list_bufs())
  table.sort(bufs)
  return bufs
end
local function new_buf(name)
  vim.cmd("badd " .. name)
  return vim.fn.bufnr(name)
end

-- options.lua sets confirm, which would prompt for the modified buffer
vim.o.confirm = false
vim.cmd("enew")
local current = vim.api.nvim_get_current_buf()
new_buf("one")
local modified = new_buf("two")
vim.bo[modified].modified = true
commands.buf_only(false)
assert(vim.deep_equal(listed(), { current, modified }), "buf_only should keep the current and modified buffers")
commands.buf_only(true)
assert(vim.deep_equal(listed(), { current }), "buf_only! should delete modified buffers too")

local shown = new_buf("shown")
local hidden = new_buf("hidden")
vim.cmd("vsplit")
vim.api.nvim_win_set_buf(0, shown)
commands.wipeout(false)
assert(vim.api.nvim_buf_is_valid(shown) and vim.api.nvim_buf_is_valid(current), "wipeout should keep visible buffers")
assert(not vim.api.nvim_buf_is_valid(hidden), "wipeout should wipe hidden buffers")
vim.cmd("only")
print("Buffer helper checks passed")

-- File runners pass the full path to :! escaped, so %, # and ! stay literal
-- and a leading dash is not read as an option
local ran = {}
local cmd = vim.cmd
local function run(name, ft)
  ran = {}
  vim.cmd("enew")
  vim.api.nvim_buf_set_name(0, name)
  vim.bo.filetype = ft
  vim.cmd = function(c)
    table.insert(ran, c)
  end
  local ok, err = pcall(vim.fn.maparg("<leader>R", "n", false, true).callback)
  vim.cmd = cmd
  assert(ok, err)
  return ran[#ran]
end
vim.fn.mkdir(tmp .. "/run", "p")
-- Real path, relative names expand from the physical cwd
local dir = assert(vim.uv.fs_realpath(tmp .. "/run"))
assert(not dir:find("['%%#!\\]"), "The temp dir should need no escaping: " .. dir)
local cwd = vim.fn.getcwd()
-- Relative names, so the runners must expand them
vim.fn.chdir(dir)
local sh = run("a%b #c!d e.sh", "sh")
local want = "!sh '" .. dir .. [[/a\%b \#c\!d e.sh']]
assert(sh == want, ("The shell runner should escape %%, # and !, got %q"):format(sh))
local py = run("-dash.py", "python")
want = "!python '" .. dir .. "/-dash.py'"
assert(py == want, ("The python runner should pass the full path, got %q"):format(py))
vim.fn.chdir(cwd)
local c = run(dir .. "/c%x #y!.c", "c")
local bin = "'" .. dir .. [[/c\%x \#y\!']]
want = "!cc -o " .. bin .. " -Wall -std=c99 '" .. dir .. [[/c\%x \#y\!.c' && ]] .. bin
assert(c == want, ("The C runner should escape the paths and run the binary, got %q"):format(c))
print("Runner checks passed")

assert(#notices > 0, "Buffer helpers should report what they did")
vim.fn.delete(tmp, "rf")
print("Config checks passed")
vim.cmd("qa!")
