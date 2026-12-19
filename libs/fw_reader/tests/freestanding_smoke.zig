//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Cortex-M85 compile smoke target instantiating every public
//! subsystem of `libs/fw_reader` with zero heap allocation and zero libc.
//! Tag: [Ring 2 / App Lib] {World: NS}

const fw_reader = @import("fw_reader");

var g_pool: fw_reader.adapters.UnifiedAdapterPool = .{};
var g_registry: fw_reader.facade.FormatRegistry = .{};
var g_session: fw_reader.facade.DocumentSession = .{};
var g_cache: fw_reader.tile_cache.CompactTileCache = fw_reader.tile_cache.CompactTileCache.init();
var g_mailbox: fw_reader.prerender_queue.CompactPrerenderMailbox = .{};
var g_en_blob: [8192]u8 = @splat(0);
var g_ja_blob: [8192]u8 = @splat(0);

pub export fn fw_reader_freestanding_smoke() u32 {
    g_pool.registerAll(&g_registry) catch return 1;

    const pdf_hdr = "%PDF-1.7\n0123456789" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    g_session.openFromRegistry(1, &g_registry, pdf_hdr, "smoke.pdf") catch return 2;
    const provider = g_session.activeProvider() catch return 3;

    const req: fw_reader.facade.TileRequest = .{
        .page_index = 0,
        .tile_x = 0,
        .tile_y = 0,
        .tile_w = 64,
        .tile_h = 64,
        .pixel_format = .gray4,
    };
    const px = g_cache.fetchOrRender(1, provider, req) catch return 4;

    const planner: fw_reader.prerender_queue.PrefetchPlanner = .{};
    _ = planner.submitMissing(1, 0, provider.pageCount(), req, &g_cache, &g_mailbox);
    _ = g_mailbox.runCpu1Batch(provider, 2);
    _ = g_mailbox.drainCompletions(&g_cache);

    const en_len = fw_reader.dict_builtin.buildBuiltinEnglish(&g_en_blob) catch return 5;
    const ja_len = fw_reader.dict_builtin.buildBuiltinJapanese(&g_ja_blob) catch return 6;
    const en_dict = fw_reader.dict_trie.Dictionary.open(g_en_blob[0..en_len]) catch return 7;
    const ja_dict = fw_reader.dict_trie.Dictionary.open(g_ja_blob[0..ja_len]) catch return 8;

    var def: fw_reader.dict_trie.Definition = .{};
    const en_ok = en_dict.lookupTap("libraries", &def);
    const ja_ok = ja_dict.lookupTap("日本語の本", &def);

    const audit: fw_reader.bench.StaticMemoryAudit = .{};
    return @as(u32, px[0]) + @intFromBool(en_ok) + @intFromBool(ja_ok) +
        @as(u32, @truncate(audit.compactTotalSramBytes()));
}
