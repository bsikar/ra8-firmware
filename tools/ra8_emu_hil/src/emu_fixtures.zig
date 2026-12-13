//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Emulator smoke fixtures: deterministic stored-ZIP EPUB packing, P6 PPM distinct color counting,
//! emulator extra-args lookup, and UART expected banner resolution.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const sd_apps = [_][]const u8{ "sd_font_render", "tz_secure_only_sd" };
pub const button_apps = [_][]const u8{"gpio_input_demo"};
pub const touch_click_apps = [_][]const u8{"touch_demo"};
pub const click_apps = [_][]const u8{ "battery_monitor_demo", "imu_lsm6dso_demo", "smbus_demo" };

pub const uart_banner_apps = [_][]const u8{
    "uart_hello",
    "ra8_io_demo",
    "ra8_io_sdram_demo",
    "compress_demo",
    "ra8_io_sd_demo",
    "ra8_io_sdhi_demo",
    "ra8_sdhi_card_demo",
    "ra8_io_xspi_demo",
    "ra8_io_fsfmt_demo",
    "ra8_io_cache_demo",
    "epaper_refresh",
    "modem_at_demo",
    "battery_monitor_demo",
    "bkup_survival_demo",
    "ereader_chrome",
    "ereader_image",
    "ereader_link",
    "ereader_align",
    "ereader_table",
    "reflow_content",
    "ereader_input",
    "ereader_cover",
    "ereader_svg",
    "ereader_imgfmt",
    "ereader_jpeg",
    "ereader_longstrip",
    "ereader_manga",
    "ereader_zoom",
    "epub_parse",
    "epub_stress",
    "translate_eval_e2e",
    "widget_app",
    "widget_app_demo",
    "glcdc_render",
    "bscan_selftest",
    "keyboard",
    "smbus_demo",
    "crc_demo",
    "adc_b_demo",
    "agt_periodic",
    "i2c_loopback",
    "eth_loopback",
    "eth_gptp_timestamp_demo",
    "crypto_aes_demo",
    "dma_memcopy_demo",
    "rtc_alarm",
    "elc_event_demo",
    "timer_capture_demo",
    "drw_fill_demo",
    "drw_blend_demo",
    "dtc_transfer_demo",
    "cac_accuracy_demo",
    "lvd_monitor_demo",
    "pdg_delay_demo",
    "dotf_selftest_demo",
    "ecc_monitor_demo",
    "mem_ecc_fault_demo",
    "wdt_reset_recovery_demo",
    "lpm_idle_demo",
    "lpm_periodic_idle",
    "import_reader",
};

fn collectDirFiles(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    rel_prefix: []const u8,
    paths: *std.ArrayList([]const u8),
) !void {
    var names: std.ArrayList([]const u8) = .empty;
    var subdirs: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .file) {
            try names.append(allocator, try allocator.dupe(u8, entry.name));
        } else if (entry.kind == .directory) {
            try subdirs.append(allocator, try allocator.dupe(u8, entry.name));
        }
    }
    std.mem.sort([]const u8, names.items, {}, fs_util.strLessThan);
    std.mem.sort([]const u8, subdirs.items, {}, fs_util.strLessThan);
    for (names.items) |n| {
        const p = if (rel_prefix.len == 0) n else try std.fmt.allocPrint(allocator, "{s}/{s}", .{ rel_prefix, n });
        try paths.append(allocator, p);
    }
    for (subdirs.items) |sd| {
        var child = try dir.openDir(io, sd, .{ .iterate = true });
        defer child.close(io);
        const child_prefix = if (rel_prefix.len == 0) sd else try std.fmt.allocPrint(allocator, "{s}/{s}", .{ rel_prefix, sd });
        try collectDirFiles(allocator, io, child, child_prefix, paths);
    }
}

/// Pack all files in `input_dir` into a deterministic uncompressed EPUB ZIP at `out_epub`,
/// placing `mimetype` first followed by all remaining files in sorted order.
pub fn packEpubDir(allocator: std.mem.Allocator, io: std.Io, input_dir: []const u8, out_epub: []const u8) !void {
    var root = try std.Io.Dir.cwd().openDir(io, input_dir, .{ .iterate = true });
    defer root.close(io);

    var rel_paths: std.ArrayList([]const u8) = .empty;
    try collectDirFiles(allocator, io, root, "", &rel_paths);
    std.mem.sort([]const u8, rel_paths.items, {}, fs_util.strLessThan);

    var entries: std.ArrayList(fs_util.ZipEntry) = .empty;
    var has_mimetype = false;
    for (rel_paths.items) |rp| {
        if (std.mem.eql(u8, rp, "mimetype")) {
            has_mimetype = true;
            const full = try std.fs.path.join(allocator, &.{ input_dir, rp });
            try entries.append(allocator, .{ .name = rp, .data = try fs_util.readFileAlloc(allocator, io, full) });
            break;
        }
    }
    if (!has_mimetype) {
        try entries.append(allocator, .{ .name = "mimetype", .data = "application/epub+zip" });
    }
    for (rel_paths.items) |rp| {
        if (has_mimetype and std.mem.eql(u8, rp, "mimetype")) continue;
        const full = try std.fs.path.join(allocator, &.{ input_dir, rp });
        try entries.append(allocator, .{ .name = rp, .data = try fs_util.readFileAlloc(allocator, io, full) });
    }
    try fs_util.writeStoredZip(allocator, io, entries.items, out_epub);
}

fn isPpmSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n' or c == '\x0b' or c == '\x0c';
}

/// Count distinct 24-bit RGB colors in a binary P6 PPM image; returns 0 on invalid/corrupt files.
pub fn countPpmColors(allocator: std.mem.Allocator, bytes: []const u8) !usize {
    if (bytes.len < 3 or !std.mem.eql(u8, bytes[0..2], "P6")) return 0;
    var i: usize = 2;
    var nums: [3]usize = .{ 0, 0, 0 };
    for (&nums) |*slot| {
        while (i < bytes.len) {
            if (isPpmSpace(bytes[i])) {
                i += 1;
            } else if (bytes[i] == '#') {
                while (i < bytes.len and bytes[i] != '\n') i += 1;
            } else {
                break;
            }
        }
        const start = i;
        while (i < bytes.len and !isPpmSpace(bytes[i])) i += 1;
        if (i == start) return 0;
        slot.* = std.fmt.parseInt(usize, bytes[start..i], 10) catch return 0;
    }
    if (i >= bytes.len or !isPpmSpace(bytes[i])) return 0;
    i += 1;
    const width = nums[0];
    const height = nums[1];
    if (width == 0 or height == 0) return 0;
    const pixel_bytes = std.math.mul(usize, std.math.mul(usize, width, height) catch return 0, 3) catch return 0;
    const avail = if (i < bytes.len) @min(pixel_bytes, bytes.len - i) else 0;
    const px = bytes[i .. i + avail];
    if (px.len < 3) return 0;

    // 2 MiB bitset over 2^24 RGB values gives O(N) counting without hash growth.
    const bitset_len = (1 << 24) / 8;
    const seen = try allocator.alloc(u8, bitset_len);
    defer allocator.free(seen);
    @memset(seen, 0);

    var unique: usize = 0;
    var off: usize = 0;
    while (off + 2 < px.len) : (off += 3) {
        const rgb: u24 = (@as(u24, px[off]) << 16) | (@as(u24, px[off + 1]) << 8) | @as(u24, px[off + 2]);
        const byte_idx = rgb >> 3;
        const mask = @as(u8, 1) << @as(u3, @intCast(rgb & 7));
        if ((seen[byte_idx] & mask) == 0) {
            seen[byte_idx] |= mask;
            unique += 1;
        }
    }
    return unique;
}

fn sliceContains(haystack: []const []const u8, needle: []const u8) bool {
    for (haystack) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

pub fn formatEmuExtraArgs(
    allocator: std.mem.Allocator,
    app: []const u8,
    sd_image: []const u8,
    button_sw1_script: []const u8,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    if (sliceContains(&sd_apps, app) and sd_image.len > 0) {
        try out.print(allocator, "--sd {s} ", .{sd_image});
    }
    if (sliceContains(&button_apps, app) and button_sw1_script.len > 0) {
        try out.print(allocator, "--touch @{s} ", .{button_sw1_script});
    }
    if (sliceContains(&touch_click_apps, app)) {
        try out.appendSlice(allocator, "--touch 250,250 ");
    }
    if (sliceContains(&click_apps, app)) {
        try out.appendSlice(allocator, "--click ");
    }
    return out.toOwnedSlice(allocator);
}

pub fn uartExpectOverride(app: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, app, "touch_demo")) return "touch: open=OK pts=1 x=250 y=250";
    if (std.mem.eql(u8, app, "lpm_deep_sleep_demo")) return "lpm_deep: woke";
    return null;
}

fn findAppHilConf(allocator: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, prefix: []const u8, app: []const u8) !?[]u8 {
    var subdirs: std.ArrayList([]const u8) = .empty;
    var has_hil = false;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .file and std.mem.eql(u8, entry.name, "hil.conf")) {
            has_hil = true;
        } else if (entry.kind == .directory) {
            if (std.mem.eql(u8, entry.name, "build") or entry.name[0] == '.') continue;
            try subdirs.append(allocator, try allocator.dupe(u8, entry.name));
        }
    }
    if (has_hil and std.mem.eql(u8, std.fs.path.basename(prefix), app)) {
        return try std.fmt.allocPrint(allocator, "{s}/hil.conf", .{prefix});
    }
    std.mem.sort([]const u8, subdirs.items, {}, fs_util.strLessThan);
    for (subdirs.items) |sd| {
        var child = dir.openDir(io, sd, .{ .iterate = true }) catch continue;
        defer child.close(io);
        const cp = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ prefix, sd });
        if (try findAppHilConf(allocator, io, child, cp, app)) |found| return found;
    }
    return null;
}

pub fn parseHilExpect(hil_conf_text: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, hil_conf_text, '\n');
    while (lines.next()) |raw| {
        const line = fs_util.trimWhitespace(raw);
        if (line.len == 0 or line[0] == '#') continue;
        if (std.mem.startsWith(u8, line, "HIL_EXPECT=")) {
            return fs_util.unquote(line["HIL_EXPECT=".len..]);
        }
    }
    return null;
}

pub fn resolveUartExpect(allocator: std.mem.Allocator, io: std.Io, repo_root: []const u8, app: []const u8) !?[]const u8 {
    if (uartExpectOverride(app)) |ov| return ov;
    if (!sliceContains(&uart_banner_apps, app)) return null;
    const examples_dir_path = try std.fs.path.join(allocator, &.{ repo_root, "examples" });
    var ex_dir = std.Io.Dir.cwd().openDir(io, examples_dir_path, .{ .iterate = true }) catch return null;
    defer ex_dir.close(io);
    const hil_path = (try findAppHilConf(allocator, io, ex_dir, examples_dir_path, app)) orelse return null;
    const text = fs_util.readFileAlloc(allocator, io, hil_path) catch return null;
    return parseHilExpect(text);
}
