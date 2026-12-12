local MiniDiff = require("mini.diff")
MiniDiff.setup({
    source = MiniDiff.gen_source.git({ index = false }),
})

vim.keymap.set("n", "<leader>gg", "<cmd>tabnew | Git | only<cr>", { desc = "Fugitive full page" })
vim.keymap.set("n", "<leader>gd", "<cmd>Gvdiffsplit<CR>", { desc = "Git diff split" })
-- Overlay activado por defecto; ,go lo apaga/enciende en el buffer actual
vim.api.nvim_create_autocmd("User", {
    pattern = "MiniDiffUpdated",
    desc = "Enable mini.diff overlay by default",
    callback = function()
        local buf = vim.api.nvim_get_current_buf()
        if vim.b[buf].minidiff_overlay_off then return end
        local data = MiniDiff.get_buf_data(buf)
        if data and not data.overlay then MiniDiff.toggle_overlay(buf) end
    end,
})
vim.keymap.set("n", "<leader>go", function()
    local buf = vim.api.nvim_get_current_buf()
    local data = MiniDiff.get_buf_data(buf)
    vim.b[buf].minidiff_overlay_off = data ~= nil and data.overlay or false
    MiniDiff.toggle_overlay(buf)
end, { desc = "Toggle diff overlay" })
