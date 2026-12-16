-- Vista de cambios sin commit: lista de archivos (20%) + archivo con diff overlay (80%).
-- Se abre sola al ejecutar `nvim` sin argumentos dentro de un repo con cambios.
-- Abrir / volver a la lista con :Changes o <leader>gc. En la lista: j/k previsualiza, <CR> entra
-- al archivo (la lista queda abierta), a hace git add / quita del stage, A add de todo, r refresca, q cierra.
-- ● = en stage, ○ = sin stage.
local M = { state = nil }

local function git_root()
    local out = vim.system({ "git", "rev-parse", "--show-toplevel" }, { text = true }):wait()
    if out.code ~= 0 then return nil end
    return vim.trim(out.stdout)
end

local function changed_files(root)
    local out = vim.system({ "git", "-C", root, "status", "--porcelain", "-uall" }, { text = true }):wait()
    local files = {}
    for line in vim.gsplit(out.stdout or "", "\n", { trimempty = true }) do
        local status, path = line:sub(1, 2), line:sub(4)
        path = path:match("-> (.+)$") or path
        path = path:gsub('^"(.*)"$', "%1")
        table.insert(files, { status = status, path = path, staged = status:sub(1, 1) ~= " " and status:sub(1, 1) ~= "?" })
    end
    return files
end

-- La vista sigue viva mientras exista la lista; la ventana del archivo se recrea si la cerraste
local function valid(s)
    return s and vim.api.nvim_win_is_valid(s.list_win)
end

-- Si cerraste la ventana del archivo (:q, :bd...), abre otra a la derecha de la lista
local function ensure_file_win(s)
    if vim.api.nvim_win_is_valid(s.file_win) and vim.api.nvim_win_get_tabpage(s.file_win) == s.tab then return end
    vim.api.nvim_win_call(s.list_win, function()
        vim.cmd("belowright vsplit")
        s.file_win = vim.api.nvim_get_current_win()
    end)
    -- El split hereda las opciones de la lista: devuélvele las normales
    for _, opt in ipairs({ "number", "relativenumber", "signcolumn", "cursorline", "wrap", "winfixwidth" }) do
        vim.wo[s.file_win][opt] = vim.api.nvim_get_option_value(opt, { scope = "global" })
    end
    vim.api.nvim_win_set_width(s.list_win, math.floor(vim.o.columns * 0.2))
    s.current = nil
end

local function render(s)
    s.files = changed_files(s.root)
    local lines = {}
    for _, f in ipairs(s.files) do
        table.insert(lines, string.format("%s %s %s", f.staged and "●" or "○", f.status, f.path))
    end
    if #lines == 0 then lines = { "  (sin cambios)" } end
    vim.bo[s.list_buf].modifiable = true
    vim.api.nvim_buf_set_lines(s.list_buf, 0, -1, false, lines)
    vim.bo[s.list_buf].modifiable = false
end

-- Salta al primer hunk del buffer en la ventana de archivo (sin moverle el foco)
local function jump_first_hunk(s, buf)
    if not vim.api.nvim_win_is_valid(s.file_win) or vim.api.nvim_win_get_buf(s.file_win) ~= buf then return end
    local data = MiniDiff.get_buf_data(buf)
    if not data or #data.hunks == 0 then return false end
    vim.api.nvim_win_call(s.file_win, function() pcall(MiniDiff.goto_hunk, "first") end)
    return true
end

-- Ruta canónica para comparar (resuelve symlinks; si el archivo no existe, la deja igual)
local function canon(path)
    return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

local function preview(s)
    local row = vim.api.nvim_win_get_cursor(s.list_win)[1]
    local f = s.files[row]
    if not f then return end
    ensure_file_win(s)
    -- Compara con lo que hay de verdad en la ventana, no con lo último que abrió la lista:
    -- si cambiaste de archivo ahí dentro, s.current ya no sirve.
    local shown = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(s.file_win))
    if f.path == s.current and shown ~= "" and canon(shown) == canon(s.root .. "/" .. f.path) then return end
    s.current = f.path
    vim.api.nvim_win_call(s.file_win, function()
        vim.cmd.edit(vim.fn.fnameescape(s.root .. "/" .. f.path))
    end)
    local buf = vim.api.nvim_win_get_buf(s.file_win)
    -- nvim_win_call no dispara BufEnter, así que mini.diff no se activa solo:
    -- se activa a mano para que el overlay se vea sin entrar al archivo.
    if not MiniDiff.get_buf_data(buf) then
        pcall(MiniDiff.enable, buf)
    end
    -- Si el diff ya está calculado salta ya; si no, al llegar MiniDiffUpdated
    s.pending_jump = not jump_first_hunk(s, buf) and buf or nil
end

-- Debounce: al mantener j/k solo se carga el archivo donde te detienes
local function schedule_preview(s)
    s.timer = s.timer or vim.uv.new_timer()
    s.timer:stop()
    s.timer:start(40, 0, vim.schedule_wrap(function()
        if valid(s) then preview(s) end
    end))
end

local function close(s)
    if s.timer then s.timer:stop() end
    if vim.fn.tabpagenr("$") > 1 then
        vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(s.tab))
    else
        vim.api.nvim_win_close(s.list_win, true)
    end
    M.state = nil
end

function M.open(opts)
    opts = opts or {}
    if valid(M.state) then
        vim.api.nvim_set_current_tabpage(M.state.tab)
        vim.api.nvim_set_current_win(M.state.list_win)
        render(M.state)
        preview(M.state)
        return
    end

    local root = git_root()
    if not root then
        if not opts.silent then vim.notify("No es un repo git", vim.log.levels.WARN) end
        return
    end
    if #changed_files(root) == 0 then
        if not opts.silent then vim.notify("Sin cambios pendientes") end
        return
    end

    -- Si la pestaña actual tiene una sola ventana (p. ej. tras cerrar la lista), la reutiliza
    local cur_buf = vim.api.nvim_get_current_buf()
    local cur_file = vim.api.nvim_buf_get_name(cur_buf)
    -- Solo cuentan las ventanas normales: las flotantes (notificaciones, mini.files, pickers) no
    local normal_wins = vim.tbl_filter(function(w)
        return vim.api.nvim_win_get_config(w).relative == ""
    end, vim.api.nvim_tabpage_list_wins(0))
    if not opts.reuse_tab and #normal_wins > 1 then vim.cmd.tabnew() end
    local s = { root = root, tab = vim.api.nvim_get_current_tabpage(), file_win = vim.api.nvim_get_current_win() }
    vim.cmd("topleft vsplit")
    s.list_win = vim.api.nvim_get_current_win()
    s.list_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_win_set_buf(s.list_win, s.list_buf)
    vim.api.nvim_buf_set_name(s.list_buf, "changes://" .. root)
    vim.bo[s.list_buf].filetype = "changes"
    vim.bo[s.list_buf].bufhidden = "wipe"
    vim.api.nvim_win_set_width(s.list_win, math.floor(vim.o.columns * 0.2))
    vim.wo[s.list_win].winfixwidth = true
    vim.wo[s.list_win].number = false
    vim.wo[s.list_win].relativenumber = false
    vim.wo[s.list_win].signcolumn = "no"
    vim.wo[s.list_win].cursorline = true
    vim.wo[s.list_win].wrap = false
    M.state = s

    render(s)
    -- Coloca el cursor en el archivo que estabas viendo, si está en la lista
    for i, f in ipairs(s.files) do
        if s.root .. "/" .. f.path == cur_file then
            s.current = f.path
            vim.api.nvim_win_set_cursor(s.list_win, { i, 0 })
        end
    end
    preview(s)

    local map = function(lhs, fn) vim.keymap.set("n", lhs, fn, { buffer = s.list_buf, nowait = true }) end
    -- <CR>: pasa el foco al archivo; la lista sigue abierta (vuelve a ella con ,gc o <C-w>h)
    map("<CR>", function()
        if s.timer then s.timer:stop() end
        preview(s)
        vim.api.nvim_set_current_win(s.file_win)
    end)
    map("r", function() s.current = nil; render(s); preview(s) end)
    map("q", function() close(s) end)
    -- a: git add / quitar del stage el archivo bajo el cursor. A: add de todo.
    map("a", function()
        local f = s.files[vim.api.nvim_win_get_cursor(s.list_win)[1]]
        if not f then return end
        local cmd = f.staged and { "restore", "--staged", "--", f.path } or { "add", "--", f.path }
        local out = vim.system({ "git", "-C", s.root, unpack(cmd) }, { text = true }):wait()
        if out.code ~= 0 then vim.notify(out.stderr, vim.log.levels.ERROR) end
        render(s)
    end)
    map("A", function()
        vim.system({ "git", "-C", s.root, "add", "-A" }):wait()
        render(s)
    end)

    local group = vim.api.nvim_create_augroup("ChangesView", { clear = true })
    vim.api.nvim_create_autocmd("CursorMoved", { group = group, buffer = s.list_buf, callback = function() schedule_preview(s) end })
    vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "MiniDiffUpdated",
        callback = function()
            local buf = vim.api.nvim_get_current_buf()
            if s.pending_jump == buf and jump_first_hunk(s, buf) then s.pending_jump = nil end
        end,
    })
    -- Al volver a la lista, refresca (por si hubo cambios nuevos)
    vim.api.nvim_create_autocmd("BufEnter", {
        group = group,
        buffer = s.list_buf,
        callback = function() render(s) end,
    })
end

vim.api.nvim_create_user_command("Changes", function() M.open() end, { desc = "Vista de cambios sin commit" })
vim.keymap.set("n", "<leader>gc", function() M.open() end, { desc = "Vista de cambios (git)" })

vim.api.nvim_create_autocmd("VimEnter", {
    desc = "Abrir vista de cambios al iniciar sin argumentos",
    once = true,
    callback = function()
        if vim.fn.argc() == 0 and vim.fn.line2byte("$") == -1 then
            M.open({ silent = true, reuse_tab = true })
        end
    end,
})

return M
