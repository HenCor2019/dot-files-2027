local conform = require("conform")

-- Proyectos con oxfmt usan oxfmt; el resto sigue con prettierd/prettier.
-- Así no se pisan al guardar.
local oxfmt_configs = { ".oxfmtrc.json", ".oxfmtrc.jsonc", "oxfmt.config.ts" }
local function js_formatters(bufnr)
    if vim.fs.root(bufnr, oxfmt_configs) then
        return { "oxfmt" }
    end
    return { "prettierd", "prettier", stop_after_first = true }
end

conform.setup({
    formatters_by_ft = {
        typescript = js_formatters,
        typescriptreact = js_formatters,
        javascript = js_formatters,
        javascriptreact = js_formatters,
        python = { "ruff_format" },
    },
    format_on_save = {
        timeout_ms = 500,
        lsp_fallback = true,
    },
})

vim.keymap.set("n", "<leader>f", function()
    conform.format({ async = true })
end, { desc = "Format buffer" })
