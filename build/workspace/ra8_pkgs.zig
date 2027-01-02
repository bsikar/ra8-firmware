//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package definitions for multi-object / option-driven `ra8_*`
//! libraries and example packages.

const std = @import("std");
const ws = @import("workspace.zig");

const Import = std.Build.Module.Import;

pub const specs: []const ws.Spec = &.{
    .{ .name = "ra8_hal", .root = "libs/hal/ra8_hal", .build_fn = buildRa8Hal },
    .{ .name = "ra8_ext_ic", .root = "libs/drivers/ra8_ext_ic", .build_fn = buildRa8ExtIc },
    .{ .name = "ra8_board_ek_ra8d2", .root = "libs/boards/ra8_board_ek_ra8d2", .build_fn = buildBoardEkRa8d2 },
    .{ .name = "ra8_board_ra8p1", .root = "libs/boards/ra8_board_ra8p1", .build_fn = buildBoardRa8p1 },
    .{ .name = "ra8_board_fpb_ra4t1", .root = "libs/boards/ra8_board_fpb_ra4t1", .build_fn = buildBoardFpbRa4t1 },
    .{ .name = "ra8_board_fpb_ra8e1", .root = "libs/boards/ra8_board_fpb_ra8e1", .build_fn = buildBoardFpbRa8e1 },
    .{ .name = "ra8_io", .root = "libs/core/ra8_io", .build_fn = buildRa8Io },
    .{ .name = "ra8_dfu", .root = "libs/security/ra8_dfu", .build_fn = buildRa8Dfu },
    .{ .name = "ra8_dfu_device", .root = "libs/security/ra8_dfu_device", .build_fn = buildRa8DfuDevice },
    .{ .name = "ra8_rot", .root = "libs/security/ra8_rot", .build_fn = buildRa8Rot },
    .{ .name = "ra8_rot_launch", .root = "libs/security/ra8_rot_launch", .build_fn = buildRa8RotLaunch },
    .{ .name = "ra8_tz_secure_boot", .root = "libs/security/ra8_tz_secure_boot", .build_fn = buildTzSecureBoot },
    .{ .name = "ra8_nsc", .root = "libs/security/ra8_nsc", .build_fn = buildRa8Nsc },
    .{ .name = "ra8_usb_core", .root = "libs/drivers/ra8_usb_core", .build_fn = buildRa8UsbCore },
    .{ .name = "ra8_tcpip", .root = "libs/net/ra8_tcpip", .build_fn = buildRa8Tcpip },
    .{ .name = "ra8_ble_host", .root = "libs/net/ra8_ble_host", .build_fn = buildRa8BleHost },
    .{ .name = "ra8_wear_level", .root = "libs/drivers/ra8_wear_level", .build_fn = buildRa8WearLevel },
    .{ .name = "ra8_c6proto", .root = "libs/net/ra8_c6proto", .build_fn = buildRa8C6proto },
    .{ .name = "ra8_devcfg", .root = "libs/drivers/ra8_devcfg", .build_fn = buildRa8Devcfg },
    .{ .name = "ra8_display_pal", .root = "libs/drivers/ra8_display_pal", .build_fn = buildRa8DisplayPal },
    .{ .name = "ra8_c6_camera_server", .root = "examples/ek_ra8d2/common/c6_camera_server", .build_fn = buildC6CamServer },
    .{ .name = "ra8_box_pair_zig", .root = "examples/ek_ra8d2/ra8_box_pair_zig", .build_fn = buildBoxPairZig },
};

fn freeUnwind(pb: *ws.PkgBuilder) ?std.lang.UnwindTables {
    return if (pb.isFreestanding()) .none else null;
}

fn addTargetMod(pb: *ws.PkgBuilder, name: []const u8, src: []const u8, imports: []const Import) *std.Build.Module {
    return pb.addModule(name, .{
        .root_source_file = pb.path(src),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = imports,
    });
}

fn parseOfs(raw: []const u8, label: []const u8) u32 {
    if (raw.len == 0) return 0xFFFFFFFF;
    return std.fmt.parseInt(u32, raw, 0) catch {
        std.log.err("ra8_hal: -D{s}={s} is not a 32-bit hex or decimal value", .{ label, raw });
        @panic("ra8_hal: invalid OFS1 override");
    };
}

fn buildRa8Hal(pb: *ws.PkgBuilder) void {
    const fw_if_mod = pb.depMod("if", "fw_if");
    const ra8_regs_mod = pb.addModule("ra8_regs", .{
        .root_source_file = pb.path("src/regs/root.zig"),
    });
    const periph_ns = pb.opts.periph_ns_alias orelse false;
    const off_tgt = pb.opts.off_target orelse !pb.isFreestanding();
    const insecure_stub = pb.opts.insecure_stub_crypto orelse false;
    const ofs1_val = parseOfs(pb.opts.ofs1 orelse "", "ofs1");
    const ofs1_sec_val = parseOfs(pb.opts.ofs1_sec orelse "", "ofs1_sec");
    const dlm_opt_in = pb.opts.dlm_lockdown_opt_in orelse false;

    const mod_opts = pb.b.addOptions();
    mod_opts.addOption(bool, "periph_ns_alias", periph_ns);
    mod_opts.addOption(bool, "off_target", off_tgt);
    mod_opts.addOption(bool, "insecure_stub_crypto", insecure_stub);
    mod_opts.addOption(u32, "ofs1", ofs1_val);
    mod_opts.addOption(u32, "ofs1_sec", ofs1_sec_val);
    mod_opts.addOption(bool, "dlm_lockdown_opt_in", dlm_opt_in);
    mod_opts.addOption(bool, "has_core_arch", true);
    const opts_mod = mod_opts.createModule();

    const fw_core_mod = pb.depMod("fw_core", "fw_core");
    const fw_arch_mod = pb.depMod("fw_arch_armv8m", "fw_arch_armv8m");
    const audio_abi_types_mod = pb.depMod("fw_audio", "audio_abi_types");
    const camera_abi_types_mod = pb.depMod("fw_camera", "camera_abi_types");
    const npu_vela_mod = pb.depMod("fw_npu", "npu_vela");
    const mod_imps = &[_]Import{
        .{ .name = "ra8_hal_options", .module = opts_mod },
        .{ .name = "fw_core", .module = fw_core_mod },
        .{ .name = "fw_arch_armv8m", .module = fw_arch_mod },
        .{ .name = "fw_if", .module = fw_if_mod },
        .{ .name = "ra8_regs", .module = ra8_regs_mod },
        .{ .name = "audio_abi_types", .module = audio_abi_types_mod },
        .{ .name = "camera_abi_types", .module = camera_abi_types_mod },
        .{ .name = "npu_vela", .module = npu_vela_mod },
    };
    pb.exportModule("ra8_hal_options", opts_mod);
    _ = pb.addModule("ra8_hal", .{
        .root_source_file = pb.path("src/ra8_hal.zig"),
        .imports = mod_imps,
    });
    if (!pb.isFreestanding()) pb.addPkgCmdStep("freestanding-check", "freestanding-check");
}

fn buildRa8ExtIc(pb: *ws.PkgBuilder) void {
    const off_tgt = pb.opts.off_target orelse !pb.isFreestanding();
    const ext_opts = pb.b.addOptions();
    ext_opts.addOption(bool, "off_target", off_tgt);
    ext_opts.addOption(bool, "has_fw_ov5640", true);
    ext_opts.addOption(bool, "has_core_arch", true);
    const opts_mod = ext_opts.createModule();
    _ = pb.addModule("ra8_ext_regs", .{
        .root_source_file = pb.path("src/regs/root.zig"),
    });
    _ = pb.addModule("ra8_ext_ic", .{
        .root_source_file = pb.path("src/root.zig"),
        .imports = &.{
            .{ .name = "ra8_ext_ic_options", .module = opts_mod },
            .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
            .{ .name = "fw_if", .module = pb.depMod("if", "fw_if") },
            .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
            .{ .name = "camera_abi_types", .module = pb.depMod("fw_camera", "camera_abi_types") },
            .{ .name = "fw_ov5640", .module = pb.depMod("fw_ov5640", "fw_ov5640") },
        },
    });
    if (!pb.isFreestanding()) pb.addPkgCmdStep("freestanding-check", "freestanding-check");
}

fn buildBoardEkRa8d2(pb: *ws.PkgBuilder) void {
    const opts = pb.b.addOptions();
    opts.addOption([]const u8, "pkg_id", "ra8_board_ek_ra8d2");
    opts.addOption(bool, "boot_cache_mpu", pb.opts.boot_cache_mpu orelse false);
    opts.addOption(bool, "has_ra8_io", true);
    const opts_mod = opts.createModule();
    const board_imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_ext_ic", .module = pb.depMod("ra8_ext_ic", "ra8_ext_ic") },
        .{ .name = "ra8_io", .module = pb.depMod("ra8_io", "ra8_io") },
        .{ .name = "fw_if_api", .module = pb.depMod("if", "fw_if_api") },
        .{ .name = "fw_if", .module = pb.depMod("if", "fw_if") },
        .{ .name = "if_ra8_cgc", .module = pb.depMod("if_ra8_cgc", "if_ra8_cgc") },
        .{ .name = "if_ra8_gpt", .module = pb.depMod("if_ra8_gpt", "if_ra8_gpt") },
        .{ .name = "build_config", .module = opts_mod },
    };
    _ = addTargetMod(pb, "ra8_board_ek_ra8d2", "src/board_api.zig", board_imps);
}

fn buildBoardRa8p1(pb: *ws.PkgBuilder) void {
    const hal_imp = &[_]Import{.{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") }};
    _ = addTargetMod(pb, "ra8_board_ra8p1", "src/zig_api.zig", hal_imp);
}

fn buildBoardFpbRa4t1(pb: *ws.PkgBuilder) void {
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
    };
    _ = addTargetMod(pb, "ra8_board_fpb_ra4t1", "src/ra8_board_fpb_ra4t1.zig", imps);
}

fn buildBoardFpbRa8e1(pb: *ws.PkgBuilder) void {
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
    };
    _ = addTargetMod(pb, "ra8_board_fpb_ra8e1", "src/ra8_board_fpb_ra8e1.zig", imps);
}

fn buildRa8Io(pb: *ws.PkgBuilder) void {
    const io_opts = pb.b.addOptions();
    io_opts.addOption([]const u8, "pkg_id", "ra8_io");
    io_opts.addOption(bool, "has_io_platform", true);
    const io_imps = &[_]Import{
        .{ .name = "io_options", .module = io_opts.createModule() },
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "fw_fs", .module = pb.depMod("fw_fs", "fw_fs") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_ext_ic", .module = pb.depMod("ra8_ext_ic", "ra8_ext_ic") },
        .{ .name = "fw_if", .module = pb.depMod("if", "fw_if") },
        .{ .name = "ra8_sdmmc_spi", .module = pb.depMod("ra8_sdmmc_spi", "ra8_sdmmc_spi") },
        .{ .name = "ra8_usb_pal", .module = pb.depMod("ra8_usb_pal", "ra8_usb_pal") },
        .{ .name = "fw_c6link", .module = pb.depMod("fw_c6link", "fw_c6link") },
        .{ .name = "ra8_net_pal", .module = pb.depMod("ra8_net_pal", "ra8_net_pal") },
        .{ .name = "fw_compress", .module = pb.depMod("fw_compress", "fw_compress") },
    };
    _ = pb.addModule("ra8_io", .{
        .root_source_file = pb.path("src/ra8_io.zig"),
        .imports = io_imps,
    });
}

const dfu_units = [_]struct { name: []const u8, imports: []const []const u8 }{
    .{ .name = "crc32", .imports = &.{} },
    .{ .name = "err", .imports = &.{} },
    .{ .name = "image", .imports = &.{} },
    .{ .name = "launch", .imports = &.{"image"} },
    .{ .name = "slot", .imports = &.{} },
    .{ .name = "program", .imports = &.{ "image", "slot" } },
    .{ .name = "boot_state", .imports = &.{ "crc32", "image", "slot" } },
    .{ .name = "proto", .imports = &.{} },
    .{ .name = "tune", .imports = &.{} },
    .{ .name = "hal", .imports = &.{"err"} },
    .{ .name = "control", .imports = &.{ "err", "hal", "proto", "tune" } },
    .{ .name = "attach", .imports = &.{ "control", "err", "hal", "proto", "tune" } },
    .{ .name = "status", .imports = &.{ "err", "hal", "proto", "tune" } },
    .{ .name = "download", .imports = &.{ "err", "hal", "proto", "status" } },
    .{ .name = "verify", .imports = &.{ "download", "err", "hal", "proto" } },
    .{ .name = "session", .imports = &.{ "attach", "control", "download", "err", "hal", "proto", "verify" } },
};

fn buildRa8Dfu(pb: *ws.PkgBuilder) void {
    const hal_mod = pb.depMod("ra8_hal", "ra8_hal");
    const upd = pb.dependency("fw_update", .{ .target = pb.target, .optimize = pb.optimize });
    var mods = std.StringHashMap(*std.Build.Module).init(pb.b.allocator);
    inline for (dfu_units) |u| {
        const m = pb.mod(pb.b.fmt("src/internal/{s}.zig", .{u.name}), &.{}, null);
        for (u.imports) |imp| m.addImport(imp, mods.get(imp).?);
        if (comptime std.mem.eql(u8, u.name, "hal")) {
            m.addImport("fw_core", pb.depMod("fw_core", "fw_core"));
            m.addImport("ra8_hal", hal_mod);
        }
        mods.put(u.name, m) catch @panic("OOM");
    }
    const facade = addTargetMod(pb, "ra8_dfu", "src/ra8_dfu.zig", &.{});
    inline for (.{ "crc32", "image", "slot" }) |n| facade.addImport(n, mods.get(n).?);
    const dfu_pipe = pb.mod("src/internal/dfu_pipeline.zig", &.{
        .{ .name = "err", .module = mods.get("err").? },
        .{ .name = "image", .module = mods.get("image").? },
        .{ .name = "program", .module = mods.get("program").? },
        .{ .name = "slot", .module = mods.get("slot").? },
        .{ .name = "upd_err", .module = upd.module("err") },
        .{ .name = "pipeline", .module = upd.module("pipeline") },
        .{ .name = "upd_session", .module = upd.module("session") },
        .{ .name = "bundle", .module = upd.module("bundle") },
    }, null);
    const abi = pb.mod("src/dfu_host.zig", &.{}, null);
    inline for (.{ "err", "hal", "proto", "session" }) |n| abi.addImport(n, mods.get(n).?);
    const boot_abi = pb.mod("src/dfu_boot.zig", &.{}, null);
    inline for (.{ "crc32", "image", "slot" }) |n| boot_abi.addImport(n, mods.get(n).?);
    const launch_abi = pb.mod("src/launch.zig", &.{
        .{ .name = "image", .module = mods.get("image").? },
        .{ .name = "launch", .module = mods.get("launch").? },
        .{ .name = "ra8_hal", .module = hal_mod },
    }, null);
    const mram_port = pb.mod("src/mram_port.zig", &.{
        .{ .name = "err", .module = mods.get("err").? },
        .{ .name = "program", .module = mods.get("program").? },
        .{ .name = "ra8_hal", .module = hal_mod },
    }, null);
    const prog_abi = pb.mod("src/program.zig", &.{
        .{ .name = "mram_port", .module = mram_port },
        .{ .name = "dfu_pipeline", .module = dfu_pipe },
        .{ .name = "upd_session", .module = upd.module("session") },
    }, null);
    inline for (.{ "crc32", "err", "image", "program", "slot" }) |n| prog_abi.addImport(n, mods.get(n).?);
    const bs_abi = pb.mod("src/boot_state.zig", &.{
        .{ .name = "boot_state", .module = mods.get("boot_state").? },
        .{ .name = "err", .module = mods.get("err").? },
        .{ .name = "slot", .module = mods.get("slot").? },
        .{ .name = "mram_port", .module = mram_port },
        .{ .name = "dfu_pipeline", .module = dfu_pipe },
    }, null);
    facade.addImport("dfu_boot", boot_abi);
    facade.addImport("dfu_host", abi);
    facade.addImport("launch", launch_abi);
    facade.addImport("program", prog_abi);
    facade.addImport("boot_state", bs_abi);
}

fn buildRa8DfuDevice(pb: *ws.PkgBuilder) void {
    const usb_stack = pb.mod("src/internal/usb_stack.zig", &.{
        .{ .name = "ra8_usb_core_runtime", .module = pb.depMod("ra8_usb_core", "ra8_usb_core_runtime") },
    }, null);
    const abi = pb.mod("src/device.zig", &.{
        .{ .name = "device", .module = pb.mod("src/internal/device.zig", &.{.{ .name = "usb_stack", .module = usb_stack }}, null) },
        .{ .name = "usb_stack", .module = usb_stack },
        .{ .name = "ra8_dfu", .module = pb.depMod("ra8_dfu", "ra8_dfu") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_usb_dcd", .module = pb.depMod("ra8_usb_core", "ra8_usb_dcd") },
    }, null);
    _ = addTargetMod(pb, "ra8_dfu_device", "src/root.zig", &.{.{ .name = "device_api", .module = abi }});
}

fn buildRa8Rot(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const hal_mod = pb.depMod("ra8_hal", "ra8_hal");
    const psa_mod = pb.depMod("fw_crypto", "fw_crypto");
    const tls_mod = pb.depMod("fw_tls", "fw_tls");
    const facade = addTargetMod(pb, "ra8_rot", "src/ra8_rot.zig", &.{});
    const units = [_]struct { name: []const u8, abi: []const u8 }{
        .{ .name = "rot", .abi = "src/rot.zig" },
        .{ .name = "antirollback", .abi = "src/antirollback.zig" },
        .{ .name = "enc_key", .abi = "src/enc_key.zig" },
        .{ .name = "dfu_decrypt", .abi = "src/dfu_decrypt.zig" },
    };
    var enc_key: ?*std.Build.Module = null;
    var rot_api: ?*std.Build.Module = null;
    var enc_key_api: ?*std.Build.Module = null;
    inline for (units) |u| {
        const logic = pb.mod(pb.b.fmt("src/internal/{s}.zig", .{u.name}), &.{}, null);
        if (comptime std.mem.eql(u8, u.name, "enc_key")) enc_key = logic;
        if (comptime std.mem.eql(u8, u.name, "dfu_decrypt")) logic.addImport("enc_key", enc_key.?);
        const abi = pb.mod(u.abi, &.{
            .{ .name = u.name, .module = logic },
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "fw_crypto", .module = psa_mod },
        }, null);
        if (comptime std.mem.eql(u8, u.name, "rot")) rot_api = abi;
        if (comptime std.mem.eql(u8, u.name, "enc_key")) enc_key_api = abi;
        if (comptime std.mem.eql(u8, u.name, "dfu_decrypt")) {
            abi.addImport("enc_key", enc_key.?);
            abi.addImport("rot_api", rot_api.?);
            abi.addImport("enc_key_api", enc_key_api.?);
            abi.addImport("fw_tls", tls_mod);
        }
        facade.addImport(pb.b.fmt("{s}_api", .{u.name}), abi);
        facade.addImport(u.name, logic);
    }
}

fn buildRa8RotLaunch(pb: *ws.PkgBuilder) void {
    const abi = pb.mod("src/launch_gate.zig", &.{
        .{ .name = "launch_gate", .module = pb.mod("src/internal/launch_gate.zig", &.{}, null) },
        .{ .name = "ra8_dfu", .module = pb.depMod("ra8_dfu", "ra8_dfu") },
        .{ .name = "ra8_rot", .module = pb.depMod("ra8_rot", "ra8_rot") },
    }, null);
    _ = addTargetMod(pb, "ra8_rot_launch", "src/root.zig", &.{.{ .name = "launch_gate_api", .module = abi }});
}

fn buildTzSecureBoot(pb: *ws.PkgBuilder) void {
    const hal_mod = pb.depMod("ra8_hal", "ra8_hal");
    const rot_mod = pb.depMod("ra8_rot", "ra8_rot");
    const mod_opts = pb.b.addOptions();
    mod_opts.addOption([]const u8, "pkg_id", "ra8_tz_secure_boot");
    mod_opts.addOption(bool, "root_of_trust", pb.opts.enable_root_of_trust orelse false);
    mod_opts.addOption(bool, "host_capture", pb.opts.host_capture orelse false);
    const tz_mod = addTargetMod(pb, "ra8_tz_secure_boot", "src/ra8_tz_secure_boot.zig", &.{
        .{ .name = "ra8_hal", .module = hal_mod },
        .{ .name = "ra8_rot", .module = rot_mod },
    });
    tz_mod.addOptions("build_options", mod_opts);
    const regs = pb.addModule("tz_regs", .{ .root_source_file = pb.path("src/internal/regs.zig") });
    _ = pb.addModule("ns_rot_header", .{
        .root_source_file = pb.path("ns/ra8_ns_rot_header.zig"),
        .imports = &.{.{ .name = "tz_regs", .module = regs }},
    });
}

const nsc_all_modules = [_][]const u8{
    "cgc",       "comms", "drw", "dualcore", "eth",   "io",
    "key_vault", "log",   "lpm", "ota",      "panel", "periph_init",
    "wdt",       "xspi",
};

fn buildRa8Nsc(pb: *ws.PkgBuilder) void {
    const opts = pb.b.addOptions();
    opts.addOption(bool, "trust_zone", pb.opts.trust_zone orelse false);
    opts.addOption(bool, "app_uart_log", pb.opts.app_uart_log orelse false);
    opts.addOption(bool, "has_ek_ra8d2_panel", pb.opts.has_ek_ra8d2_panel orelse true);
    opts.addOption(bool, "full_nsc_surface", pb.opts.full_nsc_surface orelse true);
    opts.addOption([]const []const u8, "modules", &nsc_all_modules);
    opts.addOption(bool, "has_ra8_io", true);
    const opts_mod = opts.createModule();
    const fw_core_mod = pb.depMod("fw_core", "fw_core");
    const nsc_imps = &[_]Import{
        .{ .name = "fw_core", .module = fw_core_mod },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_ext_ic", .module = pb.depMod("ra8_ext_ic", "ra8_ext_ic") },
        .{ .name = "ra8_io", .module = pb.depMod("ra8_io", "ra8_io") },
        .{ .name = "ra8_board_ek_ra8d2", .module = pb.depMod("ra8_board_ek_ra8d2", "ra8_board_ek_ra8d2") },
        .{ .name = "ra8_net_pal", .module = pb.depMod("ra8_net_pal", "ra8_net_pal") },
        .{ .name = "fw_secure_app", .module = pb.depMod("fw_secure_app", "fw_secure_app") },
        .{ .name = "fw_wdt_supervisor", .module = pb.depMod("fw_wdt_supervisor", "fw_wdt_supervisor") },
        .{ .name = "nsc_options", .module = opts_mod },
    };
    _ = pb.addModule("ra8_nsc", .{
        .root_source_file = pb.path("src/ra8_nsc.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = nsc_imps,
    });
    const pubkey_prod = pb.opts.production_build orelse false;
    const key_opts = pb.b.addOptions();
    key_opts.addOption(bool, "production_build", pubkey_prod);
    key_opts.addOption(bool, "allow_test_key", pb.opts.allow_test_signing_key orelse !pubkey_prod);
    key_opts.addOption(?[]const u8, "configured_pubkey_hex", pb.opts.appimg_pubkey_hex);
    pb.addModule("ra8_nsc_appimg_pubkey", .{ .root_source_file = pb.path("src/ra8_nsc_appimg_pubkey.zig") }).addOptions("appimg_key_options", key_opts);
    _ = pb.addModule("ra8_nsc_appimg_verify_facade", .{ .root_source_file = pb.path("src/ra8_nsc_appimg_verify_facade.zig") });
}

fn buildRa8UsbCore(pb: *ws.PkgBuilder) void {
    const pic = !pb.isFreestanding();
    const usb_rtos_opts = pb.b.addOptions();
    usb_rtos_opts.addOption([]const u8, "pkg_id", "ra8_usb_core");
    usb_rtos_opts.addOption(bool, "has_rtos_runtime", true);
    const usb_types = addTargetMod(pb, "usb_types", "src/usb_types.zig", &.{
        .{ .name = "rtos_runtime", .module = pb.depMod("fw_rtos", "rtos_runtime") },
    });
    usb_types.addOptions("usb_rtos_options", usb_rtos_opts);
    const usb_mod = addTargetMod(pb, "ra8_usb_core", "src/root.zig", &.{});
    if (pic) usb_mod.pic = true;
    const runtime_mod = addTargetMod(pb, "ra8_usb_core_runtime", "src/usb_runtime.zig", &.{
        .{ .name = "ra8_usb_core", .module = usb_mod },
        .{ .name = "usb_types", .module = usb_types },
    });
    if (pic) runtime_mod.pic = true;
    if (freeUnwind(pb)) |uw| runtime_mod.unwind_tables = uw;
    const dcd_opts = pb.b.addOptions();
    dcd_opts.addOption(bool, "polled_only", false);
    dcd_opts.addOption(bool, "ns_alias", false);
    dcd_opts.addOption(bool, "log_info", false);
    const dcd_mod = addTargetMod(pb, "ra8_usb_dcd", "src/ra8_usb_dcd.zig", &.{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_regs", .module = pb.depMod("ra8_hal", "ra8_regs") },
        .{ .name = "ra8_usb_pal", .module = pb.depMod("ra8_usb_pal", "ra8_usb_pal") },
        .{ .name = "usb_types", .module = usb_types },
        .{ .name = "ra8_usb_core_runtime", .module = runtime_mod },
        .{ .name = "usb_dcd_options", .module = dcd_opts.createModule() },
        .{ .name = "fw_rtos", .module = pb.depMod("fw_rtos", "fw_rtos") },
    });
    if (pic) dcd_mod.pic = true;
    if (freeUnwind(pb)) |uw| dcd_mod.unwind_tables = uw;
}

fn buildRa8Tcpip(pb: *ws.PkgBuilder) void {
    const pic = !pb.isFreestanding();
    const use_posix = !pb.isFreestanding() and pb.target.result.os.tag == .linux;
    const c6proto_dep = pb.dependency("ra8_c6proto", pb.depOpts("ra8_c6proto"));
    const stack_mod = pb.mod("src/stack_root.zig", &.{}, if (pic) true else null);
    const rtos_sync_opts = pb.b.addOptions();
    rtos_sync_opts.addOption([]const u8, "pkg_id", "ra8_tcpip");
    rtos_sync_opts.addOption(u8, "rtos_backend", if (pb.isFreestanding()) 1 else if (use_posix) 2 else 0);
    const nt = addTargetMod(pb, "net_types", "src/net_types.zig", &.{
        .{ .name = "ra8_tcpip_stack", .module = stack_mod },
        .{ .name = "ra8_c6proto", .module = c6proto_dep.module("ra8_c6proto") },
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "fw_wifi", .module = pb.depMod("fw_wifi", "fw_wifi") },
        .{ .name = "fw_c6link", .module = pb.depMod("fw_c6link", "fw_c6link") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_io", .module = pb.depMod("ra8_io", "ra8_io") },
        .{ .name = "ra8_net_pal", .module = pb.depMod("ra8_net_pal", "ra8_net_pal") },
    });
    nt.addOptions("rtos_sync_options", rtos_sync_opts);
    if (pb.isFreestanding()) {
        nt.addImport("rtos_runtime", pb.depMod("fw_rtos", "rtos_runtime"));
    } else if (use_posix) {
        nt.addImport("posix_runtime", pb.depMod("fw_rtos", "posix_runtime"));
    }
    if (pic) nt.pic = true;
    _ = addTargetMod(pb, "eth_driver_common", "src/eth_driver_common_mod.zig", &.{.{ .name = "net_types", .module = nt }});
    const mod = addTargetMod(pb, "ra8_tcpip", "src/root.zig", &.{
        .{ .name = "ra8_tcpip_stack", .module = stack_mod },
        .{ .name = "net_types", .module = nt },
    });
    if (pic) mod.pic = true;
}

fn buildRa8BleHost(pb: *ws.PkgBuilder) void {
    const c6proto_dep = pb.dependency("ra8_c6proto", pb.depOpts("ra8_c6proto"));
    const has_rtos = pb.isFreestanding();
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "fw_c6link", .module = pb.depMod("fw_c6link", "fw_c6link") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_ext_ic", .module = pb.depMod("ra8_ext_ic", "ra8_ext_ic") },
        .{ .name = "ra8_c6proto", .module = c6proto_dep.module("ra8_c6proto") },
    };
    const ble_opts = pb.b.addOptions();
    ble_opts.addOption(bool, "link_hal_externs", true);
    ble_opts.addOption(bool, "has_rtos_runtime", has_rtos);
    ble_opts.addOption([]const u8, "pkg_id", "ra8_ble_host");
    const ble_mod = addTargetMod(pb, "ra8_ble_host", "src/root.zig", imps);
    if (has_rtos) {
        ble_mod.addImport("fw_rtos", pb.depMod("fw_rtos", "fw_rtos"));
        ble_mod.addImport("rtos_runtime", pb.depMod("fw_rtos", "rtos_runtime"));
    }
    ble_mod.addOptions("ble_host_options", ble_opts);
}

fn buildRa8WearLevel(pb: *ws.PkgBuilder) void {
    const core_mod = addTargetMod(pb, "ra8_wear_level", "src/root.zig", &.{});
    const fw_core_mod = pb.depMod("fw_core", "fw_core");
    const nor_mod = addTargetMod(pb, "ra8_wear_level_nor", "src/nor_flash_api.zig", &.{
        .{ .name = "ra8_wear_level", .module = core_mod },
        .{ .name = "fw_core", .module = fw_core_mod },
    });
    _ = addTargetMod(pb, "ra8_wear_level_fs_backend", "src/wear_fs_backend.zig", &.{
        .{ .name = "ra8_wear_level", .module = core_mod },
        .{ .name = "ra8_wear_level_nor", .module = nor_mod },
        .{ .name = "fw_core", .module = fw_core_mod },
        .{ .name = "fw_fs", .module = pb.depMod("fw_fs", "fw_fs") },
    });
    _ = addTargetMod(pb, "ra8_wear_level_xspi", "src/xspi_nor_driver.zig", &.{
        .{ .name = "ra8_wear_level", .module = core_mod },
        .{ .name = "ra8_wear_level_nor", .module = nor_mod },
        .{ .name = "fw_core", .module = fw_core_mod },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_regs", .module = pb.depMod("ra8_hal", "ra8_regs") },
    });
}

fn buildRa8C6proto(pb: *ws.PkgBuilder) void {
    const unwind = freeUnwind(pb);
    const err_mod = pb.depMod("fw_core", "err");
    const fw_core_mod = pb.depMod("fw_core", "fw_core");
    const fw_if_api_mod = pb.depMod("if", "fw_if_api");
    const ra8_hal_mod = pb.depMod("ra8_hal", "ra8_hal");
    const ra8_regs_mod = pb.depMod("ra8_hal", "ra8_regs");
    const ra8_io_mod = pb.depMod("ra8_io", "ra8_io");
    const board_mod = pb.depMod("ra8_board_ek_ra8d2", "ra8_board_ek_ra8d2");
    const rtos_opts = pb.b.addOptions();
    const use_posix = !pb.isFreestanding() and pb.target.result.os.tag == .linux;
    rtos_opts.addOption(u8, "rtos_backend", if (pb.isFreestanding()) 1 else if (use_posix) 2 else 0);
    const rtos_opts_mod = rtos_opts.createModule();
    const plat_opts = pb.b.addOptions();
    plat_opts.addOption([]const u8, "pkg_id", "ra8_c6proto");
    plat_opts.addOption(bool, "has_platform", true);
    const plat_opts_mod = plat_opts.createModule();
    const c6_mod = pb.addModule("ra8_c6proto", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .unwind_tables = unwind,
        .imports = &.{
            .{ .name = "c6proto", .module = pb.depMod("fw_c6link", "c6proto") },
            .{ .name = "err", .module = err_mod },
            .{ .name = "fw_core", .module = fw_core_mod },
            .{ .name = "fw_if_api", .module = fw_if_api_mod },
            .{ .name = "fw_if", .module = pb.depMod("if", "fw_if") },
            .{ .name = "ra8_hal", .module = ra8_hal_mod },
            .{ .name = "ra8_regs", .module = ra8_regs_mod },
            .{ .name = "ra8_io", .module = ra8_io_mod },
            .{ .name = "ra8_board_ek_ra8d2", .module = board_mod },
            .{ .name = "c6proto_rtos_options", .module = rtos_opts_mod },
            .{ .name = "c6proto_options", .module = plat_opts_mod },
        },
    });
    if (pb.isFreestanding()) {
        c6_mod.addImport("rtos_runtime", pb.depMod("fw_rtos", "rtos_runtime"));
    } else if (use_posix) {
        c6_mod.addImport("posix_runtime", pb.depMod("fw_rtos", "posix_runtime"));
    }
}

fn buildRa8Devcfg(pb: *ws.PkgBuilder) void {
    const opts = pb.b.addOptions();
    const off_target = pb.opts.off_target orelse !pb.isFreestanding();
    opts.addOption([]const u8, "pkg_id", "ra8_devcfg");
    opts.addOption(bool, "off_target", off_target);
    opts.addOption(bool, "enable_test_hooks", pb.opts.enable_test_hooks orelse off_target);
    const mod = addTargetMod(pb, "ra8_devcfg", "src/ra8_devcfg.zig", &.{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
    });
    mod.addOptions("build_config", opts);
}

fn buildRa8DisplayPal(pb: *ws.PkgBuilder) void {
    const free = pb.isFreestanding();
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
        .{ .name = "ra8_ext_ic", .module = pb.depMod("ra8_ext_ic", "ra8_ext_ic") },
        .{ .name = "ra8_board_ek_ra8d2", .module = pb.depMod("ra8_board_ek_ra8d2", "ra8_board_ek_ra8d2") },
    };
    const opts = pb.b.addOptions();
    opts.addOption([]const u8, "pkg_id", "ra8_display_pal");
    opts.addOption(bool, "off_target", pb.opts.off_target orelse !free);
    opts.addOption(bool, "boot_enable_cache_mpu", pb.opts.boot_enable_cache_mpu orelse free);
    const pal_mod = pb.addModule("ra8_display_pal", .{
        .root_source_file = pb.path("src/facade.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = imps,
    });
    pal_mod.addOptions("build_config", opts);
}

fn buildC6CamServer(pb: *ws.PkgBuilder) void {
    const console = addTargetMod(pb, "c6_cam_console", "src/console.zig", &.{});
    const wav = addTargetMod(pb, "c6_cam_wav", "src/wav.zig", &.{});
    const http = addTargetMod(pb, "c6_cam_http", "src/http.zig", &.{.{ .name = "console", .module = console }});
    if (!pb.isFreestanding()) return;
    const board = pb.depMod("ra8_board_ek_ra8d2", "ra8_board_ek_ra8d2");
    _ = pb.addModule("c6_camera_server", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .unwind_tables = .none,
        .imports = &.{
            .{ .name = "network_provision", .module = pb.depMod("ra8_net_provision", "network_provision") },
            .{ .name = "console", .module = console },
            .{ .name = "wav", .module = wav },
            .{ .name = "http", .module = http },
            .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
            .{ .name = "fw_audio", .module = pb.depMod("fw_audio", "fw_audio") },
            .{ .name = "ra8_hal", .module = pb.depMod("ra8_hal", "ra8_hal") },
            .{ .name = "ra8_c6proto", .module = pb.depMod("ra8_c6proto", "ra8_c6proto") },
            .{ .name = "fw_c6link", .module = pb.depMod("fw_c6link", "fw_c6link") },
            .{ .name = "net_types", .module = pb.depMod("ra8_tcpip", "net_types") },
            .{ .name = "rtos_runtime", .module = pb.depMod("fw_rtos", "rtos_runtime") },
            .{ .name = "ra8_board", .module = board },
            .{ .name = "ra8_board_ek_ra8d2", .module = board },
        },
    });
}

fn buildBoxPairZig(_: *ws.PkgBuilder) void {}
