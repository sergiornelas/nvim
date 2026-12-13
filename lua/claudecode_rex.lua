-- Lo que el provider "rex" de claudecode.nvim no hace. El panel (abrir, ocultar,
-- mostrar, cerrar) es del plugin; aquí solo queda:
--   * Al abrir un diff: foco a nvim y <c-j>/<c-k> entre hunks.
--   * Al aceptar (:w), rechazar (gq) o cerrar un diff: foco de vuelta a Claude.
--   * g.: si Claude está cerrado, lo abre y escribe el texto cuando está listo.
--   * Al abrir o mostrar Claude: ventana de Rex a fullscreen (yabai).
-- Fuera de Rex el plugin usa "native" y esto no hace nada.

local M = {}

local async = vim.async

local function in_rex()
	return vim.env.REX_BLOCK ~= nil
end

-- Muestra y enfoca el panel de Claude (o lo abre si no hay).
local function focus_claude()
	require("claudecode.terminal").open()
end

-- El bloque de Claude que maneja el provider (el plugin lo guarda en un global
-- para sobrevivir recargas), o nil.
local function claude_block()
	return (rawget(_G, "claudecode_pane_handles") or {}).rex
end

-- Tras open o simple_toggle del provider (focus_toggle y toggle pasan por ellos):
-- ventana de Rex a fullscreen con la acción claude_fullscreen de ~/.config/rex.
function M.hook_fullscreen()
	if not in_rex() then
		return
	end
	local provider = require("claudecode.terminal.rex")
	for _, name in ipairs({ "open", "simple_toggle" }) do
		local original = provider[name]
		provider[name] = function(...)
			local result = original(...)
			vim.system({ "rex", "do", "-b", vim.env.REX_BLOCK, "claude_fullscreen" })
			return result
		end
	end
end

function M.setup_autocmds()
	if not in_rex() then
		return
	end
	local augroup = vim.api.nvim_create_augroup("ClaudeCodeRex", { clear = true })

	vim.api.nvim_create_autocmd("User", {
		group = augroup,
		pattern = "ClaudeCodeDiffOpened",
		callback = function(ev)
			vim.system({ "rex", "focus", vim.env.REX_BLOCK })
			local diff_window = ev.data and ev.data.diff_window
			if not (diff_window and vim.api.nvim_win_is_valid(diff_window)) then
				return
			end
			local opts = { buffer = vim.api.nvim_win_get_buf(diff_window) }
			vim.keymap.set("n", "<c-j>", function()
				vim.cmd.normal({ "]c", bang = true })
			end, opts)
			vim.keymap.set("n", "<c-k>", function()
				vim.cmd.normal({ "[c", bang = true })
			end, opts)
		end,
	})

	-- Sin return: un callback que devuelve true borra el autocmd.
	vim.api.nvim_create_autocmd("User", {
		group = augroup,
		pattern = "ClaudeCodeDiffClosed",
		callback = function()
			focus_claude()
		end,
	})
end

-- claudecode.nvim no cierra el diff al aceptarlo o rechazarlo: responde a Claude y
-- espera su close_tab, así que ClaudeCodeDiffClosed puede tardar (o no llegar).
-- Se envuelven las funciones que responden al diff; el plugin las llama siempre
-- por el módulo (M._resolve_diff_as_*). Se llama desde el config del spec.
function M.hook_diff_resolution()
	if not in_rex() then
		return
	end
	local diff = require("claudecode.diff")
	for _, name in ipairs({ "_resolve_diff_as_saved", "_resolve_diff_as_rejected" }) do
		local original = diff[name]
		diff[name] = function(tab_name, ...)
			local entry = diff._get_active_diffs()[tab_name]
			local was_pending = entry and entry.status == "pending"
			local result = original(tab_name, ...)
			if was_pending then
				vim.schedule(function()
					-- Si queda otro diff pendiente, el foco se queda en nvim para responderlo.
					for _, d in pairs(diff._get_active_diffs()) do
						if d.status == "pending" then
							return
						end
					end
					focus_claude()
				end)
			end
			return result
		end
	end
end

-- El input de Claude ("❯") está en pantalla. Solo mira el final: lo de arriba
-- puede ser scrollback.
---@async
local function input_ready(block)
	local res = async.await(
		3,
		vim.system,
		{ "rex", "--autostart=false", "block", "capture", "-s", block, "-b", block, "--trim" },
		{ text = true }
	) --[[@as vim.SystemCompleted]]
	if res.code ~= 0 then
		return nil -- el bloque ya no existe
	end
	local lines = vim.split(res.stdout or "", "\n")
	return table.concat(lines, "\n", math.max(1, #lines - 15)):find("❯", 1, true) ~= nil
end

-- Espera (hasta ~4s) a que el input de Claude esté listo y escribe text sin enviarlo.
---@async
local function paste_when_ready(block, text)
	for _ = 1, 20 do
		local ready = input_ready(block)
		if ready == nil then
			return
		end
		if ready then
			async.await(vim.schedule)
			require("claudecode.terminal").send_to_terminal(text, { submit = false })
			return
		end
		async.sleep(200)
	end
	async.await(vim.schedule)
	vim.notify("claudecode: Claude no estuvo listo a tiempo para g.", vim.log.levels.WARN)
end

-- g.: escribe text en el input de Claude (sin enviarlo) y lo enfoca. Si Claude
-- está cerrado lo abre, y espera a que su input esté listo: antes, el paste se
-- perdería.
function M.send_text(text)
	focus_claude()
	local block = claude_block()
	if not block then
		return
	end
	async.run(paste_when_ready, block, text):raise_on_error()
end

return M
