local MiniFiles = require("mini.files")
MiniFiles.setup({
    mappings = {
        -- <CR> entra en la carpeta, o abre el archivo y cierra el explorador.
        -- L abre el archivo dejando el explorador abierto.
        go_in = "L",
        go_in_plus = "<CR>",
        go_out = "_",
        go_out_plus = "H",
    },
})

vim.keymap.set("n", "-", "<cmd>lua MiniFiles.open()<CR>", { desc = "Toggle mini file explorer" })
vim.keymap.set("n", "<leader>-", function()
    MiniFiles.open(vim.api.nvim_buf_get_name(0), false)
    MiniFiles.reveal_cwd()
end, { desc = "Toggle into currently opened file" })

-- ,bb: solo la carpeta del archivo actual (sin las carpetas desde la raíz, como ,-)
vim.keymap.set("n", "<leader>bb", function()
    local file = vim.api.nvim_buf_get_name(0)
    MiniFiles.open(vim.uv.fs_stat(file) and file or nil, false)
end, { desc = "Explorador en la carpeta del archivo actual" })

-- a: pide un nombre y lo crea en la carpeta de la columna enfocada.
-- "util.ts" crea el archivo y lo abre; "sub/util.ts" crea las carpetas que falten;
-- "sub/" crea solo la carpeta y entra en ella.
local function add_entry()
    local state = MiniFiles.get_explorer_state()
    if not state then return end
    local dir = state.branch[state.depth_focus]
    vim.ui.input({ prompt = "Nuevo en " .. vim.fn.fnamemodify(dir, ":~:.") .. "/: " }, function(name)
        if not name or vim.trim(name) == "" then return end
        name = vim.trim(name)
        local path = vim.fs.joinpath(dir, name)
        if vim.uv.fs_stat(path) then
            vim.notify("Ya existe: " .. vim.fn.fnamemodify(path, ":~:."), vim.log.levels.WARN)
            return
        end
        if name:sub(-1) == "/" then
            vim.fn.mkdir(path, "p")
            MiniFiles.open(path, false)
            return
        end
        vim.fn.mkdir(vim.fs.dirname(path), "p")
        if vim.fn.writefile({}, path) ~= 0 then
            vim.notify("No pude crear " .. path, vim.log.levels.ERROR)
            return
        end
        MiniFiles.close()
        vim.cmd.edit(vim.fn.fnameescape(path))
    end)
end

vim.api.nvim_create_autocmd("User", {
    pattern = "MiniFilesBufferCreate",
    callback = function(args)
        vim.keymap.set("n", "a", add_entry, { buffer = args.data.buf_id, desc = "Crear archivo o carpeta" })
    end,
})
