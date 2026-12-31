-- Behaviour tests, run inside the built nvim by tests/run.sh.
-- Each block guards a class of bug, not one instance of it.
local scenario = vim.env.SCENARIO
local failed = 0

local function check(name, fn)
  local ok, err = pcall(fn)
  if not ok then failed = failed + 1 end
  io.stdout:write((ok and "ok   " or "FAIL ") .. scenario .. ": " .. name .. (ok and "" or "\n     " .. tostring(err)) .. "\n")
end

local function eq(got, want, what)
  assert(vim.deep_equal(got, want), ("%s: got %s, want %s"):format(what or "value", vim.inspect(got), vim.inspect(want)))
end

vim.api.nvim_exec_autocmds("UIEnter", {}) -- headless: triggers lazy's VeryLazy
vim.wait(2000, function() return false end)

local lazy = require("lazy.core.config")
local data = vim.fn.stdpath("data")

local function notifications()
  local out = {}
  for _, n in ipairs(Snacks.notifier.get_history()) do
    if n.level == "warn" or n.level == "error" then out[#out + 1] = n.msg end
  end
  return table.concat(out, "\n") .. "\n" .. vim.api.nvim_exec2("messages", { output = true }).output
end

local function is_link(path)
  return (vim.uv.fs_lstat(path) or {}).type == "link"
end

if scenario == "clean" then
  check("starts without warnings or errors", function()
    local text = vim.trim(notifications())
    assert(not text:lower():match("warn") and not text:match("E%d+:") and not text:match("[Ee]rror") and not text:match("No specs found"), text)
    eq(vim.v.errmsg, "", "v:errmsg")
  end)

  -- environment inherited by terminals, builds and tools
  check("library search path of the host is untouched", function()
    for _, var in ipairs({ "LD_LIBRARY_PATH", "LD_PRELOAD" }) do
      eq(vim.env[var], vim.env["HOST_" .. var], var)
    end
  end)

  check("host project tools win over the bundled ones", function()
    for tool in vim.env.HOST_TOOLS:gmatch("%S+") do
      eq(vim.fn.exepath(tool), vim.env.HOST_BIN .. "/" .. tool, tool)
    end
  end)

  check("editor tools are on PATH", function()
    for _, tool in ipairs({ "clangd", "pyright-langserver", "ruff", "gopls", "rg", "fd", "lazygit", "codelldb", "debugpy-adapter", "tree-sitter" }) do
      assert(vim.fn.executable(tool) == 1, tool .. " missing")
    end
  end)

  check("empty parser directory of an old install is replaced", function()
    assert(is_link(data .. "/site/parser"), "parser is not a link")
    assert(is_link(data .. "/site/queries"), "queries is not a link")
    vim.cmd.edit(vim.env.HOME .. "/t.cpp")
    assert(vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()], "tree-sitter highlighting inactive")
  end)

  check("sqlite loads without LD_LIBRARY_PATH", function()
    require("snacks.picker.util.db").new(vim.env.HOME .. "/db.sqlite", "number"):close()
  end)

  check("every enabled plugin is in the image and loads", function()
    local names = {}
    for name, p in pairs(lazy.plugins) do
      assert(vim.uv.fs_stat(p.dir), name .. " is not in the image: " .. p.dir)
      names[#names + 1] = name
    end
    table.sort(names)
    for _, name in ipairs(names) do
      require("lazy").load({ plugins = { name } })
    end
    local text = notifications()
    assert(not text:match("Failed") and not text:match("E%d+:"), text)
  end)

  check("debugging, agent chat and bookmarks are reachable", function()
    for _, lhs in ipairs({ "<leader>db", "<leader>dc", "<leader>du", "<leader>ac" }) do
      assert(vim.fn.maparg(lhs, "n") ~= "", lhs .. " unmapped")
    end
    for _, cmd in ipairs({ "DapContinue", "CodeCompanionChat", "MarksListBuf", "LazyExtras" }) do
      eq(vim.fn.exists(":" .. cmd), 2, ":" .. cmd)
    end
    eq(require("dap").adapters.codelldb.host, "127.0.0.1", "codelldb host")
    assert(vim.fn.sign_getdefined("DapBreakpoint")[1], "dap.core setup did not run")
    vim.cmd("CodeCompanionChat")
    local text = notifications()
    assert(not text:match("[Ee]rror"), text)
  end)

  check("cmake-tools never reconfigures on save", function()
    eq(require("cmake-tools.const").cmake_regenerate_on_save, false)
  end)

  check("perforce plugins stay off without p4", function()
    eq(lazy.plugins["vim-vp4"], nil)
    eq(lazy.plugins["vim-signify"], nil)
  end)

  check("every offered extra is usable", function()
    local names = {}
    for _, e in ipairs(require("lazyvim.util.extras").get()) do
      names[e.name] = true
      assert(e.enabled or airgap.extra_usable(e), e.name)
    end
    assert(names["dap.core"] and names["lang.python"], "usable extras are hidden")
    assert(not names["coding.nvim-cmp"] and not names["ai.avante"], "unusable extras are offered")
  end)

elseif scenario == "user" then
  check("user plugin specs are imported", function()
    eq(vim.g.user_plugin_loaded, true)
  end)

  check("non-empty parser directory is kept and reported", function()
    assert(vim.uv.fs_stat(data .. "/site/queries/mine"), "user data removed")
    assert(notifications():match("is not empty"), notifications())
  end)

  check("enabled but unusable extra is reported", function()
    assert(notifications():match("coding%.nvim%-cmp"), notifications())
  end)

  check("cmakeExecutable of the presets is used", function()
    require("lazy").load({ plugins = { "cmake-tools.nvim" } })
    eq(require("cmake-tools.const").cmake_command, vim.uv.cwd() .. "/my-cmake")
  end)

  check("perforce plugins load when p4 is there", function()
    vim.cmd.edit(vim.env.HOME .. "/t.txt")
    for _, cmd in ipairs({ "SignifyToggle", "Vp4Annotate", "Vp4Filelog", "Vp4Describe", "Vp4Diff" }) do
      eq(vim.fn.exists(":" .. cmd), 2, ":" .. cmd)
    end
  end)

elseif scenario == "presets" or scenario == "presets-reopen" then
  vim.cmd.edit("main.cpp")
  local buf = vim.api.nvim_get_current_buf()

  -- main.cpp has one undeclared identifier per preset, so the diagnostic
  -- tells which compile_commands.json clangd read
  local function clangd_sees(preset)
    local ok = vim.wait(60000, function()
      for _, d in ipairs(vim.diagnostic.get(buf)) do
        if d.message:find("in_" .. preset) then return true end
      end
      return false
    end, 100)
    assert(ok, "want " .. preset .. ", got " .. vim.inspect(vim.tbl_map(function(d) return d.message end, vim.diagnostic.get(buf))))
  end

  local function select(preset)
    require("lazy").load({ plugins = { "cmake-tools.nvim" } })
    vim.ui.select = function(_, _, cb) cb(preset) end
    vim.cmd("CMakeSelectConfigurePreset")
    vim.api.nvim_set_current_buf(buf)
    clangd_sees(preset)
  end

  if scenario == "presets" then
    for _, preset in ipairs({ "debug", "release", "debug", "release" }) do
      check("clangd follows the switch to " .. preset, function() select(preset) end)
    end
  else
    check("selected preset is still used after reopening nvim", function() clangd_sees("release") end)
  end

  check("nothing is linked or copied into the source tree", function()
    eq(vim.uv.fs_lstat("compile_commands.json"), nil)
    eq(vim.v.errmsg, "", "v:errmsg")
  end)

elseif scenario == "debug" then
  check("breakpoint is hit, call stack and variables are readable", function()
    vim.fn.writefile({ "int main() {", "  int answer = 42;", "  return answer - 42;", "}" }, "main.cpp")
    local out = vim.fn.system({ "g++", "-g", "-O0", "main.cpp", "-o", "prog" })
    eq(vim.v.shell_error, 0, out)
    require("lazy").load({ plugins = { "nvim-dap" } })
    local dap = require("dap")
    vim.cmd.edit("main.cpp")
    vim.api.nvim_win_set_cursor(0, { 3, 0 })
    dap.toggle_breakpoint()
    local frame
    dap.listeners.after.stackTrace.test = function(_, _, res) frame = res and res.stackFrames[1] end
    dap.run({ type = "codelldb", request = "launch", name = "t", program = vim.fn.getcwd() .. "/prog", cwd = vim.fn.getcwd() })
    assert(vim.wait(60000, function() return frame ~= nil end, 100), "never stopped\n" .. notifications())
    eq(frame.line, 3, "stopped line")
    dap.terminate()
  end)
end

vim.cmd(failed == 0 and "qa!" or "cq!")
