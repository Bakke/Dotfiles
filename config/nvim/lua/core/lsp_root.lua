-- Root lookup that keeps dependency and standard library files on the running
-- server, so go-to-definition into them does not start a second one.
return function(server, library_dirs, markers)
    return function(bufnr, on_dir)
        local name = vim.api.nvim_buf_get_name(bufnr)
        for _, dir in ipairs(library_dirs) do
            if vim.fs.relpath(vim.fs.normalize(dir), name) then
                local clients = vim.lsp.get_clients({ name = server })
                if #clients > 0 then
                    on_dir(clients[#clients].root_dir)
                    return
                end
            end
        end
        on_dir(vim.fs.root(bufnr, markers))
    end
end
