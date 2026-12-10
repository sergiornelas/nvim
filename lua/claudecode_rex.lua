-- Provider de claudecode.nvim para Rex: Claude Code corre en un bloque real de Rex
-- (split a la derecha de este nvim), no en un terminal-buffer. La lógica de
-- paneles vive en acciones de Rex (rex/claude.lua); aquí solo se llaman con
-- `rex do -b $REX_BLOCK <acción>`, así que ctx.block_id es el bloque de este nvim.
--
-- Es el único provider que usa plugins/claudecode.lua. Fuera de Rex (sin
-- $REX_BLOCK) no hace nada: solo avisa al intentar abrir Claude.

local M = {}

local async = vim.async

-- Serializa toda operación que lee o cambia claude_block (toggles rápidos, envíos,
-- diffs): sin esto dos tareas podrían lanzar dos Claude. La cola es FIFO.
local lock = async.semaphore(1)

-- Corre fn como tarea top-level dentro del lock. Nunca llamar a run() esperando
-- su resultado desde otra tarea que ya tenga el lock (deadlock).
local function run(fn)
	async
		.run(function()
			lock:with(fn)
		end)
		:detach()
		:raise_on_error()
end

-- vim.system sin bloquear la UI. El on_exit llega en contexto fast y await no
-- reprograma por sí solo, así que se vuelve al loop principal antes de seguir.
local function system(argv)
	local res = async.await(3, vim.system, argv, { text = true })
	async.await(vim.schedule)
	return res
end

local function in_rex()
	return vim.env.REX_BLOCK ~= nil
end

-- El bloque de Claude que lanzó este nvim. Si nvim se reinicia, se pierde: el
-- Claude que quede en la pestaña es un huérfano (ver claude_launch).
local claude_block = nil
local launched_once = false

local function rex_argv(action, args)
	return {
		"rex",
		-- Un rex colgado retendría el lock: 3s en vez de los 10s por defecto.
		"--timeout",
		"3s",
		"do",
		"-b",
		vim.env.REX_BLOCK,
		action,
		"--args",
		vim.json.encode(args or vim.empty_dict()),
		"--json",
	}
end

-- Llama una acción y espera su resultado (tabla), o nil si falló. Solo dentro de
-- una tarea (run).
local function rex_do(action, args)
	local res = system(rex_argv(action, args))
	if res.code ~= 0 then
		return nil
	end
	local ok, out = pcall(vim.json.decode, res.stdout)
	return ok and type(out) == "table" and out or nil
end

-- Sin esperar: para mover el foco, que no tiene resultado que leer.
local function rex_async(argv)
	vim.system(argv, { text = true })
end

-- Muestra y enfoca el Claude de este nvim. false si ya no existe.
local function show()
	if not claude_block then
		return false
	end
	local r = rex_do("claude_show", { block_id = claude_block })
	if r and r.ok then
		return true
	end
	claude_block = nil
	return false
end

-- Pega text (sin enviarlo) en cuanto el input de Claude ("❯") está listo; antes
-- de eso el paste se perdería. Hasta ~4s de reintentos.
local function paste_when_ready(block_id, text)
	for _ = 1, 20 do
		local r = rex_do("claude_paste", { block_id = block_id, text = text }) or {}
		if r.pasted or r.gone then
			return
		end
		async.sleep(200)
	end
end

local function launch(cmd_string, env_table)
	if not in_rex() then
		vim.notify("claudecode: requiere correr dentro de Rex", vim.log.levels.WARN)
		return
	end
	local env = env_table and next(env_table) and env_table or vim.empty_dict()
	local r = rex_do("claude_launch", {
		cmd = cmd_string,
		env = env,
		cwd = vim.fn.getcwd(),
		-- Solo en el primer lanzamiento: después, cualquier Claude de la pestaña
		-- es el de este nvim.
		replace_orphan = not launched_once,
	})
	launched_once = true
	if not (r and r.block_id) then
		vim.notify(
			"claudecode (Rex): no se pudo abrir Claude" .. (r and r.error and ": " .. r.error or ""),
			vim.log.levels.ERROR
		)
		return
	end
	claude_block = r.block_id
	if r.draft then
		-- Dentro del lock: el borrador queda pegado antes que cualquier envío en cola.
		paste_when_ready(r.block_id, r.draft)
	end
end

local function close()
	if claude_block then
		rex_async(rex_argv("claude_close", { block_id = claude_block }))
		claude_block = nil
	end
end

M.provider = {
	is_available = function()
		return true
	end,

	setup = function() end,

	open = function(cmd_string, env_table)
		run(function()
			if not show() then
				launch(cmd_string, env_table)
			end
		end)
	end,

	close = function()
		run(close)
	end,

	simple_toggle = function(cmd_string, env_table)
		run(function()
			if show() then
				close()
			else
				launch(cmd_string, env_table)
			end
		end)
	end,

	focus_toggle = function(cmd_string, env_table)
		run(function()
			if not show() then
				launch(cmd_string, env_table)
			end
		end)
	end,

	get_active_bufnr = function()
		return nil
	end,
}

function M.setup_autocmds()
	if not in_rex() then
		return
	end
	local augroup = vim.api.nvim_create_augroup("ClaudeCodeRex", { clear = true })

	-- Al abrir un diff: foco a nvim y navegación de hunks en el buffer del diff.
	vim.api.nvim_create_autocmd("User", {
		group = augroup,
		pattern = "ClaudeCodeDiffOpened",
		callback = function(ev)
			rex_async({ "rex", "focus", vim.env.REX_BLOCK })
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

	-- Al cerrar el diff y después de cada envío (go/gl/gll): foco de vuelta a
	-- Claude. Aceptar o rechazar no cierra el diff (ver hook_diff_resolution).
	vim.api.nvim_create_autocmd("User", {
		group = augroup,
		pattern = { "ClaudeCodeDiffClosed", "ClaudeCodeSendComplete" },
		-- Sin return: un callback que devuelve true borra el autocmd.
		callback = function()
			run(show)
		end,
	})
end

-- Foco de vuelta a Claude en cuanto se acepta (:w) o se rechaza (gq) un diff.
-- claudecode.nvim no cierra el diff en ese momento: responde a Claude y espera a
-- que Claude llame a close_tab, así que ClaudeCodeDiffClosed puede llegar mucho
-- después (o nunca). Se envuelven las funciones que responden al diff; el
-- plugin las llama siempre por el módulo (M._resolve_diff_as_*).
--
-- Se llama desde el config del spec, con el plugin ya cargado.
function M.hook_diff_resolution()
	local diff = require("claudecode.diff")
	for _, name in ipairs({ "_resolve_diff_as_saved", "_resolve_diff_as_rejected" }) do
		local original = diff[name]
		diff[name] = function(tab_name, ...)
			local entry = diff._get_active_diffs()[tab_name]
			local was_pending = entry and entry.status == "pending"
			local result = original(tab_name, ...)
			if was_pending then
				vim.schedule(function()
					run(function()
						-- Si queda otro diff pendiente (p. ej. uno nuevo reemplazó a este),
						-- el foco se queda en nvim para responderlo.
						for _, d in pairs(diff._get_active_diffs()) do
							if d.status == "pending" then
								return
							end
						end
						show()
					end)
				end)
			end
			return result
		end
	end
end

-- g.: escribe el texto en el input de Claude y lo enfoca. Si no hay Claude, lo
-- abre y lo pega en cuanto su input está listo.
function M.send_text(text, retried)
	local fresh = claude_block == nil
	if fresh then
		-- Fuera del lock: provider.open encola el launch, que corre antes que la
		-- tarea de abajo (FIFO).
		vim.cmd("ClaudeCode")
	end
	run(function()
		if fresh then
			if claude_block then
				paste_when_ready(claude_block, text)
				show()
			end
		elseif show() then
			system({ "rex", "send", "-b", claude_block, text })
		elseif not retried then
			-- El bloque ya no existía (show() limpió claude_block): una vez por el
			-- camino de launch.
			vim.schedule(function()
				M.send_text(text, true)
			end)
		end
	end)
end

return M
