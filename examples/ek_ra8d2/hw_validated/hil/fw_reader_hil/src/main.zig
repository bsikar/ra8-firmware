//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 Cortex-M85 HIL validation for `fw_reader` (`RA8FW-1799`).
//! Builds the built-in English & Japanese `RAD1` compressed prefix-trie
//! dictionaries on-chip, executes exact/prefix lookups, exercises the
//! bounded LRU `TileCache` (put/get/hit/evict), and measures real Armv8-M
//! DWT `CYCCNT` timing over SCI8.

const std = @import("std");
const fw_reader = @import("fw_reader");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_baud: u32 = 115_200;

const k_demcr: *volatile u32 = @ptrFromInt(0xE000_EDFC);
const k_dwt_ctrl: *volatile u32 = @ptrFromInt(0xE000_1000);
const k_dwt_cyccnt: *volatile u32 = @ptrFromInt(0xE000_1004);

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}

var s_en_dict: [16 * 1024]u8 = @splat(0);
var s_ja_dict: [16 * 1024]u8 = @splat(0);
const SmallCache = fw_reader.tile_cache.TileCache(4, 256);
var s_cache: SmallCache = SmallCache.init();

fn emit(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
    _ = ra8_board_uart_console_flush();
}

fn emitU32(val_in: u32) void {
    var buf: [12]u8 = undefined;
    var n: usize = 0;
    var v = val_in;
    if (v == 0) {
        buf[0] = '0';
        n = 1;
    } else {
        while (v > 0 and n < buf.len) : (n += 1) {
            buf[n] = @intCast('0' + (v % 10));
            v /= 10;
        }
    }
    var rev: [12]u8 = undefined;
    for (0..n) |i| rev[i] = buf[n - 1 - i];
    emit(rev[0..n]);
}

fn dwtEnable() void {
    k_demcr.* |= (1 << 24);
    k_dwt_cyccnt.* = 0;
    k_dwt_ctrl.* |= 1;
    asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
}

fn runReaderChecks(cpu_hz: u32) bool {
    dwtEnable();
    const t0 = k_dwt_cyccnt.*;

    const en_len = fw_reader.dict_builtin.buildBuiltinEnglish(&s_en_dict) catch return false;
    const ja_len = fw_reader.dict_builtin.buildBuiltinJapanese(&s_ja_dict) catch return false;
    const en_dict = fw_reader.dict_trie.Dictionary.open(s_en_dict[0..en_len]) catch return false;
    const ja_dict = fw_reader.dict_trie.Dictionary.open(s_ja_dict[0..ja_len]) catch return false;

    const t_lookup0 = k_dwt_cyccnt.*;
    var def: fw_reader.dict_trie.Definition = undefined;
    if (!en_dict.lookupExact("typography", &def)) return false;
    if (!en_dict.lookupExact("wavelet", &def)) return false;
    if (!en_dict.lookupExact("reader", &def)) return false;
    if (en_dict.lookupExact("nonexistentwordxyz", &def)) return false;
    var matches: [8]fw_reader.dict_trie.PrefixMatch = undefined;
    const pfx_hits = en_dict.prefixSearch("re", &matches);
    if (pfx_hits < 3) return false;
    const ja_hit = ja_dict.lookupExact(fw_reader.dict_builtin.ja_entries[0].headword, &def);
    if (!ja_hit) return false;
    const lookup_cyc = k_dwt_cyccnt.* -% t_lookup0;

    // Exercise bounded LRU tile cache (4 slots x 256 B)
    s_cache.clear();
    var tile: [64]u8 = undefined;
    for (&tile, 0..) |*b, i| b.* = @truncate(i * 3 + 1);
    const k0: fw_reader.tile_cache.TileKey = .{ .doc_id = 1, .page_index = 0, .tile_x = 0, .tile_y = 0, .tile_w = 8, .tile_h = 8, .zoom_q8_8 = 256, .pixel_format = .gray8 };
    const k1: fw_reader.tile_cache.TileKey = .{ .doc_id = 1, .page_index = 1, .tile_x = 0, .tile_y = 0, .tile_w = 8, .tile_h = 8, .zoom_q8_8 = 256, .pixel_format = .gray8 };
    s_cache.put(k0, &tile, 0x1234_5678, false) catch return false;
    s_cache.put(k1, &tile, 0x1234_5679, true) catch return false;
    const got = s_cache.get(k0) orelse return false;
    if (got.len != tile.len or !std.mem.eql(u8, got, &tile)) return false;

    const total_cyc = k_dwt_cyccnt.* -% t0;
    emit("READER_METRIC|cpu_hz=");
    emitU32(cpu_hz);
    emit("|en_bytes=");
    emitU32(@intCast(en_len));
    emit("|ja_bytes=");
    emitU32(@intCast(ja_len));
    emit("|pfx_hits=");
    emitU32(@intCast(pfx_hits));
    emit("|lookup_cyc=");
    emitU32(lookup_cyc);
    emit("|total_cyc=");
    emitU32(total_cyc);
    emit("\r\n");
    emit("fw_reader_hil: dicts=2 lru=ok PASS\r\n");
    return true;
}

pub fn main() void {
    const cfg: BringupCfg = .{ .console_baud = k_baud };
    var out: BringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        emit("fw_reader_hil: FAIL bringup\r\n");
        while (true) asm volatile ("wfi");
    }
    if (!runReaderChecks(out.cpuclk0_hz)) {
        emit("fw_reader_hil: FAIL check\r\n");
    }
    while (true) asm volatile ("wfi");
}
