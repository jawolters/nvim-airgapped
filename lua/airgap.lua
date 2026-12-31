-- Runtime helpers of the bundle, loaded from neovim-module.nix as _G.airgap.
local M = {}

local function warn(msg)
  vim.schedule(function()
    vim.notify(msg, vim.log.levels.WARN, { title = "nvim-airgapped" })
  end)
end

-- Link the Nix-built parsers/queries into nvim-treesitter's install dir.
-- An empty real directory (left by an earlier nvim) is replaced; a non-empty
-- one is the user's data, so only warn.
function M.link_parsers(store)
  local site = vim.fn.stdpath("data") .. "/site"
  vim.fn.mkdir(site, "p")
  for _, d in ipairs({ "parser", "queries" }) do
    local dst = site .. "/" .. d
    local st = vim.uv.fs_lstat(dst)
    if st and st.type == "link" then
      vim.uv.fs_unlink(dst)
    elseif st and st.type == "directory" then
      vim.uv.fs_rmdir(dst) -- fails unless empty
    end
    if not vim.uv.fs_lstat(dst) then
      vim.uv.fs_symlink(store .. "/" .. d, dst)
    else
      warn(dst .. " is not empty and hides the bundled tree-sitter " .. d .. ". Move it away to use them.")
    end
  end
end

-- True if the user has a lua/plugins module at all.
function M.has_user_plugins()
  local find = vim.api.nvim_get_runtime_file
  return #find("lua/plugins.lua", false) > 0
    or #find("lua/plugins/*.lua", false) > 0
    or #find("lua/plugins/*/init.lua", false) > 0
end

-- cmake-tools ignores the preset field cmakeExecutable. Use it if the presets
-- of the project name exactly one, else the cmake on PATH (the host's).
-- ponytail: read once from the start directory, no inherits/per-preset
-- resolution; drop when cmake-tools supports cmakeExecutable itself.
function M.cmake_command(dir)
  local found = {}
  for _, name in ipairs({ "CMakePresets.json", "CMakeUserPresets.json" }) do
    local f = io.open(dir .. "/" .. name)
    if f then
      local ok, json = pcall(vim.json.decode, f:read("*a"))
      f:close()
      for _, p in ipairs(ok and type(json) == "table" and json.configurePresets or {}) do
        if p.cmakeExecutable then
          found[(p.cmakeExecutable:gsub("%${sourceDir}", function() return dir end))] = true
        end
      end
    end
  end
  local exe = next(found)
  return exe and not next(found, exe) and exe or "cmake"
end

-- cmake-tools' "lsp" mode hands clangd the build directory of the selected
-- preset, so nothing is written into the source tree. Its own wiring is for
-- APIs this Neovim no longer has (on_new_config, :LspRestart).
function M.clangd_cmd(base)
  return function(dispatchers, config)
    local cmd = vim.list_extend({}, base)
    local cmake = package.loaded["cmake-tools"]
    local build = cmake and cmake.get_build_directory()
    build = build and tostring(build)
    -- without a database there, leave clangd to its own search
    if build and vim.uv.fs_stat(build .. "/compile_commands.json") then
      cmd[#cmd + 1] = "--compile-commands-dir=" .. build
    end
    return vim.lsp.rpc.start(cmd, dispatchers, {
      cwd = config.cmd_cwd,
      env = config.cmd_env,
      detached = config.detached,
    })
  end
end

-- Called by cmake-tools after every successful configure.
function M.restart_clangd()
  if #vim.lsp.get_clients({ name = "clangd" }) > 0 then
    vim.cmd("lsp restart clangd")
  end
end

-- An extra is usable only if the image contains every plugin it needs.
-- Enabling any other one installs nothing but still applies its "disabled"
-- entries (nvim-cmp switches blink.cmp off, for example).
function M.extra_usable(extra)
  local config = require("lazy.core.config")
  for _, name in ipairs(extra.plugins) do
    -- mason is disabled on purpose; extras only use it to fetch tools
    if not name:match("^mason") then
      local p = config.spec.plugins[name]
      if not vim.uv.fs_stat(p and p.dir or (config.options.dev.path .. "/" .. name)) then
        return false
      end
    end
  end
  return true
end

-- Limit :LazyExtras to usable extras and warn about unusable enabled ones.
function M.restrict_extras()
  local extras = require("lazyvim.util.extras")
  local get = extras.get
  extras.get = function()
    return vim.tbl_filter(function(e)
      return e.enabled or M.extra_usable(e) -- enabled ones stay, to be switched off
    end, get())
  end

  -- only look at the enabled ones: get() loads every extra, too much for startup
  local enabled = LazyVim.config.json.data.extras
  if #enabled > 0 then
    extras.state = extras.state or require("lazy.core.config").spec.modules
    local broken = {}
    for _, modname in ipairs(enabled) do
      local ok, e = pcall(extras.get_extra, extras.sources[1], modname)
      if ok and not M.extra_usable(e) then
        broken[#broken + 1] = e.name
      end
    end
    if #broken > 0 then
      warn("Extras need plugins that are not in the image, disable them in :LazyExtras: " .. table.concat(broken, ", "))
    end
  end
end

return M
