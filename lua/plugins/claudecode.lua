-- Claude runs in a real Rex block through the plugin's "rex" provider. claudecode_rex.lua
-- adds what the provider doesn't do: diff focus, hunk keys and g. on a closed Claude.
local rex = require("claudecode_rex")

rex.setup_autocmds()

return {
	-- In a future, check this:
	-- https://github.com/ThorstenRhau/brygga.nvim
	"coder/claudecode.nvim",
	cmd = { "ClaudeCode", "ClaudeCodeAdd", "ClaudeCodeSend", "ClaudeCodeTreeAdd", "ClaudeCodeDiffDeny" },
	enabled = true,
	init = function()
		-- Rex (server preview.23+) no longer sets REX_SESSION, but the rex provider requires it
		-- and falls back to "native" without it. Any rex -s accepts a block ID instead.
		if vim.env.REX_BLOCK and not vim.env.REX_SESSION then
			vim.env.REX_SESSION = vim.env.REX_BLOCK
		end
	end,
	opts = {
		-- Hides the plugin's INFO messages (e.g. "keepalive timeout ... closing connection",
		-- harmless: Claude Code reconnects on its own). WARN/ERROR still show up.
		log_level = "warn",
		-- Moves focus to Claude's pane after go/gl/gll.
		focus_after_send = true,
		terminal = {
			-- Hiding detaches the block (Claude keeps running). Outside Rex: "native" with a warning.
			provider = "rex",
			split_side = "right",
			split_width_percentage = 0.43,
		},
		-- Diff Integration
		diff_opts = {
			layout = "vertical", -- "vertical", "horizontal" or "unified"
			auto_resize_terminal = false, -- Rex manages the pane width, not Neovim
			open_in_new_tab = true,
			keep_terminal_focus = false, -- If true, moves focus back to terminal after diff opens. [No effect with the rex provider: Claude isn't a Neovim window].
			hide_terminal_in_new_tab = false,
			-- on_new_file_reject = "keep_empty", -- "keep_empty" or "close_window"

			-- Legacy aliases (still supported):
			-- vertical_split = true,
			-- open_in_current_tab = true,
		},
	},
	config = function(_, opts)
		require("claudecode").setup(opts)
		require("claudecode.selection").send_selection_update = function() end
		rex.hook_diff_resolution()
		rex.hook_fullscreen()
	end,
	keys = {
		{ "g]", "<cmd>ClaudeCode --resume<cr>" }, -- (vim: :tselect on the tag under the cursor)
		{ "g[", "<cmd>ClaudeCode --continue<cr>" },
		{ "go", "<cmd>ClaudeCodeAdd %<cr>", desc = "Add current buffer" }, -- (vim: cursor to byte N in the buffer)
		{ "gl", "<cmd>ClaudeCodeSend<cr>", mode = "v" },
		{
			"gll",
			function()
				local mode = vim.fn.mode()
				if mode == "v" or mode == "V" then
					vim.cmd("ClaudeCodeSend")
				else
					vim.cmd("normal! V")
					vim.cmd("ClaudeCodeSend")
				end
			end,
			desc = "Send selection or current line to Claude",
		},
		{
			"gll",
			"<cmd>ClaudeCodeTreeAdd<cr>",
			desc = "Add file",
			ft = { "NvimTree", "neo-tree", "oil", "minifiles", "netrw" },
		},
		{ "gq", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Deny diff" }, -- (vim: format Nmove text)
		{
			"g.",
			function()
				local diagnostics = vim.diagnostic.get(0, { lnum = vim.fn.line(".") - 1 })
				if #diagnostics == 0 then
					vim.notify("No diagnostics on current line", vim.log.levels.INFO)
					return
				end
				local lines = {}
				for _, d in ipairs(diagnostics) do
					table.insert(lines, d.message)
				end
				local filename = vim.fn.expand("%")
				local lnum = vim.fn.line(".")
				local text = "@" .. filename .. "#L" .. lnum .. "\n" .. table.concat(lines, "\n")
				rex.send_text(text)
			end,
		},
	},
}
