-- Checks that every LSP server, formatter and linter the config enables is on
-- PATH. Needs the plugins installed by lazy.nvim, so it is for local use only.
-- Run from the repository root: nvim --headless -u NONE -i NONE -l nvim/tests/tools.lua

local lazy = vim.fn.stdpath("data") .. "/lazy/"
for _, plugin in ipairs({ "nvim-lspconfig", "conform.nvim", "nvim-lint" }) do
  assert(vim.uv.fs_stat(lazy .. plugin), plugin .. " is not installed in " .. lazy)
  vim.opt.rtp:append(lazy .. plugin)
end

local missing = {}
local function check(kind, name, cmd)
  if type(cmd) == "table" then
    cmd = cmd[1]
  end
  if type(cmd) ~= "string" then
    print(("skip %s %s: command is computed at runtime"):format(kind, name))
  elseif vim.fn.executable(cmd) == 1 then
    print(("ok   %s %s: %s"):format(kind, name, cmd))
  else
    table.insert(missing, ("%s %s: %s"):format(kind, name, cmd))
  end
end

local function spec(name)
  return dofile("nvim/lua/plugins/" .. name .. ".lua")[1]
end

-- LSP servers, captured from vim.lsp.enable()
local servers = {}
local enable = vim.lsp.enable
vim.lsp.enable = function(names)
  vim.list_extend(servers, type(names) == "table" and names or { names })
end
spec("lsp").config()
vim.lsp.enable = enable
assert(#servers > 0, "No LSP servers found, the capture of vim.lsp.enable() broke")
-- Some configs build the command in a function, so capture what it would start
local function lsp_cmd(cmd)
  if type(cmd) ~= "function" then
    return cmd
  end
  local start, started = vim.lsp.rpc.start, nil
  vim.lsp.rpc.start = function(c)
    started = c
  end
  pcall(cmd, {}, {})
  vim.lsp.rpc.start = start
  return started
end
for _, name in ipairs(servers) do
  check("lsp", name, lsp_cmd((vim.lsp.config[name] or {}).cmd))
end

-- Formatters
local format = spec("format")
local conform = require("conform")
conform.setup(format.opts)
local formatters = {}
for _, names in pairs(format.opts.formatters_by_ft) do
  for _, name in ipairs(names) do
    formatters[name] = true
  end
end
assert(next(formatters), "No formatters found in formatters_by_ft")
for _, name in ipairs(vim.tbl_keys(formatters)) do
  local info = conform.get_formatter_info(name)
  check("formatter", name, info.command)
end

-- Linters
spec("lint").config()
local lint = require("lint")
local linters = {}
for _, names in pairs(lint.linters_by_ft) do
  for _, name in ipairs(names) do
    linters[name] = true
  end
end
assert(next(linters), "No linters found in linters_by_ft")
for _, name in ipairs(vim.tbl_keys(linters)) do
  local linter = lint.linters[name]
  if type(linter) == "function" then
    linter = linter()
  end
  local cmd = linter.cmd
  if type(cmd) == "function" then
    cmd = cmd()
  end
  check("linter", name, cmd)
  -- `env -C dir tool ...`: check the tool too, the first plain string argument
  -- after the directory, and that env supports -C
  if cmd == "env" then
    local args, tool = linter.args or {}, nil
    local i = 1
    while i <= #args do
      local arg = args[i]
      if arg == "-C" then
        i = i + 1
      elseif type(arg) == "string" and arg:sub(1, 1) ~= "-" then
        tool = arg
        break
      end
      i = i + 1
    end
    assert(tool, "linter " .. name .. ": env without a command")
    check("linter", name, tool)
    if vim.fn.executable("env") == 1 and vim.system({ "env", "-C", "/", "true" }):wait().code ~= 0 then
      table.insert(missing, ("linter %s: env without -C support"):format(name))
    end
  end
end

if #missing > 0 then
  io.stderr:write("Missing tools:\n  " .. table.concat(missing, "\n  ") .. "\n")
  vim.cmd("cquit 1")
end
print("All tools found")
vim.cmd("qa!")
