-- TODO: If user is in a different tab than claude code running, focusing in the window
-- with neovim session should be ignored. Only triggers that if we are currently in the same tab
-- where the claude code is running

-- Claude runs in a real Rex block (not a terminal buffer): provider, autocmds and
-- g. come from claudecode_rex.lua. Outside Rex it only shows a warning.
local rex = require("claudecode_rex")

rex.setup_autocmds()

return {
	-- In a future, check this:
	-- https://github.com/ThorstenRhau/brygga.nvim
	"coder/claudecode.nvim",
	cmd = { "ClaudeCode", "ClaudeCodeAdd", "ClaudeCodeSend", "ClaudeCodeTreeAdd", "ClaudeCodeDiffDeny" },
	enabled = true,
	opts = {
		-- Hides the plugin's INFO messages (e.g. "keepalive timeout ... closing connection",
		-- harmless: Claude Code reconnects on its own). WARN/ERROR still show up.
		log_level = "warn",
		terminal = {
			provider = rex.provider,
		},
		-- Diff Integration
		diff_opts = {
			layout = "vertical", -- "vertical", "horizontal" or "unified"
			auto_resize_terminal = false, -- Rex manages the pane width, not Neovim
			open_in_new_tab = true,
			keep_terminal_focus = false, -- If true, moves focus back to terminal after diff opens. [Doesn't work with my current custom provider].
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
