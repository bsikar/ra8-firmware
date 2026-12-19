//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `libs/fw_reader`: unified multi-format document
//! facade (EPUB, PDF, DjVu, CBZ/CB7, `.rabook`), bounded LRU tile cache with
//! dual-core CPU1 background pre-render queue, offline EN/JA compressed prefix
//! trie dictionary (`RAD1`), and host RAM-ceiling benchmark harness.
//! Tag: [Ring 2 / App Lib] {World: NS}

pub const format = @import("format.zig");
pub const facade = @import("facade.zig");
pub const adapters = @import("adapters.zig");
pub const tile_cache = @import("tile_cache.zig");
pub const prerender_queue = @import("prerender_queue.zig");
pub const dict_trie = @import("dict_trie.zig");
pub const dict_builder = @import("dict_builder.zig");
pub const dict_builtin = @import("dict_builtin.zig");
pub const bench = @import("bench.zig");

// --- tests ---

test {
    _ = format;
    _ = facade;
    _ = adapters;
    _ = tile_cache;
    _ = prerender_queue;
    _ = dict_trie;
    _ = dict_builder;
    _ = dict_builtin;
    _ = bench;
}
