// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_cache_store`.

const std = @import("std");
const c = @import("special_host_api");

var state_staging: [c.k_t_sector_bytes]u8 = @splat(0);
var state_index: [c.k_t_index_cap]c.FwCacheStoreEntry =
    @splat(.{});
var flash_pool: [c.k_t_flash_pool]c.LX_NOR_FLASH =
    @splat(.{});
var flash_next: u32 = 0;
var big: [c.k_cs_bytes_budget_hog]u8 = @splat(0);

fn nextFlash() !*c.LX_NOR_FLASH {
    try std.testing.expect(flash_next < c.k_t_flash_pool);
    const f = &flash_pool[flash_next];
    flash_next += 1;
    f.* = .{};
    return f;
}

fn cfgHelper(f: *c.LX_NOR_FLASH, format: bool) c.FwCacheStoreCfg {
    return .{
        .nor_flash = f,
        .nor_driver_init = c.lx_nor_fake_ram_init,
        .name = "cs",
        .index = &state_index,
        .staging = &state_staging,
        .staging_bytes = @intCast(state_staging.len),
        .logical_sectors = c.k_t_logical,
        .index_cap = @intCast(c.k_t_index_cap),
        .overprovision_pct = @intCast(c.k_ra8_cache_store_overprov_pct),
        .format = format,
    };
}

fn fill(buf: []u8, seed: u8) void {
    for (buf, 0..) |*dst, i| {
        dst.* = seed +% @as(u8, @truncate(i));
    }
}

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn plantSuper(st: *c.FwCacheStore, magic: u32, good_crc: bool) !void {
    var sb: c.Ra8CsSuper = .{
        .magic = magic,
        .version = c.k_ra8_cs_format_version,
        .seq = st.next_seq,
        .clean = c.k_ra8_cs_clean,
        .entry_count = 0,
        .live_sectors = 0,
        .next_seq = st.next_seq,
        .log_start = st.log_start,
        .data_capacity = st.data_capacity,
        .logical_sectors = st.logical_sectors,
        .crc = 0,
    };
    sb.crc = if (good_crc)
        c.priv_cache_store_crc32(@ptrCast(&sb), @sizeOf(c.Ra8CsSuper) - @sizeOf(@TypeOf(sb.crc)))
    else
        c.k_cs_super_crc_corrupt;
    var buf: [c.k_t_sector_bytes]u8 = @splat(0);
    @memcpy(buf[0..@sizeOf(c.Ra8CsSuper)], std.mem.asBytes(&sb));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_cache_store_sector_write(st, 0, &buf));
}

fn plantHdr(
    st: *c.FwCacheStore,
    at_sector: u32,
    self_field: u32,
    count: u16,
    good_crc: bool,
) !void {
    var h: c.Ra8CsEntryHdr = .{
        .magic = c.k_ra8_cs_entry_magic,
        .seq = 1,
        .key = c.k_cs_plant_key_base + at_sector,
        .byte_len = 16,
        .start_sector = self_field,
        .sector_count = count,
        .flags = 0,
        .hdr_crc = 0,
    };
    h.hdr_crc = if (good_crc)
        c.priv_cache_store_crc32(@ptrCast(&h), @sizeOf(c.Ra8CsEntryHdr) - @sizeOf(@TypeOf(h.hdr_crc)))
    else
        c.k_cs_hdr_crc_corrupt;
    var buf: [c.k_t_sector_bytes]u8 = @splat(0);
    @memcpy(buf[0..@sizeOf(c.Ra8CsEntryHdr)], std.mem.asBytes(&h));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_cache_store_sector_write(st, at_sector, &buf));
}

test "fw_cache_store put/get roundtrip" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var data: [c.k_cs_bytes_three_sector]u8 = undefined;
    fill(&data, c.k_cs_seed_roundtrip);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &data, data.len));

    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st, c.k_t_key_a, &rd));
    try std.testing.expectEqual(@as(u32, 1500), rd.byte_len);

    var out: [c.k_cs_bytes_three_sector]u8 = undefined;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_read(&rd, 0, &out, out.len));
    try std.testing.expectEqualSlices(u8, &data, &out);

    var slice: [c.k_cs_bytes_sub_sector]u8 = undefined;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_read(&rd, 400, &slice, slice.len));
    try std.testing.expectEqualSlices(u8, data[400 .. 400 + slice.len], &slice);

    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.fw_cache_store_read(&rd, 1400, &out, 200));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st));
}

test "fw_cache_store vsource integration" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var data: [c.k_cs_bytes_three_sector]u8 = undefined;
    fill(&data, c.k_cs_seed_vsource);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &data, data.len));
    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st, c.k_t_key_a, &rd));

    var vs: c.Ra8Vsource = .{};
    var objs: [1]c.Ra8VsourceObj = .{c.Ra8VsourceObj{}};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &objs, 1));
    var id: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, c.fw_cache_store_read, &rd, 0, rd.byte_len, &id),
    );

    var frame: [c.k_t_sector_bytes]u8 = undefined;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_loader(&vs, id, 0, &frame, frame.len));
    try std.testing.expectEqualSlices(u8, data[0..frame.len], &frame);

    // Bytes 1024..1499 = 476 real bytes then zero padding.
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_loader(&vs, id, 1024, &frame, frame.len));
    try std.testing.expectEqualSlices(u8, data[1024 .. 1024 + 476], frame[0..476]);
    for (frame[c.k_cs_tail_frame_payload_bytes..]) |b| {
        try std.testing.expectEqual(@as(u8, 0), b);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st));
}

test "fw_cache_store put edge cases" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_cache_store_get(&st, c.k_t_key_a, &rd));

    var data: [c.k_cs_bytes_two_sector]u8 = undefined;
    fill(&data, 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &data, data.len));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.fw_cache_store_put(&st, c.k_t_key_a, &data, data.len));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_put(&st, c.k_t_key_b, null, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_cache_store_put(&st, c.k_t_key_b, &data, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_put(null, c.k_t_key_b, &data, 8));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st));
}

test "fw_cache_store evict + reuse" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var data: [c.k_cs_bytes_evict_reuse]u8 = undefined;
    fill(&data, c.k_cs_seed_evict_reuse);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &data, data.len));
    const live_after_put = st.live_sectors;
    try std.testing.expect(live_after_put > 0);

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_cache_store_evict(&st, c.k_t_key_b));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_evict(&st, c.k_t_key_a));
    try std.testing.expectEqual(@as(u32, 0), st.live_sectors);

    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_cache_store_get(&st, c.k_t_key_a, &rd));
    // Sectors reclaimed: a fresh put of the same size fits again.
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &data, data.len));
    try std.testing.expectEqual(live_after_put, st.live_sectors);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st));
}

test "fw_cache_store pin blocks evict" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var data: [c.k_cs_bytes_sub_sector]u8 = undefined;
    fill(&data, c.k_cs_seed_pinned);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &data, data.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_pin(&st, c.k_t_key_a, true));
    try std.testing.expectEqual(c.k_ra8_err_busy, c.fw_cache_store_evict(&st, c.k_t_key_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_pin(&st, c.k_t_key_a, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_evict(&st, c.k_t_key_a));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_cache_store_pin(&st, c.k_t_key_b, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st));
}

test "fw_cache_store recovery: clean checkpoint" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var a: [c.k_cs_bytes_entry_a]u8 = undefined;
    var b: [c.k_cs_bytes_checkpoint_b]u8 = undefined;
    fill(&a, c.k_cs_seed_checkpoint_a);
    fill(&b, c.k_cs_seed_checkpoint_b);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &a, a.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_b, &b, b.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_pin(&st, c.k_t_key_a, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st));

    // Reboot: fresh control block over the same (persisted) backing.
    var st2: c.FwCacheStore = .{};
    const cfg2 = cfgHelper(try nextFlash(), false);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st2, &cfg2));

    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_a, &rd));
    var out: [c.k_cs_bytes_entry_a]u8 = undefined;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_read(&rd, 0, &out, out.len));
    try std.testing.expectEqualSlices(u8, &a, &out);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_b, &rd));

    // Pin survived the checkpoint.
    try std.testing.expectEqual(c.k_ra8_err_busy, c.fw_cache_store_evict(&st2, c.k_t_key_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_evict(&st2, c.k_t_key_b));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st2));
}

test "fw_cache_store checkpoint seq monotonic across mount" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    // Format stamped one superblock, so the counter has already moved.
    try std.testing.expect(st.checkpoint_seq > 0);
    const after_format = st.checkpoint_seq;

    var a: [c.k_cs_bytes_entry_a]u8 = undefined;
    fill(&a, c.k_cs_seed_checkpoint_a);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &a, a.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st));
    // Close checkpoints, so the counter is strictly ahead of format time.
    try std.testing.expect(st.checkpoint_seq > after_format);
    const at_reboot = st.checkpoint_seq;

    // It is a different quantity from the append counter.
    try std.testing.expect(st.checkpoint_seq != st.next_seq);

    // Reboot: the counter resumes from flash rather than restarting at zero.
    var st2: c.FwCacheStore = .{};
    const cfg2 = cfgHelper(try nextFlash(), false);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st2, &cfg2));
    try std.testing.expect(st2.checkpoint_seq >= at_reboot);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st2));
    try std.testing.expect(st2.checkpoint_seq > at_reboot);
}

test "fw_cache_store checkpoint seq replay and corrupt" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var a: [c.k_cs_bytes_two_sector]u8 = undefined;
    fill(&a, c.k_cs_seed_checkpoint_a);

    // Unclean mount: the put marked the store dirty, which stamped a super.
    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &a, a.len));
    const at_crash = st.checkpoint_seq;
    try std.testing.expect(at_crash > 0);

    var st2: c.FwCacheStore = .{};
    const cfg2 = cfgHelper(try nextFlash(), false);
    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st2, &cfg2));
    try std.testing.expect(st2.checkpoint_seq >= at_crash);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_a, &rd));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st2));

    // Unparseable super: nothing on media is worth continuing, so start over.
    c.lx_nor_fake_ram_wipe();
    var st3: c.FwCacheStore = .{};
    const cfg3 = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st3, &cfg3));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st3, c.k_t_key_a, &a, a.len));
    try std.testing.expect(st3.checkpoint_seq > 0);
    try plantSuper(&st3, c.k_cs_super_magic_corrupt, true);

    var st4: c.FwCacheStore = .{};
    const cfg4 = cfgHelper(try nextFlash(), false);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st4, &cfg4));
    try std.testing.expectEqual(@as(u32, 0), st4.checkpoint_seq);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st4, c.k_t_key_a, &rd));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st4));
}

test "fw_cache_store recovery: crash replay" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var a: [c.k_cs_bytes_entry_a]u8 = undefined;
    var b: [c.k_cs_bytes_replay_b]u8 = undefined;
    fill(&a, c.k_cs_seed_replay_a);
    fill(&b, c.k_cs_seed_replay_b);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &a, a.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_b, &b, b.len));
    const live_committed = st.live_sectors;

    // Simulate a torn put: write a payload sector with NO header in front of it,
    // in the free region past B (header slot left blank).
    const sb = c.priv_cache_store_index_find(&st, c.k_t_key_b);
    try std.testing.expect(sb >= 0);
    const sb_idx: usize = @intCast(sb);
    const torn_header = st.index.?[sb_idx].start_sector + st.index.?[sb_idx].sector_count;
    var garbage: [c.k_t_sector_bytes]u8 = undefined;
    fill(&garbage, c.k_cs_seed_torn_tail);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_cache_store_sector_write(&st, torn_header + 1, &garbage));

    // Crash: no close. Reopen a fresh control block over the same backing.
    var st2: c.FwCacheStore = .{};
    const cfg2 = cfgHelper(try nextFlash(), false);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st2, &cfg2));

    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_a, &rd));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_b, &rd));
    // The torn tail is not indexed: only A + B are live.
    try std.testing.expectEqual(live_committed, st2.live_sectors);

    // The store is fully usable after replay.
    var c_buf: [c.k_cs_bytes_post_replay]u8 = undefined;
    fill(&c_buf, c.k_cs_seed_post_replay);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st2, c.k_t_key_c, &c_buf, c_buf.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_c, &rd));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st2));
}

test "fw_cache_store helper guards" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var buf: [8]u8 = undefined;
    fill(&buf, 1);
    try std.testing.expectEqual(@as(u32, 0), c.priv_cache_store_crc32(null, 8));
    try std.testing.expectEqual(@as(u32, 0), c.priv_cache_store_crc32(&buf, 0));
    try std.testing.expect(c.priv_cache_store_crc32(&buf, 8) != 0);

    var empty: c.FwCacheStore = .{};
    try std.testing.expectEqual(@as(i32, -1), c.priv_cache_store_index_find(null, 0));
    try std.testing.expectEqual(@as(i32, -1), c.priv_cache_store_index_find(&empty, 0));
    try std.testing.expectEqual(@as(i32, -1), c.priv_cache_store_index_add(null, 0, 0, 1, 0, false));
    try std.testing.expectEqual(@as(i32, -1), c.priv_cache_store_index_add(&empty, 0, 0, 1, 0, false));

    var sect: [c.k_t_sector_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_cache_store_sector_read(null, 0, &sect));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_cache_store_sector_read(&empty, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_cache_store_sector_write(null, 0, &sect));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_cache_store_sector_release(null, 0));
}

test "fw_cache_store init validation" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var st: c.FwCacheStore = .{};
    const base = cfgHelper(try nextFlash(), true);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_init(null, &base));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_init(&st, null));

    var cfg = base;
    cfg.nor_flash = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_init(&st, &cfg));
    cfg = base;
    cfg.nor_driver_init = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_init(&st, &cfg));
    cfg = base;
    cfg.index = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_init(&st, &cfg));
    cfg = base;
    cfg.staging = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_init(&st, &cfg));
    cfg = base;
    cfg.index_cap = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_cache_store_init(&st, &cfg));
    cfg = base;
    cfg.staging_bytes = 8;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_cache_store_init(&st, &cfg));
    cfg = base;
    cfg.overprovision_pct = c.k_cs_overprovision_pct_rejected;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_cache_store_init(&st, &cfg));
    cfg = base;
    cfg.logical_sectors = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_cache_store_init(&st, &cfg));

    // Uninitialised-store guards.
    var rd: c.FwCacheStoreReader = .{};
    var d: [4]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_cache_store_put(&st, 1, &d, 4));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_cache_store_get(&st, 1, &rd));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_cache_store_evict(&st, 1));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_cache_store_pin(&st, 1, true));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.fw_cache_store_sync(&st));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_cache_store_read(null, 0, &d, 4));
}

test "fw_cache_store limits + sync" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var tiny: [c.k_cs_bytes_index_filler]u8 = undefined;
    fill(&tiny, 3);
    for (0..c.k_t_index_cap) |i| {
        const key: u32 = 1000 + @as(u32, @intCast(i));
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, key, &tiny, tiny.len));
    }
    // Index full -> no_mem.
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.fw_cache_store_put(&st, 9999, &tiny, tiny.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_sync(&st));

    // Free the index, then exhaust the sector budget with big entries.
    for (0..c.k_t_index_cap) |i| {
        const key: u32 = 1000 + @as(u32, @intCast(i));
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_evict(&st, key));
    }
    fill(&big, 4);
    var rc: c.Ra8Err = c.k_ra8_ok;
    var n: u32 = 0;
    for (0..c.k_cs_budget_put_attempts) |i| {
        const key: u32 = @as(u32, c.k_cs_key_budget_base) + @as(u32, @intCast(i));
        rc = c.fw_cache_store_put(&st, key, &big, big.len);
        if (rc != c.k_ra8_ok) {
            break;
        }
        n += 1;
    }
    try std.testing.expectEqual(c.k_ra8_err_no_mem, rc);
    try std.testing.expect(n > 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st));
}

test "fw_cache_store evict then crash" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var a: [c.k_cs_bytes_entry_a]u8 = undefined;
    var b: [c.k_cs_bytes_survives_crash]u8 = undefined;
    fill(&a, c.k_cs_seed_evicted_before_crash);
    fill(&b, c.k_cs_seed_survives_crash);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &a, a.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_b, &b, b.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_evict(&st, c.k_t_key_a));

    // Crash (no close): released sectors must not resurrect on replay.
    var st2: c.FwCacheStore = .{};
    const cfg2 = cfgHelper(try nextFlash(), false);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st2, &cfg2));
    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_cache_store_get(&st2, c.k_t_key_a, &rd));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_b, &rd));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st2));
}

test "fw_cache_store corrupt super replays" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    for (0..2) |variant| {
        c.lx_nor_fake_ram_wipe();
        var st: c.FwCacheStore = .{};
        const cfg = cfgHelper(try nextFlash(), true);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));
        var a: [c.k_cs_bytes_two_sector]u8 = undefined;
        fill(&a, c.k_cs_seed_corrupt_super_base +% @as(u8, @intCast(variant)));
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &a, a.len));

        if (variant == 0) {
            try plantSuper(&st, c.k_ra8_cs_super_magic, false);
        } else {
            try plantSuper(&st, c.k_cs_super_magic_corrupt, true);
        }

        var st2: c.FwCacheStore = .{};
        const cfg2 = cfgHelper(try nextFlash(), false);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st2, &cfg2));
        var rd: c.FwCacheStoreReader = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_a, &rd));
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st2));
    }
}

test "fw_cache_store scan rejects bad headers" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));
    var a: [c.k_cs_bytes_two_sector]u8 = undefined;
    fill(&a, c.k_cs_seed_bad_header_scan);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &a, a.len));

    try plantHdr(&st, c.k_cs_plant_sector_bad_start, c.k_cs_plant_start_mismatch, 2, true);
    try plantHdr(&st, c.k_cs_plant_sector_zero_count, c.k_cs_plant_sector_zero_count, 0, true);
    try plantHdr(
        &st,
        c.k_cs_plant_sector_overrun,
        c.k_cs_plant_sector_overrun,
        c.k_cs_plant_count_past_media,
        true,
    );
    try plantHdr(&st, c.k_cs_plant_sector_bad_crc, c.k_cs_plant_sector_bad_crc, 2, false);

    // Crash: leave st open (unclosed) and reopen a fresh block over the media.
    var st2: c.FwCacheStore = .{};
    const cfg2 = cfgHelper(try nextFlash(), false);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st2, &cfg2));
    var rd: c.FwCacheStoreReader = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_get(&st2, c.k_t_key_a, &rd));
    // None of the planted junk became a real entry.
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_cache_store_get(&st2, 0xDEAD0014, &rd));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_close(&st2));
}

test "fw_cache_store write fault propagates" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.lx_nor_fake_ram_wipe();
    var st: c.FwCacheStore = .{};
    const cfg = cfgHelper(try nextFlash(), true);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_init(&st, &cfg));

    var a: [c.k_cs_bytes_sub_sector]u8 = undefined;
    fill(&a, 8);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_cache_store_put(&st, c.k_t_key_a, &a, a.len));

    // Store is now dirty; the next put skips the mark-dirty write and fails on
    // the payload/header write instead.
    c.lx_nor_fake_ram_fail_writes(256);
    defer c.lx_nor_fake_ram_fail_writes(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_init_failed,
        c.fw_cache_store_put(&st, c.k_t_key_b, &a, a.len),
    );
}
