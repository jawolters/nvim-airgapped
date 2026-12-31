# nixvim module - declares every plugin as a Nix package.
# nixvim generates a wrappedNeovim where each plugin's store path is wired
# into a lazy.nvim spec with `dir = <nix-store-path>`, so lazy.nvim never
# tries to clone anything from the internet.
{ pkgs, lib, ... }:
let
  # nvim-treesitter (main) only counts parsers found in its install_dir.
  # Merge the Nix-built grammars into one dir so it never compiles/downloads.
  # norg isn't packaged in nixpkgs (snacks.image lists it) - build it here.
  norgGrammar = pkgs.neovimUtils.grammarToPlugin (pkgs.tree-sitter.buildGrammar {
    language = "norg";
    version  = "unstable-2026";
    src = pkgs.fetchFromGitHub {
      owner = "nvim-neorg";
      repo  = "tree-sitter-norg";
      rev   = "d7edfaf89198aab652c7a1f0f818196efedaccfb";
      hash  = "sha256-ro80ju8x1B7Mqj7feykaAFgPB8oo/u4PqR6aqMpHoc0=";
    };
  });
  tsGrammars = pkgs.symlinkJoin {
    name  = "treesitter-grammars";
    paths = builtins.attrValues pkgs.vimPlugins.nvim-treesitter.grammarPlugins ++ [ norgGrammar ];
  };
  tsParsers = pkgs.linkFarm "treesitter-install" [
    { name = "parser";  path = "${tsGrammars}/parser"; }
    { name = "queries"; path = "${pkgs.vimPlugins.nvim-treesitter}/runtime/queries"; }
  ];
in
{
  # Do not set LD_LIBRARY_PATH (or anything else programs started from nvim
  # would inherit) for the sake of one plugin; see tests/spec.lua.
  extraConfigLuaPre = ''
    _G.airgap = dofile("${./lua/airgap.lua}")
    airgap.link_parsers("${tsParsers}")
  '';

  extraConfigLuaPost = ''
    airgap.restrict_extras()
  '';

  extraLuaPackages = ps: [ ps.jsregexp ];

  # -- Neovim binary ------------------------------------------------------
  package = pkgs.neovim-unwrapped;
  viAlias = true;
  vimAlias = true;

  # -- LazyVim globals ----------------------------------------------------
  globals = {
    mapleader = " ";
    maplocalleader = "\\";
  };

  opts = {
    number         = true;
    relativenumber = true;
    expandtab      = true;
    shiftwidth     = 2;
    tabstop        = 2;
    termguicolors  = true;
    undofile       = true;
    signcolumn     = "yes";
    updatetime     = 200;
    timeoutlen     = 300;
    splitright     = true;
    splitbelow     = true;
  };

  # -- Plugins (all fetched by Nix, no runtime downloads) -----------------
  # nixvim's `plugins.lazy` module installs each plugin to the Nix store
  # and passes `dir = <path>` to lazy.nvim, which skips any download.
  plugins.lazy = {
    enable = true;

    # LazyVim itself is a Lua library - import it so its default specs load.
    # nixpkgs.vimPlugins tracks LazyVim releases and pins them in flake.lock.
    plugins = with pkgs.vimPlugins; [
      # -- LazyVim distribution --------------------------------------------
      LazyVim

      # -- Colorschemes ----------------------------------------------------
      tokyonight-nvim
      vscode-nvim    # VS Code dark/light theme
      onedark-nvim   # Atom One Dark theme

      # -- Core LazyVim dependency (required at startup) -------------------
      snacks-nvim       # LazyVim uses Snacks for notifications, picker, dashboard, ...

      # -- UI --------------------------------------------------------------
      bufferline-nvim
      lualine-nvim
      neo-tree-nvim
      noice-nvim
      nui-nvim
      nvim-notify
      nvim-web-devicons
      mini-nvim          # mini.icons, mini.pairs, mini.ai, ...

      # -- Editor ----------------------------------------------------------
      telescope-nvim
      telescope-fzf-native-nvim
      flash-nvim
      gitsigns-nvim
      which-key-nvim
      indent-blankline-nvim
      trouble-nvim
      todo-comments-nvim
      persistence-nvim
      plenary-nvim

      # -- Treesitter ------------------------------------------------------
      # nixvim compiles parsers at build time (no parser downloads at runtime)
      nvim-treesitter.withAllGrammars
      nvim-treesitter-textobjects
      nvim-treesitter-context

      # -- LSP -------------------------------------------------------------
      nvim-lspconfig

      # -- Completion ------------------------------------------------------
      # blink.cmp is LazyVim's default completion engine since v14.
      # nvim-cmp and its sources are removed; blink.cmp has built-in LSP,
      # buffer, and path sources and its own luasnip integration.
      blink-cmp
      luasnip
      friendly-snippets

      # -- Formatting / Linting --------------------------------------------
      conform-nvim
      nvim-lint

      # -- Comments --------------------------------------------------------
      ts-comments-nvim    # LazyVim default: better comment strings per language

      # -- LazyVim core defaults (flagged Not Installed) -------------------
      catppuccin-nvim     # optional colorscheme referenced by LazyVim extras
      grug-far-nvim       # project-wide search & replace (replaced spectre)
      lazydev-nvim        # Lua development setup (replaced neodev.nvim)
      nvim-ts-autotag     # auto-close/rename HTML and JSX tags
      nvim-nio            # async library required by neotest

      # -- Python extra ----------------------------------------------------
      venv-selector-nvim  # Python venv picker (<leader>cv)

      # -- Git -------------------------------------------------------------
      diffview-nvim
      neogit
      vim-fugitive      # :G command, time-tested complement to neogit
      lazygit-nvim      # floating lazygit TUI (<leader>gg)

      # -- Perforce (only loaded if the host has p4) -----------------------
      vim-signify       # change markers in the sign column
      vim-vp4           # :Vp4Annotate, :Vp4Diff, :Vp4Filelog, :Vp4Edit, ...

      # -- Language: Python ------------------------------------------------
      nvim-dap-python   # DAP adapter - connects debugpy to nvim-dap

      # -- Language: C / C++ -----------------------------------------------
      clangd_extensions-nvim  # inlay hints, AST view, memory usage, ...
      cmake-tools-nvim        # :CMakeBuild/Run/Debug, target picker, CTest, overseer integration

      # -- Language: Go ----------------------------------------------------
      nvim-dap-go       # DAP adapter - connects delve to nvim-dap

      # -- DAP core (used by all language adapters above) ------------------
      nvim-dap
      nvim-dap-ui
      nvim-dap-virtual-text

      # -- Navigation ------------------------------------------------------
      harpoon2          # pin files, instant jump <leader>1-5
      marks-nvim        # marks/bookmarks shown in the sign column
      fzf-lua           # faster fuzzy finder (complement/alternative to telescope)

      # -- Editing ---------------------------------------------------------
      nvim-surround     # ys/cs/ds to add, change, delete surrounding chars
      yanky-nvim        # yank ring: cycle paste history with <p> / <P>
      refactoring-nvim  # extract function/variable, inline var (Python/Go/C++)

      # -- Testing ---------------------------------------------------------
      neotest           # unified test runner UI
      neotest-python    # pytest / unittest adapter
      neotest-golang    # go test adapter (LazyVim Go extra uses this, not neotest-go)
      # neotest for C++ (gtest) is not yet in nixpkgs - fetch manually if needed

      # -- Tasks / terminal ------------------------------------------------
      overseer-nvim     # task runner: run build/test commands, watch output
      toggleterm-nvim   # persistent floating/split terminals, send-to-REPL

      # -- LSP enhancements ------------------------------------------------
      inc-rename-nvim   # LSP rename with live preview in the command line

      # -- UI --------------------------------------------------------------
      render-markdown-nvim  # render headers/tables/code blocks inline

      # -- AI --------------------------------------------------------------
      codecompanion-nvim    # chat with ACP agents (opencode, ...) - agent binary not bundled
    ];

    settings = {
      # Air-gap settings: disable all network activity
      install.missing          = false;
      checker.enabled          = false;
      change_detection.enabled = false;
      rocks.enabled            = false;

      performance.reset_packpath = true;

      # Specs passed directly to nixvim's lazy setup call - no second
      # require("lazy").setup() needed, which avoids the "resourcing" warning.
      spec = [
        { "__unkeyed-1" = "LazyVim/LazyVim"; import = "lazyvim.plugins"; }

        # Debugging: <leader>d keys, :Dap* commands and the UI
        { import = "lazyvim.plugins.extras.dap.core"; }

        # Language extras - each activates LSP keymaps, formatters,
        # DAP launch configs and treesitter parsers for that language.
        { import = "lazyvim.plugins.extras.lang.python"; }
        { import = "lazyvim.plugins.extras.lang.clangd"; }
        { import = "lazyvim.plugins.extras.lang.go"; }
        { import = "lazyvim.plugins.extras.lang.cmake"; }

        # Testing - neotest UI and keymaps (<leader>t*)
        { import = "lazyvim.plugins.extras.test.core"; }

        # UI extras
        { import = "lazyvim.plugins.extras.util.mini-hipatterns"; }

        # LazyVim references each mini module as a separate plugin identifier
        # (echasnovski/mini.pairs, mini.ai, etc.) but they all live inside
        # the single mini-nvim store path.  These entries tell lazy.nvim where
        # to find each one without downloading anything.
        { "__unkeyed-1" = "nvim-mini/mini.pairs";      dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.ai";          dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.icons";       dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.bufremove";   dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.hipatterns";  dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.indentscope"; dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.surround";    dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.statusline";  dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.tabline";     dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.comment";     dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.move";        dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.notify";      dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.pick";        dir = "${pkgs.vimPlugins.mini-nvim}"; }
        { "__unkeyed-1" = "nvim-mini/mini.trailspace";  dir = "${pkgs.vimPlugins.mini-nvim}"; }

        { "__unkeyed-1" = "folke/ts-comments.nvim"; dir = "${pkgs.vimPlugins.ts-comments-nvim}"; }

        # blink.cmp - LazyVim's default completion engine since v14
        { "__unkeyed-1" = "saghen/blink.cmp";              dir = "${pkgs.vimPlugins.blink-cmp}"; }
        { "__unkeyed-1" = "catppuccin/nvim";               dir = "${pkgs.vimPlugins.catppuccin-nvim}"; }
        { "__unkeyed-1" = "MagicDuck/grug-far.nvim";       dir = "${pkgs.vimPlugins.grug-far-nvim}"; }
        { "__unkeyed-1" = "folke/lazydev.nvim";            dir = "${pkgs.vimPlugins.lazydev-nvim}"; }
        { "__unkeyed-1" = "windwp/nvim-ts-autotag";        dir = "${pkgs.vimPlugins.nvim-ts-autotag}"; }
        { "__unkeyed-1" = "nvim-neotest/nvim-nio";         dir = "${pkgs.vimPlugins.nvim-nio}"; }
        { "__unkeyed-1" = "linux-cultist/venv-selector.nvim"; dir = "${pkgs.vimPlugins.venv-selector-nvim}"; }
        { "__unkeyed-1" = "fredrikaverpil/neotest-golang"; dir = "${pkgs.vimPlugins.neotest-golang}"; }

        # mason-nvim-dap would try to download adapters
        { "__unkeyed-1" = "jay-babu/mason-nvim-dap.nvim"; enabled = false; }
        # "localhost" (the clangd extra's default) does not connect on RHEL
        { "__unkeyed-1" = "mfussenegger/nvim-dap";
          opts.__raw = ''function() require("dap").adapters.codelldb.host = "127.0.0.1" end''; }

        # lualine's symbols breadcrumb calls require("trouble").statusline() at
        # config time, before trouble's sources are on the rtp - load it eagerly.
        { "__unkeyed-1" = "folke/trouble.nvim"; lazy = false; }

        # mason can't download anything air-gapped; tools come from extraPackages
        { "__unkeyed-1" = "mason-org/mason.nvim";           enabled = false; }
        { "__unkeyed-1" = "mason-org/mason-lspconfig.nvim"; enabled = false; }

        # same position encoding for all clients (pyright + ruff)
        { "__unkeyed-1" = "neovim/nvim-lspconfig";
          opts.servers = {
            ruff.capabilities.general.positionEncodings = [ "utf-16" ];
            # drop compound filetypes nvim doesn't know (checkhealth vim.lsp)
            yamlls.filetypes = [ "yaml" ];
            gopls.filetypes  = [ "go" "gomod" "gowork" ];
            clangd.filetypes = [ "c" "cpp" "objc" "objcpp" "cuda" "proto" ];
          }; }

        { "__unkeyed-1" = "neovim/nvim-lspconfig";
          opts.__raw = ''
            function(_, opts)
              opts.servers.clangd.cmd = airgap.clangd_cmd(opts.servers.clangd.cmd)
            end''; }

        { "__unkeyed-1" = "folke/snacks.nvim";
          opts = {
            image.enabled = true;
            statuscolumn.enabled = true;
            picker.db.sqlite3_path = "${pkgs.sqlite.out}/lib/libsqlite3.so";
          }; }

        { "__unkeyed-1" = "Civitasv/cmake-tools.nvim";
          opts.__raw = ''
            function(_, opts)
              opts.cmake_command = airgap.cmake_command(vim.uv.cwd())
              -- never (re)configure a build directory behind the user's back
              opts.cmake_regenerate_on_save = false
              -- no compile_commands.json link in the source tree
              opts.cmake_compile_commands_options = { action = "lsp" }
              require("cmake-tools").compile_commands_from_lsp = airgap.restart_clangd
            end''; }

        { "__unkeyed-1" = "chentoast/marks.nvim"; event = "VeryLazy"; opts = { }; }

        { "__unkeyed-1" = "mhinz/vim-signify";
          cond.__raw = ''vim.fn.executable("p4") == 1'';
          event = [ "BufReadPre" "BufNewFile" ];
          # gitsigns already covers git
          init.__raw = ''function() vim.g.signify_skip = { vcs = { allow = { "perforce" } } } end''; }
        { "__unkeyed-1" = "ngemily/vim-vp4";
          cond.__raw = ''vim.fn.executable("p4") == 1'';
          lazy = false; }

        # AI chat over ACP. The agent is an external CLI found on PATH
        # (default: `opencode acp`); nothing is downloaded at runtime.
        { "__unkeyed-1" = "olimorris/codecompanion.nvim";
          cmd  = [ "CodeCompanion" "CodeCompanionChat" "CodeCompanionActions" "CodeCompanionCmd" ];
          keys = [
            { "__unkeyed-1" = "<leader>ac"; "__unkeyed-2" = "<cmd>CodeCompanionChat Toggle<cr>"; mode = [ "n" "v" ]; desc = "Toggle CodeCompanion chat"; }
            { "__unkeyed-1" = "<leader>aa"; "__unkeyed-2" = "<cmd>CodeCompanionActions<cr>";     mode = [ "n" "v" ]; desc = "CodeCompanion actions"; }
            { "__unkeyed-1" = "ga";         "__unkeyed-2" = "<cmd>CodeCompanionChat Add<cr>";    mode = "v";         desc = "Add selection to CodeCompanion chat"; }
          ];
          opts.interactions.chat.adapter = "opencode"; }

        { "__unkeyed-1" = "MeanderingProgrammer/render-markdown.nvim"; opts.latex.enabled = false; }
        { "__unkeyed-1" = "stevearc/overseer.nvim";
          opts.disable_template_modules = map (n: "^overseer%.template%.${n}$")
            [ "cargo" "cargo%-make" "composer" "deno" "devenv" "mage" "mise" "mix" "rake" "task" "tox" ];  }

        # User overrides from XDG_CONFIG_HOME/nvim/lua/plugins/.
        # Skipped when no such module exists, otherwise lazy.nvim reports
        # 'No specs found for module "plugins"' at every startup.
        { import = "plugins"; cond.__raw = "airgap.has_user_plugins"; }
      ];
    };
  };

  # -- Treesitter: all parsers compiled by Nix (no runtime downloads) -----
  plugins.treesitter = {
    enable   = true;
    settings = {
      highlight.enable = true;
      indent.enable    = true;
    };
  };

  # -- LSP servers installed via Nix (not Mason network download) ---------
  plugins.lsp = {
    enable = true;
    servers = {
      # General
      lua_ls.enable   = true;
      nil_ls.enable   = true;
      bashls.enable   = true;
      jsonls.enable   = true;
      yamlls.enable   = true;

      # Python - pyright for type-checking; ruff_lsp for fast lint+format
      pyright.enable  = true;
      ruff.enable     = true;   # ruff's built-in LSP server (replaces deprecated ruff-lsp)

      # C / C++ - clangd from clang-tools in extraPackages below
      clangd.enable    = true;
      neocmake.enable  = true;   # CMakeLists.txt LSP

      # Go - gopls is the official language server
      gopls.enable    = true;
    };
  };

  # -- Extra runtime dependencies available on $PATH inside nvim ----------
  # Split by role. Editor tools go in front of the host PATH: nvim needs these
  # exact versions.
  extraPackages = with pkgs; [
    # -- General formatters / linters --------------------------------------
    stylua
    pkgs.nixfmt
    prettier
    shellcheck
    shfmt

    # -- Language servers and helpers --------------------------------------
    pyright                         # LSP binary (also referenced by plugins.lsp)
    ruff                            # fast linter + formatter (replaces black/isort/flake8)
    python3Packages.debugpy         # DAP backend for nvim-dap-python
    clang-tools                     # provides clangd + clang-format + clang-tidy
    neocmakelsp                     # LSP binary for CMakeLists.txt (used by extras.lang.cmake)
    gopls                           # LSP binary
    gofumpt                         # stricter gofmt (used by conform-nvim)
    gotools                         # provides goimports, godoc, etc.
    vscode-extensions.vadimcn.vscode-lldb.adapter  # codelldb for DAP
    tree-sitter                     # nvim-treesitter (main) requires the CLI; LazyVim would otherwise try mason

    # -- Used by plugins ---------------------------------------------------
    lazygit                         # TUI, opened by lazygit-nvim plugin
    fzf                             # fzf binary used by fzf-lua
    bat                             # syntax-highlighted file preview in fzf-lua
    ripgrep
    fd
    ast-grep
    chafa
    viu
    ueberzugpp
    mermaid-cli
    imagemagick
    ghostscript
    tectonic
  ];

  # nixvim adds git and go on its own, in front; put them behind the host's as well
  dependencies.git.packageFallback = true;
  dependencies.go.packageFallback = true;

  # Project tools go behind the host PATH: builds and the terminal must use the
  # host's toolchain, these are only a fallback for hosts without one.
  # p4 is not in nixpkgs and always comes from the host.
  extraPackagesAfter = with pkgs; [
    gcc                             # also the fallback for compiling parsers
    gnumake
    cmake
    just
    bear                            # generates compile_commands.json from make/cmake invocations
    lldb
    delve                           # DAP backend for nvim-dap-go
    python3
    nodejs
    git
    fish                            # fish_indent for conform
    gnutar
    gzip
    unzip
    curl
  ];

}
