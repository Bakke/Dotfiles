return {
    cmd = { 'gopls' },
    filetypes = { 'go', 'gomod', 'gowork' },
    root_dir = require('core.lsp_root')(
        'gopls',
        { '~/go/pkg/mod', '/usr/lib/go' },
        { 'go.work', 'go.mod', '.git' }
    ),
}
