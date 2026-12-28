//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Legacy `<app>/hil.conf` parser + canonical `emu_fixtures` converter into
//! strongly-typed `<app>/verify.zon` (`VerifyManifest`).
//!
//! Consolidates `hil.conf`, `HIL_EMU_ARGS`, `scripts/emu/emu_fixtures.sh`,
//! `tools/ra8_emu_hil/src/emu_fixtures.zig`, and `scripts/emu/smoke_apps.sh`
//! into typed `.shared.fixtures` and `.eil` fields — eliminating `HIL_EMU_ARGS`.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const schema = @import("schema.zig");
const app_zon = @import("app_zon.zig");
const hil_lanes = @import("hil_lanes.zig");

pub const LegacyHilConf = struct {
    mode: []const u8 = "",
    expect: ?[]const u8 = null,
    expect_short_ok: bool = false,
    expect_negative: ?[]const u8 = null,
    timeout_s: ?u32 = null,
    probe_symbol: ?[]const u8 = null,
    probe_min_advance: ?u64 = null,
    probe_seconds: ?u32 = null,
    probe_boot_s: ?u32 = null,
    probe_failure_symbol: ?[]const u8 = null,
    probe_max_failure: ?u64 = null,
    emu_args: ?[]const u8 = null,
    emu_max_chunks: ?u64 = null,
    post_power_cycle_halt: bool = false,
    provision_wifi: bool = false,
    self_build: bool = false,
    frame_width: ?u32 = null,
    frame_height: ?u32 = null,
    board_ip: ?[]const u8 = null,
    port: ?u16 = null,
    proto: ?[]const u8 = null,
    payload_bytes: ?u32 = null,
    boot_timeout_s: ?u32 = null,
    probe_timeout_s: ?u32 = null,
    rtt_buf_symbol: ?[]const u8 = null,
    rtt_buf_bytes: ?u32 = null,
};

fn unquote(raw: []const u8) []const u8 {
    const trimmed = fs_util.trimWhitespace(raw);
    if (trimmed.len >= 2) {
        if ((trimmed[0] == '"' and trimmed[trimmed.len - 1] == '"') or
            (trimmed[0] == '\'' and trimmed[trimmed.len - 1] == '\''))
        {
            return trimmed[1 .. trimmed.len - 1];
        }
    }
    return trimmed;
}

fn parseBoolFlag(v: []const u8) bool {
    return std.mem.eql(u8, v, "1") or std.mem.eql(u8, v, "true") or std.mem.eql(u8, v, "yes");
}

pub fn parseLegacyHilConf(alloc: std.mem.Allocator, text: []const u8) !LegacyHilConf {
    var out: LegacyHilConf = .{};
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const line = fs_util.trimWhitespace(raw_line);
        if (line.len == 0 or line[0] == '#') continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const key = fs_util.trimWhitespace(line[0..eq]);
        const val = unquote(line[eq + 1 ..]);

        if (std.mem.eql(u8, key, "HIL_MODE")) {
            out.mode = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_EXPECT")) {
            out.expect = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_EXPECT_SHORT_OK")) {
            out.expect_short_ok = parseBoolFlag(val);
        } else if (std.mem.eql(u8, key, "HIL_EXPECT_NEGATIVE")) {
            out.expect_negative = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_TIMEOUT_S")) {
            out.timeout_s = try std.fmt.parseInt(u32, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_PROBE_SYMBOL")) {
            out.probe_symbol = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_PROBE_MIN_ADVANCE")) {
            out.probe_min_advance = try std.fmt.parseInt(u64, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_PROBE_SECONDS")) {
            out.probe_seconds = try std.fmt.parseInt(u32, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_PROBE_BOOT_S")) {
            out.probe_boot_s = try std.fmt.parseInt(u32, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_PROBE_FAILURE_SYMBOL")) {
            out.probe_failure_symbol = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_PROBE_MAX_FAILURE")) {
            out.probe_max_failure = try std.fmt.parseInt(u64, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_EMU_ARGS")) {
            out.emu_args = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_EMU_MAX_CHUNKS")) {
            out.emu_max_chunks = try std.fmt.parseInt(u64, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_POST_POWER_CYCLE_HALT")) {
            out.post_power_cycle_halt = parseBoolFlag(val);
        } else if (std.mem.eql(u8, key, "HIL_PROVISION_WIFI")) {
            out.provision_wifi = parseBoolFlag(val);
        } else if (std.mem.eql(u8, key, "HIL_SELF_BUILD")) {
            out.self_build = parseBoolFlag(val);
        } else if (std.mem.eql(u8, key, "HIL_FRAME_WIDTH")) {
            out.frame_width = try std.fmt.parseInt(u32, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_FRAME_HEIGHT")) {
            out.frame_height = try std.fmt.parseInt(u32, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_BOARD_IP")) {
            out.board_ip = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_PORT")) {
            out.port = try std.fmt.parseInt(u16, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_PROTO")) {
            out.proto = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_PAYLOAD_BYTES")) {
            out.payload_bytes = try std.fmt.parseInt(u32, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_BOOT_TIMEOUT_S")) {
            out.boot_timeout_s = try std.fmt.parseInt(u32, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_PROBE_TIMEOUT_S")) {
            out.probe_timeout_s = try std.fmt.parseInt(u32, val, 10);
        } else if (std.mem.eql(u8, key, "HIL_RTT_BUF_SYMBOL")) {
            out.rtt_buf_symbol = try alloc.dupe(u8, val);
        } else if (std.mem.eql(u8, key, "HIL_RTT_BUF_BYTES")) {
            out.rtt_buf_bytes = try std.fmt.parseInt(u32, val, 10);
        }
    }
    return out;
}

fn parseMode(raw: []const u8) !schema.VerifyMode {
    if (std.mem.eql(u8, raw, "uart_scrape")) return .uart_scrape;
    if (std.mem.eql(u8, raw, "alive")) return .alive;
    if (std.mem.eql(u8, raw, "jlink_memprobe")) return .jlink_memprobe;
    if (std.mem.eql(u8, raw, "rtt_scrape")) return .rtt_scrape;
    if (std.mem.eql(u8, raw, "hil_eth_tcp") or std.mem.eql(u8, raw, "eth_tcp")) return .eth_tcp;
    if (std.mem.eql(u8, raw, "c6_camera_livestream")) return .c6_camera_livestream;
    return error.UnknownHilMode;
}

pub fn splitNegativePatterns(alloc: std.mem.Allocator, raw: ?[]const u8) ![]const []const u8 {
    const s = raw orelse return &.{};
    if (s.len == 0) return &.{};
    var out: std.ArrayList([]const u8) = .empty;
    var depth: usize = 0;
    var start: usize = 0;
    for (s, 0..) |c, i| {
        if (c == '(') depth += 1 else if (c == ')' and depth > 0) depth -= 1 else if (c == '|' and depth == 0) {
            if (i > start) try out.append(alloc, try alloc.dupe(u8, s[start..i]));
            start = i + 1;
        }
    }
    if (start < s.len) try out.append(alloc, try alloc.dupe(u8, s[start..]));
    return out.toOwnedSlice(alloc);
}

fn parseTouchSequence(alloc: std.mem.Allocator, spec: []const u8) ![]const schema.TouchTap {
    var taps: std.ArrayList(schema.TouchTap) = .empty;
    var pairs = std.mem.splitScalar(u8, spec, ',');
    while (pairs.next()) |pair| {
        const p = fs_util.trimWhitespace(pair);
        if (p.len == 0) continue;
        const sep = std.mem.indexOfScalar(u8, p, ':') orelse return error.InvalidTouchSeq;
        const x = try std.fmt.parseInt(u16, p[0..sep], 10);
        const y = try std.fmt.parseInt(u16, p[sep + 1 ..], 10);
        try taps.append(alloc, .{ .x = x, .y = y });
    }
    if (taps.items.len == 0) return error.InvalidTouchSeq;
    return taps.toOwnedSlice(alloc);
}

const ParsedEmuArgs = struct {
    usb_loop: bool = false,
    click_board: bool = false,
    device_override: ?schema.DeviceOverride = null,
    touch_script: schema.TouchScript = .none,
};

pub fn parseLegacyEmuArgs(alloc: std.mem.Allocator, raw_opt: ?[]const u8) !ParsedEmuArgs {
    var out: ParsedEmuArgs = .{};
    const raw = raw_opt orelse return out;
    var it = std.mem.tokenizeAny(u8, raw, " \t");
    while (it.next()) |tok| {
        if (std.mem.eql(u8, tok, "--usbhs-loop") or std.mem.eql(u8, tok, "--usb-loop")) {
            out.usb_loop = true;
        } else if (std.mem.eql(u8, tok, "--part") or std.mem.eql(u8, tok, "--device")) {
            const val = it.next() orelse return error.InvalidEmuArgs;
            out.device_override = schema.DeviceOverride.fromBoardOrPart(val) orelse return error.UnknownDeviceOverride;
        } else if (std.mem.eql(u8, tok, "--touch-seq")) {
            const val = it.next() orelse return error.InvalidEmuArgs;
            out.touch_script = .{ .sequence = try parseTouchSequence(alloc, val) };
        } else if (std.mem.eql(u8, tok, "--click")) {
            out.click_board = true;
        } else {
            return error.UnsupportedLegacyEmuArg;
        }
    }
    return out;
}

const blank_fat16_sd_apps = [_][]const u8{
    "ra8_io_sd_demo",
    "ra8_io_sdhi_demo",
    "ra8_sdhi_card_demo",
    "tz_secure_only_sd",
};

const blank_fat32_sd_apps = [_][]const u8{
    "fs_format_mount",
    "epub_open",
    "epub_toc",
    "pagecache",
    "usb_selftest_microsd",
};

const click_board_apps = [_][]const u8{
    "battery_monitor_demo",
    "imu_lsm6dso_demo",
    "smbus_demo",
};

const eil_gate_apps = [_][]const u8{
    // Curated ek-ra8d2 EIL gate (full superset of former smoke.sh + TrustZone/IPC apps)
    "blink",
    "lcd_color_cycle",
    "display_pal_animation",
    "ereader_chrome",
    "ereader_input",
    "bscan_selftest",
    "keyboard",
    "touch_demo",
    "uart_hello",
    "gpt_irq_demo",
    "ssie_audio_loop",
    "crc_demo",
    "doc_demo",
    "canfd_loopback",
    "imu_lsm6dso_demo",
    "smbus_demo",
    "battery_monitor_demo",
    "gpio_input_demo",
    "adc_b_demo",
    "agt_periodic",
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
    "bkup_survival_demo",
    "reset_cause_demo",
    "wdt_reset_recovery_demo",
    "lpm_idle_demo",
    "lpm_deep_sleep_demo",
    "lpm_periodic_idle",
    "widget_app",
    "widget_app_demo",
    "glcdc_render",
    "acmphs_compare",
    "can_classic_loopback",
    "canfd_filter_demo",
    "dac_b_demo",
    "dac_waveform",
    "gpt_capture_input",
    "gpt_dma_demo",
    "gpt_one_shot_demo",
    "gpt_pwm_demo",
    "gpt_three_phase_demo",
    "i2c_loopback",
    "flash_journal",
    "eth_loopback",
    "eth_gptp_timestamp_demo",
    "clock_check",
    "crypto_aes_demo",
    "dualcore_background_m33",
    "dualcore_mailbox",
    "i3c_i2c_peripheral_demo",
    "epaper_refresh",
    "modem_at_demo",
    "compress_demo",
    "cpu1_pingpong_ipc",
    "secure_boot_ns_hil",
    "tz_rtos_demo",
    // FPB single-board EIL targets
    "blink_fpb_ra8e1",
    "blink_fpb_ra4t1",
    // RA8P1 foundation EIL targets
    "blink_ra8p1",
    "cpu1_pingpong_ra8p1",
    "npu_smoke",
    "npu_vela",
    "npu_infer",
    "npu_vela_conv",
    "npu_mve_e2e",
};

pub fn applyLegacyFixtures(app_name: []const u8, fixtures: *schema.FixturesSpec, eil: *schema.EilExtensions) void {
    if (fs_util.sliceContainsStr(&blank_fat16_sd_apps, app_name)) {
        fixtures.sd_card = .{ .blank = .{ .size_mib = 64, .fs = .fat16 } };
    } else if (fs_util.sliceContainsStr(&blank_fat32_sd_apps, app_name)) {
        fixtures.sd_card = .{ .blank = .{ .size_mib = 64, .fs = .fat32 } };
    } else if (std.mem.eql(u8, app_name, "import_reader")) {
        fixtures.sd_card = .{ .prepopulated = .{ .recipe = .import_reader_epub } };
    } else if (std.mem.eql(u8, app_name, "sd_font_render")) {
        fixtures.sd_card = .{ .prepopulated = .{ .recipe = .font_otf } };
    }

    if (fs_util.sliceContainsStr(&click_board_apps, app_name)) {
        fixtures.click_board = true;
    }

    if (fixtures.touch_script == .none) {
        if (std.mem.eql(u8, app_name, "gpio_input_demo")) {
            fixtures.touch_script = .sw1_down;
        } else if (std.mem.eql(u8, app_name, "touch_demo")) {
            fixtures.touch_script = .{ .tap = .{ .x = 250, .y = 250 } };
        }
    }

    if (std.mem.eql(u8, app_name, "ereader_ui")) {
        eil.display = .{
            .min_unique_colors = 6,
            .golden_file = "tests/golden/ereader_chrome",
        };
    } else if (std.mem.eql(u8, app_name, "sd_font_render")) {
        eil.display = .{
            .min_unique_colors = 6,
        };
    }

    if (std.mem.eql(u8, app_name, "psa_crypto_hil")) {
        eil.budgets.max_instructions = 80_000_000;
    } else if (std.mem.eql(u8, app_name, "fs_format_mount")) {
        eil.budgets.max_instructions = 100_000_000;
    } else if (std.mem.eql(u8, app_name, "wdt_reset_recovery_demo")) {
        eil.budgets.max_virtual_ms = 35_000;
        eil.hardware_truth.wdt_underflows = .{ .min = 1 };
    } else if (std.mem.eql(u8, app_name, "tz_nsc_cgc_usb")) {
        eil.budgets.max_virtual_ms = 12_000;
        eil.budgets.max_instructions = 2_000_000_000;
    }

    if (!fs_util.sliceContainsStr(&eil_gate_apps, app_name)) {
        eil.enabled = false;
        if (std.mem.eql(u8, app_name, "tz_nsc_cgc_usb")) {
            eil.skip_reason = "HIL-only: NS busy-loop USBHS-USBFS wait (>1.2B insns)";
        } else {
            eil.skip_reason = "HIL-only (not in EIL gate)";
        }
    }
}

pub fn convertLegacyToManifest(
    alloc: std.mem.Allocator,
    rel_dir: []const u8,
    app_name: []const u8,
    legacy: LegacyHilConf,
    app_meta: app_zon.AppMeta,
    lanes_cfg: *const hil_lanes.HilLanesConfig,
) !schema.VerifyManifest {
    const mode = try parseMode(legacy.mode);
    const emu_parsed = try parseLegacyEmuArgs(alloc, legacy.emu_args);

    var lane_id: []const u8 = "";
    var sw4_profile: ?[]const u8 = null;

    if (lanes_cfg.findLaneForRelDir(rel_dir)) |lane| {
        lane_id = lane.canonical_id;
        sw4_profile = lane.required_sw4_profile;
    } else if (app_meta.board) |b| {
        lane_id = app_zon.normalizeBoardName(b);
    } else if (emu_parsed.device_override) |dev| {
        lane_id = dev.toBoardName();
    } else {
        lane_id = app_zon.inferBoardFromRelDir(rel_dir);
    }

    if (sw4_profile == null and std.mem.eql(u8, lane_id, "ek-ra8d2")) {
        sw4_profile = "default";
    }

    const lanes_slice = try alloc.alloc([]const u8, 1);
    lanes_slice[0] = lane_id;

    var fixtures: schema.FixturesSpec = .{
        .click_board = emu_parsed.click_board,
        .usb_loop = emu_parsed.usb_loop,
        .ethernet = (mode == .eth_tcp),
        .touch_script = emu_parsed.touch_script,
        .sw4_profile = sw4_profile,
    };

    var eil: schema.EilExtensions = .{
        .device_override = emu_parsed.device_override,
    };

    switch (mode) {
        .jlink_memprobe => eil.budgets.max_virtual_ms = 8000,
        .rtt_scrape => eil.budgets.max_virtual_ms = 3500,
        else => eil.budgets.max_virtual_ms = 5000,
    }

    applyLegacyFixtures(app_name, &fixtures, &eil);

    if (legacy.emu_max_chunks) |chunks| {
        eil.budgets.max_instructions = if (chunks < 1_000_000) chunks * 200 else chunks * 8;
    }

    if (eil.device_override == null and std.mem.eql(u8, lane_id, "ra8p1")) {
        eil.device_override = .ra8p1;
    }

    var memprobe: ?schema.MemprobeSpec = null;
    if (mode == .jlink_memprobe) {
        memprobe = .{
            .symbol = legacy.probe_symbol orelse return error.MissingProbeSymbol,
            .min_advance = legacy.probe_min_advance orelse 1,
            .probe_seconds = legacy.probe_seconds orelse 3,
            .boot_s = legacy.probe_boot_s,
            .failure_symbol = legacy.probe_failure_symbol,
            .max_failure = legacy.probe_max_failure orelse 0,
        };
    }

    var rtt: ?schema.RttSpec = null;
    if (mode == .rtt_scrape) {
        rtt = .{
            .buf_symbol = legacy.rtt_buf_symbol orelse "s_rtt_up_buf",
            .buf_bytes = legacy.rtt_buf_bytes orelse 128,
        };
    }

    var eth_tcp: ?schema.EthTcpSpec = null;
    if (mode == .eth_tcp) {
        const proto: schema.EthProto = if (legacy.proto) |p|
            (if (std.mem.eql(u8, p, "udp")) .udp else .tcp)
        else
            .tcp;
        eth_tcp = .{
            .board_ip = legacy.board_ip orelse return error.MissingBoardIp,
            .port = legacy.port orelse return error.MissingPort,
            .proto = proto,
            .payload_bytes = legacy.payload_bytes orelse 256,
            .boot_timeout_s = legacy.boot_timeout_s orelse 25,
            .probe_timeout_s = legacy.probe_timeout_s orelse 15,
        };
    }

    var camera: ?schema.CameraLivestreamSpec = null;
    if (mode == .c6_camera_livestream) {
        camera = .{
            .frame_width = legacy.frame_width orelse return error.MissingFrameWidth,
            .frame_height = legacy.frame_height orelse return error.MissingFrameHeight,
        };
    }

    if (legacy.provision_wifi) {
        eil.enabled = false;
        eil.skip_reason = "HIL-only: requires physical C6 Wi-Fi bench AP";
    } else if (mode == .c6_camera_livestream) {
        eil.enabled = false;
        eil.skip_reason = "HIL-only: requires physical C6+camera";
    }

    const cpu1_elf_rel: ?[]const u8 = if (std.mem.eql(u8, app_name, "cpu1_pingpong_ra8p1"))
        "zig-out/arm/cpu1_pingpong_ra8p1_cpu1.elf"
    else
        null;

    const neg_list = try splitNegativePatterns(alloc, legacy.expect_negative);

    return .{
        .schema_version = schema.schema_version_current,
        .shared = .{
            .cpu1_elf_rel = cpu1_elf_rel,
            .lanes = lanes_slice,
            .mode = mode,
            .expect = legacy.expect,
            .expect_short_ok = legacy.expect_short_ok,
            .expect_negative = neg_list,
            .hil_timeout_s = legacy.timeout_s orelse 30,
            .boot_dwell_s = if (mode == .alive) legacy.probe_boot_s else null,
            .post_power_cycle_halt = legacy.post_power_cycle_halt,
            .provision_wifi = legacy.provision_wifi,
            .self_build = legacy.self_build,
            .memprobe = memprobe,
            .rtt = rtt,
            .eth_tcp = eth_tcp,
            .camera_livestream = camera,
            .fixtures = fixtures,
        },
        .eil = eil,
    };
}

pub const ConvertSummary = struct {
    discovered: usize = 0,
    converted: usize = 0,
    written: usize = 0,
    failed: usize = 0,
    errors: []const []const u8 = &.{},
};

pub fn runConvertAll(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    write_in_place: bool,
    out_dir: ?[]const u8,
) !ConvertSummary {
    const lanes_cfg = try hil_lanes.loadHilLanes(arena, io, repo_root);
    var files: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ "examples", "apps/board" }) |root_sub| {
        const base = try fs_util.joinRel(arena, repo_root, root_sub);
        try fs_util.collectFilesRecursive(arena, io, base, &.{ "build", "zig-out", ".zig-cache" }, &files);
    }

    var summary: ConvertSummary = .{};
    var errs: std.ArrayList([]const u8) = .empty;

    for (files.items) |full_path| {
        if (!std.mem.eql(u8, std.fs.path.basename(full_path), "hil.conf")) continue;
        summary.discovered += 1;

        const dir_abs = std.fs.path.dirname(full_path) orelse continue;
        const rel_dir = fs_util.relativeTo(repo_root, dir_abs);
        const dir_base = std.fs.path.basename(dir_abs);

        const text = fs_util.readFileAlloc(arena, io, full_path) catch |e| {
            summary.failed += 1;
            try errs.append(arena, try std.fmt.allocPrint(arena, "{s}: read hil.conf failed: {s}", .{ rel_dir, @errorName(e) }));
            continue;
        };
        const legacy = parseLegacyHilConf(arena, text) catch |e| {
            summary.failed += 1;
            try errs.append(arena, try std.fmt.allocPrint(arena, "{s}: parse hil.conf failed: {s}", .{ rel_dir, @errorName(e) }));
            continue;
        };

        var app_diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
        const app_meta = app_zon.loadAppMeta(gpa, arena, io, dir_abs, dir_base, &app_diag) catch |e| {
            summary.failed += 1;
            try errs.append(arena, try std.fmt.allocPrint(arena, "{s}: parse app.zon failed: {s}", .{ rel_dir, @errorName(e) }));
            continue;
        };

        const manifest = convertLegacyToManifest(arena, rel_dir, app_meta.name, legacy, app_meta, &lanes_cfg) catch |e| {
            summary.failed += 1;
            try errs.append(arena, try std.fmt.allocPrint(arena, "{s}: convert failed: {s}", .{ rel_dir, @errorName(e) }));
            continue;
        };

        const zon_bytes = try schema.serializeVerifyZon(arena, manifest);
        const zon_z = try arena.allocSentinel(u8, zon_bytes.len, 0);
        @memcpy(zon_z[0..zon_bytes.len], zon_bytes);

        var vdiag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
        _ = schema.parseVerifyZon(gpa, arena, zon_z, &vdiag) catch |e| {
            summary.failed += 1;
            try errs.append(arena, try std.fmt.allocPrint(arena, "{s}: generated verify.zon failed round-trip parse: {s}", .{ rel_dir, @errorName(e) }));
            continue;
        };

        summary.converted += 1;
        if (out_dir) |od| {
            const dst = try std.fs.path.join(arena, &.{ od, rel_dir, "verify.zon" });
            try fs_util.writeFile(io, dst, zon_bytes);
            summary.written += 1;
        } else if (write_in_place) {
            const dst = try fs_util.joinRel(arena, dir_abs, "verify.zon");
            try fs_util.writeFile(io, dst, zon_bytes);
            summary.written += 1;
        }
    }

    summary.errors = try errs.toOwnedSlice(arena);
    return summary;
}
