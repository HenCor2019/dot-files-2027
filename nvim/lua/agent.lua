-- Habla con el agente del proyecto (claude, opencode, copilot…) sin salir de nvim.
-- <leader>ca abre un popup de tmux con la ventana del agente de la sesión del
-- proyecto (la que `p` marca con @agent): es el mismo proceso y la misma conversación.
-- Antes de abrirlo escribe en el input del agente la referencia a donde estás
-- (`ruta ` en normal, `ruta:L10-20 ` en visual, el archivo bajo el cursor en la
-- lista de :Changes), para que solo agregues tu comentario.
-- Cierra el popup con prefix + d; el agente sigue corriendo en su ventana.
local M = {}

-- Respaldo para sesiones creadas antes de @agent: ventana con el nombre del agente
local AGENT_NAMES = { claude = true, copilot = true, opencode = true }
local SHELLS = { zsh = true, bash = true, sh = true, fish = true }

local function tmux(args)
    local out = vim.system(vim.list_extend({ "tmux" }, args), { text = true }):wait()
    if out.code ~= 0 then return nil end
    return vim.trim(out.stdout or "")
end

-- Sesión del proyecto: la que `p` guarda en @project (también en las sesiones
-- de cada repo); si no está, la sesión actual.
local function project_session()
    local cur = tmux({ "display-message", "-p", "-t", vim.env.TMUX_PANE, "#{session_name}" })
    if not cur then return nil end
    local proj = tmux({ "show-options", "-qv", "-t", "=" .. cur .. ":", "@project" })
    if proj and proj ~= "" and tmux({ "has-session", "-t", "=" .. proj }) then return proj end
    return cur
end

-- Ventana del agente: la marcada con @agent; si no hay, una con nombre de agente.
-- Nunca se elige por número: sin agente, la ventana 2 puede ser "stack" (lazydocker)
-- y las teclas de la referencia se tomarían como atajos.
local function agent_window(session)
    local out = tmux({ "list-windows", "-t", "=" .. session, "-F",
        "#{window_id}\t#{@agent}\t#{window_name}\t#{pane_current_command}\t#{pane_current_path}" })
    if not out then return nil end
    local fallback
    for _, line in ipairs(vim.split(out, "\n", { trimempty = true })) do
        local id, agent, name, cmd, path = unpack(vim.split(line, "\t"))
        if agent ~= "" then return id, name, cmd, path end
        if not fallback and AGENT_NAMES[name] then fallback = { id, name, cmd, path } end
    end
    if fallback then return unpack(fallback) end
end

-- Qué archivo (y líneas) mandarle al agente, según dónde estés parado.
-- Se lee antes de salir del modo visual.
local function selection()
    local buf = vim.api.nvim_get_current_buf()
    local changes = package.loaded.changes and package.loaded.changes.state
    if changes and buf == changes.list_buf then
        local f = changes.files[vim.api.nvim_win_get_cursor(0)[1]]
        return f and { file = changes.root .. "/" .. f.path } or nil
    end
    local file = vim.api.nvim_buf_get_name(buf)
    if file == "" or vim.bo[buf].buftype ~= "" then return nil end
    if not vim.fn.mode():match("^[vV\22]") then return { file = file } end
    local a, b = vim.fn.line("v"), vim.fn.line(".")
    if a > b then a, b = b, a end
    return { file = file, a = a, b = b, visual = true }
end

-- `ruta `, `ruta:L10 ` o `ruta:L10-20 `, relativa a la carpeta del agente
local function ref_text(sel, agent_path)
    if not sel then return nil end
    local file = sel.file
    if agent_path ~= "" and vim.startswith(file, agent_path .. "/") then file = file:sub(#agent_path + 2) end
    if not sel.a then return file .. " " end
    if sel.a == sel.b then return string.format("%s:L%d ", file, sel.a) end
    return string.format("%s:L%d-%d ", file, sel.a, sel.b)
end

function M.open()
    local sel = selection()
    if sel and sel.visual then vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "n", false) end
    if not vim.env.TMUX then
        vim.notify("Necesitas estar dentro de tmux", vim.log.levels.WARN)
        return
    end
    local session = project_session()
    if not session then return end
    local win_id, name, cmd, path = agent_window(session)
    if not win_id then
        vim.notify(string.format("La sesión %s no tiene ventana de agente", session), vim.log.levels.WARN)
        return
    end

    local ref = ref_text(sel, path)
    if ref then
        if SHELLS[cmd] then
            vim.notify(string.format("En %s:%s no corre ningún agente (solo %s); no envío la referencia", session, name, cmd), vim.log.levels.WARN)
        else
            tmux({ "send-keys", "-t", win_id, "-l", ref })
        end
    end

    -- Sesión agrupada: comparte las ventanas del proyecto pero con su propia
    -- ventana activa, así el popup no cambia lo que ves en la pantalla principal.
    local group = session .. "-agent-popup"
    tmux({ "kill-session", "-t", "=" .. group })
    local popup_cmd = table.concat({
        "env -u TMUX tmux new-session -t", vim.fn.shellescape("=" .. session), "-s", vim.fn.shellescape(group),
        "\\; set-option destroy-unattached on",
        "\\; set-option status off",
        "\\; select-window -t", vim.fn.shellescape(group .. ":" .. win_id),
    }, " ")
    vim.system({
        "tmux", "display-popup", "-E", "-w", "80%", "-h", "80%", "-t", vim.env.TMUX_PANE,
        "-T", " agente · prefix+d cierra ", popup_cmd,
    })
end

vim.keymap.set({ "n", "x" }, "<leader>ca", M.open, { desc = "Hablar con el agente (popup tmux)" })

return M
