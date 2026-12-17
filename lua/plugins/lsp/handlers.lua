-- Interesting LSP config:
-- https://github.com/MariaSolOs/dotfiles/blob/597848ee02e6500454d6b5817a1ed0928e80dafa/.config/nvim/lua/lsp.lua#L105-L119
local keymap = vim.keymap.set

-- map 0.12
-- "gri" to LSP implementations
-- "grt" to LSP type_definition
-- "grx" to vim.lsp.codelens.run()

keymap("n", "gB", '<cmd>lua vim.diagnostic.open_float(0, { scope = "buffer", border = "double" })<CR>')
keymap("n", "<leader>ls", vim.diagnostic.setloclist)
keymap("n", "<leader>lS", vim.diagnostic.setqflist)

vim.api.nvim_create_autocmd("LspAttach", {
	group = vim.api.nvim_create_augroup("UserLspConfig", {}),
	callback = function(ev)
		local lsp = vim.lsp.buf
		local opts = { buffer = ev.buf }
		-- keymap("n", "", lsp.declaration, opts) -- not supported by any of the servers registered: (lua, ts)
		keymap("n", "gd", lsp.definition, opts) -- (vim: go to definition of word under the cursor in current function)
		keymap("n", "gs", lsp.signature_help, opts) -- (vim: go to sleep for N seconds (default 1))
		keymap("i", "<c-g><c-s>", lsp.signature_help, opts)
		keymap("n", "<leader>lA", lsp.add_workspace_folder, opts)
		keymap("n", "<leader>lR", lsp.remove_workspace_folder, opts)
		keymap("n", "<leader>lL", function()
			print(vim.inspect(lsp.list_workspace_folders()))
		end, opts)
		keymap("n", "<leader>D", lsp.type_definition, opts)
		keymap("n", "<leader>lf", function()
			lsp.format({ async = true })
		end, opts)
		keymap("n", "<leader>lI", lsp.incoming_calls, opts)
		keymap("n", "<leader>lO", lsp.outgoing_calls, opts)
		keymap("n", "<leader>lw", lsp.workspace_symbol, opts)
		keymap({ "n", "x" }, "<leader>i", function()
			vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({}))
		end)
		keymap("i", "<c-g><c-i>", function()
			vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({}))
		end)
		keymap({ "n", "x" }, "<leader>lt", function()
			vim.diagnostic.enable(not vim.diagnostic.is_enabled())
		end)
	end,
})

local M = {}

M.on_attach = function(client, bufnr)
	-- nvim-navic's first documentSymbol request uses the *current* buffer's URI
	-- (make_text_document_params() without bufnr). on_attach runs scheduled, so after
	-- a session restore the current buffer can be another file (e.g. ~/notes/main.md),
	-- and tsc 7 (typescript-go) panics on non-TS files and dies. Run it in bufnr's context.
	vim.api.nvim_buf_call(bufnr, function()
		require("nvim-navic").attach(client, bufnr)
	end)
end

return M
