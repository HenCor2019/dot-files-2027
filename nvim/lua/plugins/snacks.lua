-- Módulos de snacks en uso:
--  * input: reemplaza vim.ui.input (p. ej. el prompt al renombrar un símbolo
--    con el LSP) por una ventana flotante.
--  * lazygit: abre lazygit en una ventana flotante, con colores del tema.
-- El resto de módulos de snacks quedan desactivados a propósito.
local snacks = require("snacks")

snacks.setup({
    input = { enabled = true },
    lazygit = { enabled = true },
})

-- Lazygit
vim.keymap.set("n", "<leader>lg", function() snacks.lazygit() end, { desc = "Lazygit" })
vim.keymap.set("n", "<leader>lf", function() snacks.lazygit.log_file() end, { desc = "Lazygit log del archivo actual" })
vim.keymap.set("n", "<leader>ll", function() snacks.lazygit.log() end, { desc = "Lazygit log (cwd)" })
