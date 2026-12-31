-- SPDX-License-Identifier: Apache-2.0 OR MIT
-- Copyright (c) 2015-2026 Sebastien Rousseau
-- @module nvim.plugins.ui
-- UI component plugins for a modern IDE experience.
-- Snacks.nvim provides the dashboard and notification system.
-- Noice.nvim replaces the default command line with a floating palette.
-- These choices prioritise startup speed (lazy-loaded) and visual consistency
-- with the Catppuccin / TokyoNight theme families.
return {
  -----------------------------------------------------------------------------
  -- 1. Dashboard (Snacks.nvim)
  -----------------------------------------------------------------------------
  {
    "folke/snacks.nvim",
    priority = 1000,
    lazy = false,
    opts = {
      notifier = {
        enabled = true,
        timeout = 3000,
        style = "compact",
      },
      dashboard = {
        preset = {
          header = [[
██████╗  ██████╗ ████████╗███████╗██╗██╗     ███████╗███████╗
██╔══██╗██╔═══██╗╚══██╔══╝██╔════╝██║██║     ██╔════╝██╔════╝
██║  ██║██║   ██║   ██║   █████╗  ██║██║     █████╗  ███████╗
██║  ██║██║   ██║   ██║   ██╔══╝  ██║██║     ██╔══╝  ╚════██║
██████╔╝╚██████╔╝   ██║   ██║     ██║███████╗███████╗███████║
╚═════╝  ╚═════╝    ╚═╝   ╚═╝     ╚═╝╚══════╝╚══════╝╚══════╝

Simply design to fit your shell life
          ]],
          keys = {
            {
              icon = "F",
              key = "f",
              desc = "Find File",
              action = ":lua Snacks.dashboard.pick('files')",
            },
            { icon = "N", key = "n", desc = "New File", action = ":ene | startinsert" },
            {
              icon = "G",
              key = "g",
              desc = "Find Text",
              action = ":lua Snacks.dashboard.pick('live_grep')",
            },
            {
              icon = "R",
              key = "r",
              desc = "Recent Files",
              action = ":lua Snacks.dashboard.pick('oldfiles')",
            },
            { icon = "P", key = "p", desc = "Select Env", action = ":VenvSelect" }, -- Fixed: Specific VS Code-like task
            {
              icon = "C",
              key = "c",
              desc = "Config",
              action = ":lua Snacks.dashboard.pick('files', {cwd = vim.fn.stdpath('config')})",
            },
            { icon = "M", key = "m", desc = "Manage Packages", action = ":Lazy" },
            { icon = "Q", key = "q", desc = "Quit", action = ":qa" },
          },
        },
      },
    },
  },

  -----------------------------------------------------------------------------
  -- 2. Command Line & Notifications (Noice.nvim) - VS Code feel
  -----------------------------------------------------------------------------
  {
    "folke/noice.nvim",
    event = "VeryLazy",
    dependencies = { "MunifTanjim/nui.nvim" },
    opts = {
      lsp = {
        override = {
          ["vim.lsp.util.convert_input_to_markdown_lines"] = true,
          ["vim.lsp.util.stylize_markdown"] = true,
        },
        hover = { enabled = true },
        signature = { enabled = true },
      },
      presets = {
        bottom_search = true, -- use a classic bottom cmdline for search
        command_palette = true, -- position the cmdline and popupmenu together
        long_message_to_split = true, -- long messages will be sent to a split
        inc_rename = false, -- enables an input dialog for inc-rename.nvim
        lsp_doc_border = true, -- add a border to hover docs and signature help
      },
    },
  },

  -----------------------------------------------------------------------------
  -- 3. File Explorer (Nvim-Tree)
  -----------------------------------------------------------------------------
  {
    "nvim-tree/nvim-tree.lua",
    cmd = "NvimTreeToggle",
    keys = { { "<leader>e", "<cmd>NvimTreeToggle<cr>", desc = "Toggle Explorer" } },
    dependencies = { "nvim-tree/nvim-web-devicons" },
    config = function()
      require("nvim-tree").setup({
        sync_root_with_cwd = true,
        respect_buf_cwd = true,
        update_focused_file = { enable = true, update_root = true },
        view = { width = 35, side = "left" },
        renderer = {
          indent_markers = { enable = true },
          icons = {
            git_placement = "before",
            show = { git = true, folder = true, file = true, folder_arrow = true },
          },
        },
        actions = { open_file = { quit_on_open = false } },
        git = { enable = true, ignore = false },
      })
    end,
  },

  -----------------------------------------------------------------------------
  -- 4. Status Line (Lualine)
  -----------------------------------------------------------------------------
  {
    "nvim-lualine/lualine.nvim",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
      options = {
        theme = (function()
          -- The palette theme generated from the active dotfiles theme wins.
          if #vim.api.nvim_get_runtime_file("lua/lualine/themes/dotfiles.lua", false) > 0 then
            return "dotfiles"
          end
          local theme = vim.env.DOTFILES_THEME or "macos-monterey-dark"
          if theme:match("^tokyonight") then
            return "tokyonight"
          elseif theme:match("^catppuccin") then
            return "catppuccin"
          elseif theme:match("^rose%-pine") then
            return "rose-pine"
          elseif theme:match("^gruvbox") then
            return "gruvbox"
          elseif theme == "dracula" then
            return "dracula"
          elseif theme == "nord" then
            return "nord"
          elseif theme:match("^onedark") or theme == "onelight" then
            return "onedark"
          elseif theme:match("^solarized") then
            return "solarized_dark"
          else
            return "catppuccin"
          end
        end)(),
        globalstatus = true,
        component_separators = "|",
        section_separators = { left = "", right = "" },
      },
      sections = {
        lualine_a = { { "mode", separator = { left = "" }, right_padding = 2 } },
        lualine_b = { "filename", "branch" },
        lualine_c = { "diagnostics" },
        lualine_x = { "encoding", "fileformat", "filetype" },
        lualine_y = { "progress" },
        lualine_z = { { "location", separator = { right = "" }, left_padding = 2 } },
      },
    },
  },

  -----------------------------------------------------------------------------
  -- 5. Tabs (Bufferline)
  -----------------------------------------------------------------------------
  {
    "akinsho/bufferline.nvim",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
      options = {
        mode = "buffers",
        show_buffer_close_icons = false,
        show_close_icon = false,
        separator_style = "slant",
        always_show_bufferline = false,
        diagnostics = "nvim_lsp",
        diagnostics_indicator = function(_, _, diag)
          local icons = { Error = " ", Warn = " ", Info = " " }
          local ret = (diag.error and icons.Error .. diag.error .. " " or "")
            .. (diag.warning and icons.Warn .. diag.warning or "")
          return vim.trim(ret)
        end,
      },
    },
  },

  -----------------------------------------------------------------------------
  -- 6. Git Integration (Gitsigns)
  -----------------------------------------------------------------------------
  {
    "lewis6991/gitsigns.nvim",
    event = { "BufReadPre", "BufNewFile" },
    opts = {
      signs = {
        add = { text = "▎" },
        change = { text = "▎" },
        delete = { text = "" },
        topdelete = { text = "" },
        changedelete = { text = "▎" },
        untracked = { text = "▎" },
      },
      current_line_blame = true, -- VS Code style blame ghost text
    },
  },

  -----------------------------------------------------------------------------
  -- 7. Indentation Guides (Indent Blankline)
  -----------------------------------------------------------------------------
  {
    "lukas-reineke/indent-blankline.nvim",
    event = { "BufReadPost", "BufNewFile" },
    main = "ibl",
    opts = {
      indent = { char = "│" },
      scope = { enabled = true, show_start = false, show_end = false },
    },
  },

  -----------------------------------------------------------------------------
  -- 8. Scrollbar (VS Code Style)
  -----------------------------------------------------------------------------
  {
    "petertriho/nvim-scrollbar",
    event = { "BufReadPost", "BufNewFile" },
    config = function()
      require("scrollbar").setup({
        handle = { highlight = "PmenuThumb" }, -- the theme's own
        excluded_filetypes = {
          "noice",
          "prompt",
          "TelescopePrompt",
        },
      })
    end,
  },

  -----------------------------------------------------------------------------
  -- 9. Key Helper (WhichKey)
  -----------------------------------------------------------------------------
  {
    "folke/which-key.nvim",
    event = "VeryLazy",
    init = function()
      vim.o.timeout = true
      vim.o.timeoutlen = 300
    end,
    opts = {
      spec = {
        { "<leader>a", group = "AI" },
        { "<leader>c", group = "Code" },
        { "<leader>f", group = "Find/File" },
        { "<leader>p", group = "Python/Project" },
        { "<leader>t", group = "Test/Terminal" },
        { "<leader>b", group = "Debug/Buffer" },
        { "<leader>g", group = "Git" },
        { "<leader>m", group = "Markdown" },
      },
    },
  },

  -----------------------------------------------------------------------------
  -- 10. Word Highlighting (Illuminate)
  -----------------------------------------------------------------------------
  {
    "RRethy/vim-illuminate",
    event = { "BufReadPost", "BufNewFile" },
    opts = {
      delay = 200,
      large_file_cutoff = 2000,
      large_file_overrides = { providers = { "lsp" } },
    },
    config = function(_, opts)
      require("illuminate").configure(opts)
    end,
  },

  -- Symbols Outline (hedyhli/outline.nvim replaces archived simrat39/symbols-outline.nvim)
  {
    "hedyhli/outline.nvim",
    cmd = "Outline",
    keys = { { "<leader>cs", "<cmd>Outline<cr>", desc = "Symbols Outline" } },
    config = true,
  },

  -- Theme Plugins (Loaded on demand)
  { "folke/tokyonight.nvim", name = "tokyonight", lazy = true, priority = 1000 },
  { "Mofiqul/dracula.nvim", name = "dracula", lazy = true, priority = 1000 },
  { "ellisonleao/gruvbox.nvim", name = "gruvbox", lazy = true, priority = 1000 },
  { "shaunsingh/nord.nvim", name = "nord", lazy = true, priority = 1000 },
  { "navarasu/onedark.nvim", name = "onedark", lazy = true, priority = 1000 },
  { "maxmx03/solarized.nvim", name = "solarized", lazy = true, priority = 1000 },
  { "rose-pine/neovim", name = "rose-pine", lazy = true, priority = 1000 },
  { "sainnhe/everforest", name = "everforest", lazy = true, priority = 1000 },
  { "rebelot/kanagawa.nvim", name = "kanagawa", lazy = true, priority = 1000 },

  -----------------------------------------------------------------------------
  -- Icon Sets
  -----------------------------------------------------------------------------
  { "nvim-tree/nvim-web-devicons", lazy = true },

  -- Theme Selector (Catppuccin as fallback)
  {
    "catppuccin/nvim",
    name = "catppuccin",
    lazy = false,
    priority = 1001,
    config = function()
      -- The palette colourscheme generated from the active dotfiles theme
      -- (colors/dotfiles.lua) keeps the editor in the same Apple, AAA
      -- colours as the terminal and tmux; the named themes remain fallbacks.
      if #vim.api.nvim_get_runtime_file("colors/dotfiles.lua", false) > 0 then
        vim.cmd.colorscheme("dotfiles")
        return
      end
      local theme = vim.env.DOTFILES_THEME or "macos-monterey-dark"
      local function load_theme(name)
        local ok, lazy = pcall(require, "lazy")
        if ok then
          lazy.load({ plugins = { name } })
        end
      end

      -- Enhanced Catppuccin flavour detection and configuration
      if theme:match("^catppuccin") then
        load_theme("catppuccin")

        -- Extract flavour from theme name (catppuccin-{flavour})
        local flavour = theme:match("catppuccin%-(%w+)")
        if not flavour or not vim.tbl_contains({ "latte", "frappe", "macchiato", "mocha" }, flavour) then
          flavour = "mocha" -- Default fallback
        end

        require("catppuccin").setup({
          flavour = flavour,
          background = { -- Set background based on flavour
            light = "latte",
            dark = "mocha",
          },
          transparent_background = false,
          show_end_of_buffer = false,
          term_colors = true,
          dim_inactive = {
            enabled = true,
            shade = "dark",
            percentage = 0.15,
          },
          no_italic = false,
          no_bold = false,
          no_underline = false,
          styles = {
            comments = { "italic" },
            conditionals = { "italic" },
            loops = {},
            functions = {},
            keywords = {},
            strings = {},
            variables = {},
            numbers = {},
            booleans = {},
            properties = {},
            types = {},
            operators = {},
          },
          color_overrides = {},
          custom_highlights = {},
          integrations = {
            blink_cmp = true,
            gitsigns = true,
            nvimtree = true,
            treesitter = true,
            snacks = true,
            mini = {
              enabled = true,
              indentscope_color = "",
            },
            symbols_outline = true,
            mason = true,
            neotest = true,
            noice = true,
            illuminate = { enabled = true, lsp = false },
            which_key = true,
            indent_blankline = { enabled = true, scope_color = "surface1", colored_indent_levels = false },
            native_lsp = {
              enabled = true,
              virtual_text = {
                errors = { "italic" },
                hints = { "italic" },
                warnings = { "italic" },
                information = { "italic" },
              },
              underlines = {
                errors = { "underline" },
                hints = { "underline" },
                warnings = { "underline" },
                information = { "underline" },
              },
              inlay_hints = { background = true },
            },
            telescope = { enabled = true },
            bufferline = true,
            dashboard = true,
            markdown = true,
            semantic_tokens = true,
          },
        })

        vim.cmd.colorscheme("catppuccin")
        return
      end

      if theme:match("^tokyonight") then
        load_theme("tokyonight")
        local style = theme:gsub("tokyonight%-", "")
        if style == theme then
          style = "night"
        end
        require("tokyonight").setup({ style = style, light_style = "day" })
        vim.cmd.colorscheme("tokyonight-" .. style)
        return
      end

      if theme == "dracula" then
        load_theme("dracula")
        require("dracula").setup({})
        vim.cmd.colorscheme("dracula")
        return
      end

      if theme:match("^rose%-pine") then
        load_theme("rose-pine")
        if theme == "rose-pine-moon" then
          vim.cmd.colorscheme("rose-pine-moon")
        elseif theme == "rose-pine-dawn" then
          vim.cmd.colorscheme("rose-pine-dawn")
        else
          vim.cmd.colorscheme("rose-pine")
        end
        return
      end

      if theme:match("^everforest") then
        load_theme("everforest")
        vim.g.everforest_background = "medium"
        vim.o.background = (theme == "everforest-light") and "light" or "dark"
        vim.cmd.colorscheme("everforest")
        return
      end

      if theme:match("^kanagawa") then
        load_theme("kanagawa")
        local variant = "wave"
        if theme == "kanagawa-dragon" then
          variant = "dragon"
        elseif theme == "kanagawa-lotus" then
          variant = "lotus"
        end
        require("kanagawa").setup({ theme = variant })
        vim.cmd.colorscheme("kanagawa")
        return
      end

      if theme:match("^gruvbox") then
        load_theme("gruvbox")
        vim.o.background = (theme == "gruvbox-light") and "light" or "dark"
        require("gruvbox").setup({ contrast = "hard" })
        vim.cmd.colorscheme("gruvbox")
        return
      end

      if theme == "nord" then
        load_theme("nord")
        require("nord").set()
        return
      end

      if theme == "onedark" or theme == "onelight" then
        load_theme("onedark")
        require("onedark").setup({ style = (theme == "onelight") and "light" or "dark" })
        vim.cmd.colorscheme("onedark")
        return
      end

      if theme == "solarized-dark" or theme == "solarized-light" then
        load_theme("solarized")
        vim.o.background = (theme == "solarized-light") and "light" or "dark"
        require("solarized").setup({})
        vim.cmd.colorscheme("solarized")
        return
      end

      -- Fallback to Catppuccin with mocha flavour
      load_theme("catppuccin")
      require("catppuccin").setup({
        flavour = "mocha",
        integrations = {
          nvimtree = true,
          snacks = true,
          mason = true,
          neotest = true,
          noice = true,
          gitsigns = true,
          illuminate = true,
          which_key = true,
          indent_blankline = { enabled = true, scope_color = "surface1", colored_indent_levels = false },
        },
      })
      vim.cmd.colorscheme("catppuccin")
    end,
  },
}
