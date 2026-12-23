return {
    cmd = { 'rust-analyzer' },
    filetypes = { 'rust' },
    root_dir = require('core.lsp_root')(
        'rust-analyzer',
        { '~/.cargo/registry', '~/.cargo/git', '/usr/lib/rustlib/src' },
        -- Cargo.lock first: it sits at the workspace root, not in member crates
        { 'Cargo.lock', 'Cargo.toml', '.git' }
    ),
}
