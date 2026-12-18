local severities = {
  error = vim.diagnostic.severity.ERROR,
  warning = vim.diagnostic.severity.WARN,
  refactor = vim.diagnostic.severity.INFO,
  convention = vim.diagnostic.severity.HINT,
}

-- Whether a //go:build line before the package clause excludes the file
local function build_ignored(bufnr)
  for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, 50, false)) do
    if line:match("^package%s") then
      return false
    elseif line:match("^//go:build%s") and line:match("%f[%w]ignore%f[%W]") then
      return true
    end
  end
  return false
end

-- golangci-lint v2. The bundled definition runs `golangci-lint version` and
-- `go env GOMOD` (in nvim's cwd, not the file's) when it loads, so it blocks
-- startup and lints single files of a module, which gives false typecheck errors.
-- It loads packages relative to the module root, so run it there with env -C:
-- nvim-lint's cwd option does a global :cd, which drops :lcd and :tcd.
-- A function, so the buffer path is resolved once per run.
local function golangcilint()
  local bufnr = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(bufnr)
  -- Go resolves symlinks in the module root, so use the real path throughout.
  -- env -C keeps the inherited $PWD, which can make Go report symlinked paths.
  local file = vim.uv.fs_realpath(name) or vim.fs.normalize(vim.fs.abspath(name))
  local dir = vim.fs.dirname(file)
  local root = vim.fs.root(file, "go.mod")
  -- Lint the whole package so names from its other files resolve, as a
  -- relative pattern since absolute ones break through symlinks. A file
  -- outside a module has no package to load, and a package of files excluded
  -- by build constraints loads no files, so lint those files on their own.
  local target = file
  if root and not build_ignored(bufnr) then
    target = "./" .. vim.fs.relpath(root, dir)
  end
  return {
    cmd = "env",
    append_fname = false,
    stream = "stdout",
    args = {
      "-C",
      root or dir,
      "golangci-lint",
      "run",
      "--output.json.path=stdout",
      -- Overwrite outputs possibly set in .golangci.yml
      "--output.text.path=",
      "--output.tab.path=",
      "--output.html.path=",
      "--output.checkstyle.path=",
      "--output.code-climate.path=",
      "--output.junit-xml.path=",
      "--output.teamcity.path=",
      "--output.sarif.path=",
      "--issues-exit-code=0",
      "--show-stats=false",
      "--path-mode=abs",
      target,
    },
    parser = function(output)
      local ok, decoded = pcall(vim.json.decode, output)
      if not ok or type(decoded) ~= "table" or type(decoded.Issues) ~= "table" then
        return {}
      end
      local diagnostics = {}
      for _, item in ipairs(decoded.Issues) do
        local path = item.Pos.Filename
        -- Only this buffer's findings, the package run reports all its files.
        -- gopls reports typecheck errors already, and on the wrong line.
        if item.FromLinter ~= "typecheck" and (vim.fs.normalize(path) == file or vim.uv.fs_realpath(path) == file) then
          local lnum = math.max(item.Pos.Line - 1, 0)
          local col = math.max(item.Pos.Column - 1, 0)
          table.insert(diagnostics, {
            lnum = lnum,
            col = col,
            end_lnum = lnum,
            end_col = col,
            severity = severities[item.Severity] or vim.diagnostic.severity.WARN,
            source = item.FromLinter,
            message = item.Text,
          })
        end
      end
      return diagnostics
    end,
  }
end

return {
  {
    "mfussenegger/nvim-lint",
    event = { "BufReadPre", "BufNewFile" },
    config = function()
      local lint = require("lint")
      lint.linters.golangcilint = golangcilint
      -- No shellcheck: bashls already runs it
      lint.linters_by_ft = {
        go = { "golangcilint" },
        nix = { "statix" },
        python = { "ruff" },
        yaml = { "yamllint" },
      }

      -- Lint on open and after every write (also covers new files once saved)
      vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost" }, {
        group = vim.api.nvim_create_augroup("Lint", { clear = true }),
        callback = function()
          lint.try_lint(nil, {
            -- env would report a missing golangci-lint as its own exit code 127
            filter = function(linter)
              return linter.name ~= "golangcilint" or vim.fn.executable("golangci-lint") == 1
            end,
          })
        end,
      })
    end,
  },
}
