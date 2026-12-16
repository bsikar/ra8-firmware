// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Full SD-over-SPI path: modelled SD card -> `ra8_sdmmc_spi` -> `fw_fs` ->
//! `reflow` -> `fw_gfx` (`test_ra8_sdmmc_card_reflow.c` port).

const std = @import("std");
const c = @import("fw_reflow");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const sdmmc = @import("ra8_sdmmc_spi");
const test_build_options = @import("test_build_options");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
extern fn ra8_sdmmc_spi_deinit() callconv(.c) u16;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ok_u16: u16 = fw_core.err.k_ra8_ok;

const k_t_bpb_off_bytes_per_sector: u32 = 11;
const k_t_bpb_off_sectors_per_clus: u32 = 13;
const k_t_bpb_off_reserved_sectors: u32 = 14;
const k_t_bpb_off_root_entries: u32 = 17;
const k_t_bpb_off_total_sectors: u32 = 19;
const k_t_byte_mask: u16 = 0xFF;

const k_sd_block: u32 = 512;
const k_sd_cmd_len: u32 = 6;
const k_sd_resp_cap: usize = 520;
const k_sd_cmd_start: u8 = 0x40;
const k_sd_cmd_mask: u8 = 0xC0;
const k_sd_idx_mask: u8 = 0x3F;
const k_sd_idle: u8 = 0xFF;
const k_sd_tok_data: u8 = 0xFE;
const k_sd_r1_idle: u8 = 0x01;
const k_sd_r1_ready: u8 = 0x00;
const k_sd_byte_mask: u16 = 0xFF;
const k_sd_byte_bits: u5 = 8;
const k_sd_r7_len: u32 = 5;
const k_sd_arg_sh0: u5 = 24;
const k_sd_arg_sh1: u5 = 16;
const k_sd_cmd8_echo: u8 = 0xAA;
const k_sd_ocr_pwrccs: u8 = 0xC0;
const k_sd_ocr_volt: u8 = 0x80;
const k_sd_csd_v2: u8 = 0x40;
const k_sd_csd_csize: u8 = 0x0F;
const k_sd_csd_len: u32 = 16;
const k_sd_csd_off: usize = 9;

const k_sd_idx_cmd0: u8 = 0;
const k_sd_idx_cmd8: u8 = 8;
const k_sd_idx_cmd9: u8 = 9;
const k_sd_idx_cmd16: u8 = 16;
const k_sd_idx_cmd17: u8 = 17;
const k_sd_idx_acmd41: u8 = 41;
const k_sd_idx_cmd55: u8 = 55;
const k_sd_idx_cmd58: u8 = 58;

const SdCard = struct {
    image: [*]const u8 = undefined,
    image_len: u32 = 0,
    collecting: bool = false,
    app_cmd: bool = false,
    ready: bool = false,
    cmd: [k_sd_cmd_len]u8 = @splat(0),
    cmd_idx: u32 = 0,
    resp: [k_sd_resp_cap]u8 = @splat(0),
    resp_len: u32 = 0,
    resp_pos: u32 = 0,
};

fn sdCmdReadOcr(card: *SdCard, r1: u8) void {
    card.resp[0] = r1;
    card.resp[1] = k_sd_ocr_pwrccs;
    card.resp[2] = k_sd_idle;
    card.resp[3] = k_sd_ocr_volt;
    card.resp[4] = 0;
    card.resp_len = k_sd_r7_len;
}

fn sdCmdSendCsd(card: *SdCard) void {
    card.resp[0] = k_sd_r1_ready;
    card.resp[1] = k_sd_tok_data;
    var csd: [k_sd_csd_len]u8 = @splat(0);
    csd[0] = k_sd_csd_v2;
    csd[k_sd_csd_off] = k_sd_csd_csize;
    @memcpy(card.resp[2 .. 2 + k_sd_csd_len], &csd);
    const crc9 = sdmmc.core.crc16(@ptrCast(&card.resp[2]), k_sd_csd_len);
    card.resp[2 + k_sd_csd_len] = @intCast(crc9 >> @as(u4, k_sd_byte_bits));
    card.resp[2 + k_sd_csd_len + 1] = @intCast(crc9 & k_sd_byte_mask);
    card.resp_len = 2 + k_sd_csd_len + 2;
}

fn sdCmdReadBlock(card: *SdCard, arg: u32) void {
    card.resp[0] = k_sd_r1_ready;
    card.resp[1] = k_sd_tok_data;
    const off: u32 = arg * k_sd_block;
    for (0..k_sd_block) |i| {
        const a: u32 = off + @as(u32, @intCast(i));
        card.resp[2 + i] = if (a < card.image_len) card.image[a] else 0;
    }
    const crc17 = sdmmc.core.crc16(@ptrCast(&card.resp[2]), k_sd_block);
    card.resp[2 + k_sd_block] = @intCast(crc17 >> @as(u4, k_sd_byte_bits));
    card.resp[2 + k_sd_block + 1] = @intCast(crc17 & k_sd_byte_mask);
    card.resp_len = 2 + k_sd_block + 2;
}

fn sdReplyR1(card: *SdCard, status: u8) void {
    card.resp[0] = status;
    card.resp_len = 1;
}

fn sdCmdSendIfCond(card: *SdCard) void {
    card.resp[0] = k_sd_r1_idle;
    card.resp[1] = 0;
    card.resp[2] = 0;
    card.resp[3] = 1;
    card.resp[4] = k_sd_cmd8_echo;
    card.resp_len = k_sd_r7_len;
}

fn sdProcessCmd(card: *SdCard) void {
    const idx = card.cmd[0] & k_sd_idx_mask;
    const arg: u32 = (@as(u32, card.cmd[1]) << k_sd_arg_sh0) |
        (@as(u32, card.cmd[2]) << k_sd_arg_sh1) |
        (@as(u32, card.cmd[3]) << k_sd_byte_bits) |
        @as(u32, card.cmd[4]);
    const was_app = card.app_cmd;
    card.app_cmd = false;
    card.resp_pos = 0;
    card.resp_len = 0;
    const r1: u8 = if (card.ready) k_sd_r1_ready else k_sd_r1_idle;

    if ((idx == k_sd_idx_acmd41) and was_app) {
        card.ready = true;
        sdReplyR1(card, k_sd_r1_ready);
        return;
    }
    switch (idx) {
        k_sd_idx_cmd0 => sdReplyR1(card, k_sd_r1_idle),
        k_sd_idx_cmd8 => sdCmdSendIfCond(card),
        k_sd_idx_cmd55 => {
            card.app_cmd = true;
            sdReplyR1(card, k_sd_r1_idle);
        },
        k_sd_idx_cmd58 => sdCmdReadOcr(card, r1),
        k_sd_idx_cmd16 => sdReplyR1(card, k_sd_r1_ready),
        k_sd_idx_cmd9 => sdCmdSendCsd(card),
        k_sd_idx_cmd17 => sdCmdReadBlock(card, arg),
        else => sdReplyR1(card, r1),
    }
}

fn sdExchange(card: *SdCard, tx: u8) u8 {
    if (card.resp_pos < card.resp_len) {
        const b = card.resp[card.resp_pos];
        card.resp_pos += 1;
        return b;
    }
    if (card.collecting) {
        card.cmd[card.cmd_idx] = tx;
        card.cmd_idx += 1;
        if (card.cmd_idx >= k_sd_cmd_len) {
            card.collecting = false;
            sdProcessCmd(card);
        }
        return k_sd_idle;
    }
    if ((tx & k_sd_cmd_mask) == k_sd_cmd_start) {
        card.collecting = true;
        card.cmd[0] = tx;
        card.cmd_idx = 1;
    }
    return k_sd_idle;
}

fn tSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) u16 {
    _ = ctx;
    _ = hz;
    return k_ok_u16;
}

fn tCs(ctx: ?*anyopaque, asserted: bool) callconv(.c) u16 {
    _ = ctx;
    _ = asserted;
    return k_ok_u16;
}

fn tXfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16 {
    const card: *SdCard = @ptrCast(@alignCast(ctx.?));
    for (0..len) |i| {
        const out_b: u8 = if (tx) |t| t[i] else k_sd_idle;
        const in_b: u8 = sdExchange(card, out_b);
        if (rx) |r| {
            r[i] = in_b;
        }
    }
    return k_ok_u16;
}

const k_disk_block_size: u32 = 512;
const k_disk_blocks_fat16: u32 = 8 * 1024;
const k_bpb_off_secperfat: u32 = 22;
const k_bpb_sig_off_a: u32 = 510;
const k_bpb_sig_off_b: u32 = 511;
const k_bpb_sig_a: u8 = 0x55;
const k_bpb_sig_b: u8 = 0xAA;
const k_bg_argb: u32 = 0xFF000000;

const MemDisk = struct {
    bytes: [@as(usize, k_disk_blocks_fat16) * @as(usize, k_disk_block_size)]u8 = @splat(0),
    block_count: u32 = k_disk_blocks_fat16,
};

var s_disk: MemDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) callconv(.c) u16 {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if ((lba + count) > d.block_count) return fw_core.err.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const n: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(buf[0..n], d.bytes[off .. off + n]);
    return k_ok_u16;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) callconv(.c) u16 {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if ((lba + count) > d.block_count) return fw_core.err.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const n: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(d.bytes[off .. off + n], buf[0..n]);
    return k_ok_u16;
}

fn memCap(ctx: ?*anyopaque, block_count: *u64, block_size: *u32) callconv(.c) u16 {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_disk_block_size;
    return k_ok_u16;
}

fn put16(p: [*]u8, off: u32, v: u16) void {
    p[off] = @intCast(v & k_t_byte_mask);
    p[off + 1] = @intCast((v >> 8) & k_t_byte_mask);
}

fn buildFat16() void {
    @memset(&s_disk.bytes, 0);
    const b: [*]u8 = &s_disk.bytes;
    put16(b, k_t_bpb_off_bytes_per_sector, @intCast(k_disk_block_size));
    b[k_t_bpb_off_sectors_per_clus] = 1;
    put16(b, k_t_bpb_off_reserved_sectors, 1);
    b[16] = 2;
    put16(b, k_t_bpb_off_root_entries, 16);
    put16(b, k_t_bpb_off_total_sectors, @intCast(k_disk_blocks_fat16));
    put16(b, k_bpb_off_secperfat, 32);
    b[k_bpb_sig_off_a] = k_bpb_sig_a;
    b[k_bpb_sig_off_b] = k_bpb_sig_b;
}

const k_font_cap: usize = 2 * 1024 * 1024;
const k_fb_w: u16 = 384;
const k_fb_h: u16 = 256;
const k_font_px: u16 = 18;

var s_src_font: [k_font_cap]u8 = @splat(0);
var s_card_font: [k_font_cap]u8 = @splat(0);
var s_font_len: u32 = 0;
var s_card: SdCard = .{};
var s_fb: [@as(usize, k_fb_w) * @as(usize, k_fb_h)]u32 = @splat(0);
var s_engine: c.reflow_t = std.mem.zeroes(c.reflow_t);

fn loadSrcFont() bool {
    const p = test_build_options.repo_root ++ "/libs/fw_fonts/Literata-Regular.ttf";
    const slice = std.Io.Dir.cwd().readFile(std.testing.io, p, &s_src_font) catch return false;
    if (slice.len < 16) return false;
    s_font_len = @intCast(slice.len);
    return true;
}

fn sdReflowPopulateCard() !void {
    var mem_backend = std.mem.zeroes(fw_fs.Backend);
    mem_backend.read_block = memRead;
    mem_backend.write_block = memWrite;
    mem_backend.get_capacity = memCap;
    mem_backend.ctx = &s_disk;

    buildFat16();
    var setup: ?*fw_fs.Mount = null;
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_mount(&mem_backend, &setup));
    var wf: ?*fw_fs.File = null;
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_open(setup, "FONT.OTF", fw_fs.mode_write, &wf));
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_write(wf, &s_src_font, s_font_len));
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_close(wf));
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_unmount(setup));
}

fn sdReflowReadFontBack() !void {
    s_card = .{
        .image = &s_disk.bytes,
        .image_len = s_disk.block_count * k_disk_block_size,
    };
    const trans = sdmmc.Transport{
        .set_clock = tSetClock,
        .cs = tCs,
        .xfer = tXfer,
        .ctx = &s_card,
    };
    try std.testing.expectEqual(k_ok_u16, sdmmc.abi.ra8_sdmmc_spi_init(&trans));

    var sd_backend = std.mem.zeroes(fw_fs.Backend);
    try std.testing.expectEqual(k_ok_u16, sdmmc.abi.ra8_sdmmc_spi_bind_fs_backend(&sd_backend));
    var mnt: ?*fw_fs.Mount = null;
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_mount(&sd_backend, &mnt));
    var rf: ?*fw_fs.File = null;
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_open(mnt, "FONT.OTF", fw_fs.mode_read, &rf));
    var got: u32 = 0;
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_read(rf, &s_card_font, @intCast(k_font_cap), &got));
    try std.testing.expectEqual(s_font_len, got);
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_close(rf));
    try std.testing.expectEqualSlices(u8, s_src_font[0..s_font_len], s_card_font[0..s_font_len]);
    try std.testing.expectEqual(k_ok_u16, fw_fs.abi.ra8_fs_unmount(mnt));
}

fn sdReflowRenderAndCount() !void {
    try std.testing.expectEqual(
        k_ok_u16,
        fw_gfx_init(&s_fb, k_fb_w, k_fb_h, k_ra8_gfx_format_argb8888),
    );
    try std.testing.expectEqual(k_ok_u16, fw_gfx_clear(k_bg_argb));

    s_engine = std.mem.zeroes(c.reflow_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(k_fb_w, k_fb_h, &s_card_font, s_font_len, k_font_px, 0xFFFFFFFF, 0xFF4080FF, &s_engine),
    );
    const xhtml = "<html><body><p>This font was read off an SD card model " ++
        "over the real SPI driver.</p></body></html>";
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_engine, xhtml.ptr, @intCast(xhtml.len), &pages),
    );
    try std.testing.expect(pages >= 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));

    var ink: u32 = 0;
    for (s_fb) |pixel| {
        if (pixel != k_bg_argb) ink += 1;
    }
    try std.testing.expect(ink > 0);
}

test "SD card (SPI) serves FAT font -> fw_fs -> reflow" {
    if (!loadSrcFont()) return;
    try sdReflowPopulateCard();
    try sdReflowReadFontBack();
    try sdReflowRenderAndCount();
    _ = ra8_sdmmc_spi_deinit();
}
