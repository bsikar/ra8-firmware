//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package definitions for multi-module, multi-object, and
//! option-driven core/fw/media/host packages. Package tests delegate to each
//! package's own `build.zig` via `workspace.zig`.

const std = @import("std");
const ws = @import("workspace.zig");

const Import = std.Build.Module.Import;

pub const specs: []const ws.Spec = &.{
    .{ .name = "fw_core", .root = "libs/core/fw_core", .build_fn = buildFwCore },
    .{ .name = "fw_fault_record", .root = "libs/core/fw_arch_armv8m", .build_fn = buildFwFaultRecord },
    .{ .name = "fw_arch_armv8m", .root = "libs/core/fw_arch_armv8m", .build_fn = buildFwArchArmv8m },
    .{ .name = "fw_rtos", .root = "libs/os/fw_rtos", .build_fn = buildFwRtos },
    .{ .name = "if_ra8_cgc", .root = "libs/hal/if_ra8_cgc", .build_fn = buildIfRa8Cgc },
    .{ .name = "if_ra8_gpt", .root = "libs/hal/if_ra8_gpt", .build_fn = buildIfRa8Gpt },
    .{ .name = "fw_app", .root = "libs/os/fw_app", .build_fn = buildFwApp },
    .{ .name = "fw_modem_at", .root = "libs/net/fw_modem_at", .build_fn = buildFwModemAt },
    .{ .name = "fw_ota", .root = "libs/os/fw_ota", .build_fn = buildFwOta },
    .{ .name = "fw_os_audio", .root = "libs/os/fw_os_audio", .build_fn = buildFwOsAudio },
    .{ .name = "fw_tls", .root = "libs/security/fw_tls", .build_fn = buildFwTls },
    .{ .name = "fw_update", .root = "libs/os/fw_update", .build_fn = buildFwUpdate },
    .{ .name = "fw_c6link", .root = "libs/net/fw_c6link", .build_fn = buildFwC6link },
    .{ .name = "fw_camera", .root = "libs/drivers/fw_camera", .build_fn = buildFwCamera },
    .{ .name = "fw_epd_cal", .root = "libs/drivers/fw_epd_cal", .build_fn = buildFwEpdCal },
    .{ .name = "fw_jpeg", .root = "libs/codecs/fw_jpeg", .build_fn = buildFwJpeg },
    .{ .name = "fw_keyboard", .root = "libs/os/fw_keyboard", .build_fn = buildFwKeyboard },
    .{ .name = "fw_widget", .root = "libs/os/fw_widget", .build_fn = buildFwWidget },
    .{ .name = "fw_wifi", .root = "libs/net/fw_wifi", .build_fn = buildFwWifi },
    .{ .name = "ra8_posix", .root = "libs/core/ra8_posix", .build_fn = buildRa8Posix },
};

const DagEntry = struct {
    name: []const u8,
    src: []const u8,
    deps: []const []const u8 = &.{},
    pic: ?bool = null,
};

fn buildInternalDag(pb: *ws.PkgBuilder, entries: []const DagEntry) std.StringHashMap(*std.Build.Module) {
    var built = std.StringHashMap(*std.Build.Module).init(pb.b.allocator);
    for (entries) |e| {
        const m = pb.mod(e.src, &.{}, e.pic);
        for (e.deps) |d| m.addImport(d, built.get(d).?);
        built.put(e.name, m) catch @panic("OOM");
    }
    return built;
}

const core_freestanding_units = [_][]const u8{ "mem", "str", "math", "rand" };
const core_decomp_units = [_][]const u8{ "policy", "ratio", "budget", "zip_eocd" };

fn buildFwCore(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const free = pb.isFreestanding();

    const zig_api_mod = pb.mod("src/zig_api.zig", &.{}, null);
    const freestanding_unit = pb.mod("src/freestanding.zig", &.{}, null);
    inline for (core_freestanding_units) |u| {
        freestanding_unit.addImport(
            b.fmt("freestanding_{s}", .{u}),
            pb.mod(b.fmt("src/internal/freestanding/{s}.zig", .{u}), &.{}, null),
        );
    }
    _ = pb.addModule("ra8_freestanding", .{
        .root_source_file = pb.path("src/freestanding_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "freestanding_unit", .module = freestanding_unit }},
    });
    if (free) {
        pb.exportModule("freestanding", freestanding_unit);
    }

    const log_err_names = pb.mod("src/internal/log/err_names.zig", &.{}, null);

    var decomp_mods = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (core_decomp_units) |u| {
        decomp_mods.put(u, pb.mod(b.fmt("src/internal/decomp/{s}.zig", .{u}), &.{}, null)) catch @panic("OOM");
    }
    decomp_mods.get("ratio").?.addImport("decomp_policy", decomp_mods.get("policy").?);
    decomp_mods.get("budget").?.addImport("decomp_policy", decomp_mods.get("policy").?);
    decomp_mods.get("budget").?.addImport("decomp_ratio", decomp_mods.get("ratio").?);

    const fault_record = pb.depMod("fw_fault_record", "fault_record");
    const fault_crc32 = pb.mod("src/internal/fault/crc32.zig", &.{}, null);
    const fault_crashlog = pb.mod("src/internal/fault/crashlog.zig", &.{
        .{ .name = "fault_record", .module = fault_record },
        .{ .name = "fault_crc32", .module = fault_crc32 },
    }, null);

    const sec_cmp = pb.mod("src/internal/secure/compare.zig", &.{}, null);
    const sec_scrub = pb.mod("src/internal/secure/scrub.zig", &.{}, null);

    const exported_err = pb.addModule("err", .{
        .root_source_file = pb.path("src/internal/err.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "log_err_names", .module = log_err_names }},
    });
    const exported_decomp = pb.addModule("decomp", .{
        .root_source_file = pb.path("src/internal/decomp/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "err", .module = exported_err }},
    });
    inline for (core_decomp_units) |u| {
        exported_decomp.addImport(b.fmt("decomp_{s}", .{u}), decomp_mods.get(u).?);
    }
    const exported_secure = pb.addModule("secure", .{
        .root_source_file = pb.path("src/internal/secure/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "secure_compare", .module = sec_cmp },
            .{ .name = "secure_scrub", .module = sec_scrub },
        },
    });
    zig_api_mod.addImport("fault_crashlog", fault_crashlog);
    zig_api_mod.addImport("fault_record", fault_record);
    _ = pb.addModule("fw_core", .{
        .root_source_file = pb.path("src/fw_core.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "err", .module = exported_err },
            .{ .name = "decomp", .module = exported_decomp },
            .{ .name = "secure", .module = exported_secure },
            .{ .name = "zig_api", .module = zig_api_mod },
        },
    });
}

fn buildFwFaultRecord(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("fault_record", .{
        .root_source_file = pb.path("src/internal/fault/record.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
}

fn buildFwArchArmv8m(pb: *ws.PkgBuilder) void {
    const free = pb.isFreestanding();
    const fault_scb = pb.mod("src/internal/scb.zig", &.{}, null);
    const fault_record = pb.depMod("fw_fault_record", "fault_record");
    pb.exportModule("fault_record", fault_record);
    const arch_opts = pb.b.addOptions();
    arch_opts.addOption([]const u8, "pkg_id", "fw_arch_armv8m");
    arch_opts.addOption(bool, "has_fw_core", true);
    const arch_opts_mod = arch_opts.createModule();
    const core_mod = pb.depMod("fw_core", "fw_core");
    const scb_unit = pb.mod("src/scb.zig", &.{
        .{ .name = "fault_scb", .module = fault_scb },
        .{ .name = "arch_options", .module = arch_opts_mod },
        .{ .name = "fw_core", .module = core_mod },
    }, null);
    const systick_unit = pb.mod("src/systick.zig", &.{
        .{ .name = "systick_reload", .module = pb.mod("src/internal/systick/reload.zig", &.{}, null) },
        .{ .name = "systick_regs", .module = pb.mod("src/internal/systick/regs.zig", &.{}, null) },
        .{ .name = "scb_unit", .module = scb_unit },
    }, null);
    const exception_unit = pb.mod("src/exception.zig", &.{
        .{ .name = "fault_scb", .module = fault_scb },
        .{ .name = "fault_record", .module = fault_record },
        .{ .name = "fault_decode", .module = pb.mod("src/internal/fault/decode.zig", &.{}, null) },
        .{ .name = "fault_halt", .module = pb.mod("src/internal/fault/halt.zig", &.{}, null) },
        .{ .name = "arch_options", .module = arch_opts_mod },
        .{ .name = "fw_core", .module = core_mod },
    }, null);
    _ = pb.addModule("fw_arch_armv8m", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .unwind_tables = if (free) .none else null,
        .imports = &.{
            .{ .name = "scb_unit", .module = scb_unit },
            .{ .name = "systick_unit", .module = systick_unit },
            .{ .name = "exception_unit", .module = exception_unit },
        },
    });
}

fn buildFwRtos(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const rtos_opts = pb.b.addOptions();
    rtos_opts.addOption([]const u8, "pkg_id", "fw_rtos");
    rtos_opts.addOption(bool, "has_fw_core", true);
    const rtos_opts_mod = rtos_opts.createModule();
    const rtos_imps = &[_]Import{
        .{ .name = "rtos_options", .module = rtos_opts_mod },
        .{ .name = "fw_core", .module = core_mod },
    };
    const fw_rtos_mod = pb.addModule("fw_rtos", .{
        .root_source_file = pb.path("src/root.zig"),
        .imports = rtos_imps,
    });
    _ = pb.addModule("rtos_runtime", .{
        .root_source_file = pb.path("src/runtime.zig"),
        .imports = &.{
            .{ .name = "rtos_options", .module = rtos_opts_mod },
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_rtos", .module = fw_rtos_mod },
        },
    });
    if (!pb.isFreestanding()) {
        const pm = pb.addModule("posix_runtime", .{
            .root_source_file = pb.path("src/posix_runtime.zig"),
            .target = pb.target,
            .optimize = pb.optimize,
            .link_libc = true,
        });
        _ = pm;
    }

    const host_rtos_opts = pb.b.addOptions();
    host_rtos_opts.addOption(bool, "has_fw_core", false);
    const host_rtos = pb.b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.b.graph.host,
        .optimize = .ReleaseFast,
        .imports = &.{.{ .name = "rtos_options", .module = host_rtos_opts.createModule() }},
    });
    const pack_mod = pb.b.createModule(.{
        .root_source_file = pb.path("src/module_pack.zig"),
        .target = pb.b.graph.host,
        .optimize = .ReleaseFast,
        .imports = &.{.{ .name = "fw_rtos", .module = host_rtos }},
    });
    pb.exportArtifact("module_pack", pb.b.addExecutable(.{
        .name = "module_pack",
        .root_module = pack_mod,
    }));
}

fn buildIfRa8Cgc(pb: *ws.PkgBuilder) void {
    const if_api = pb.depMod("if", "fw_if_api");
    const hal = pb.depMod("ra8_hal", "ra8_hal");
    const clock_map = pb.mod("src/internal/clock_map.zig", &.{}, null);
    const map_abi = pb.mod("src/clock_map.zig", &.{
        .{ .name = "clock_map", .module = clock_map },
        .{ .name = "fw_if_api", .module = if_api },
    }, null);
    const ops_abi = pb.mod("src/clock_ops.zig", &.{
        .{ .name = "fw_if_api", .module = if_api },
        .{ .name = "ra8_hal", .module = hal },
        .{ .name = "clock_map_unit", .module = map_abi },
    }, null);
    _ = pb.addModule("if_ra8_cgc", .{
        .root_source_file = pb.path("src/if_ra8_cgc.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "fw_if_api", .module = if_api },
            .{ .name = "clock_map_unit", .module = map_abi },
            .{ .name = "clock_ops_unit", .module = ops_abi },
        },
    });
}

fn buildIfRa8Gpt(pb: *ws.PkgBuilder) void {
    const if_api = pb.depMod("if", "fw_if_api");
    const hal = pb.depMod("ra8_hal", "ra8_hal");
    const err = pb.mod("src/err.zig", &.{}, null);
    const claim = pb.mod("src/internal/claim.zig", &.{.{ .name = "err", .module = err }}, null);
    const abi_imps = [_]Import{
        .{ .name = "fw_if_api", .module = if_api },
        .{ .name = "err", .module = err },
        .{ .name = "claim", .module = claim },
        .{ .name = "ra8_hal", .module = hal },
    };
    const timer_mod = pb.mod("src/timer_ra8.zig", &abi_imps, null);
    const pwm_mod = pb.mod("src/pwm_ra8.zig", &abi_imps, null);
    _ = pb.addModule("if_ra8_gpt", .{
        .root_source_file = pb.path("src/if_ra8_gpt.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "fw_if_api", .module = if_api },
            .{ .name = "timer_ra8", .module = timer_mod },
            .{ .name = "pwm_ra8", .module = pwm_mod },
        },
    });
}

fn buildFwApp(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    _ = pb.addModule("fw_app", .{
        .root_source_file = pb.path("src/fw_app.zig"),
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    const exports = [_]struct { name: []const u8, src: []const u8 }{
        .{ .name = "module_pack", .src = "src/internal/module_pack.zig" },
        .{ .name = "test_key", .src = "tools/test_key.zig" },
        .{ .name = "appimg_verify", .src = "src/internal/appimg_verify.zig" },
        .{ .name = "ed25519_backend", .src = "src/internal/ed25519_backend.zig" },
        .{ .name = "app_resident", .src = "src/internal/app_resident.zig" },
        .{ .name = "app_api", .src = "src/internal/api/module.zig" },
        .{ .name = "package_v3", .src = "src/internal/package_v3.zig" },
        .{ .name = "syscall_abi", .src = "src/internal/syscall_abi.zig" },
        .{ .name = "slot_installer", .src = "src/internal/slot_installer.zig" },
        .{ .name = "watchdog_supervisor", .src = "src/internal/watchdog_supervisor.zig" },
        .{ .name = "app_runtime", .src = "src/internal/app_runtime.zig" },
    };
    for (exports) |e| {
        _ = pb.addModule(e.name, .{ .root_source_file = pb.path(e.src) });
    }

    const pack_mod = pb.b.createModule(.{
        .root_source_file = pb.path("tools/fwapp_pack.zig"),
        .target = pb.b.graph.host,
        .optimize = pb.optimize,
        .imports = &.{.{
            .name = "module_pack",
            .module = pb.b.createModule(.{
                .root_source_file = pb.path("src/internal/module_pack.zig"),
                .target = pb.b.graph.host,
                .optimize = pb.optimize,
            }),
        }},
    });
    pb.exportArtifact("fwapp_pack", pb.b.addExecutable(.{
        .name = "fwapp_pack",
        .root_module = pack_mod,
    }));
}

fn buildFwModemAt(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    _ = pb.addModule("fw_modem_at", .{
        .root_source_file = pb.path("src/modem_at.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
}

fn buildFwOta(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const upd = pb.dependency("fw_update", .{ .target = pb.target, .optimize = pb.optimize });
    const ota_imps = [_]Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "err", .module = upd.module("err") },
        .{ .name = "pipeline", .module = upd.module("pipeline") },
        .{ .name = "session", .module = upd.module("session") },
        .{ .name = "bundle", .module = upd.module("bundle") },
    };
    _ = pb.addModule("fw_ota", .{
        .root_source_file = pb.path("src/fw_ota.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = &ota_imps,
    });
}

fn buildFwTls(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const opts = pb.b.addOptions();
    opts.addOption(bool, "off_target", pb.opts.off_target orelse !pb.isFreestanding());
    opts.addOption([]const u8, "pkg_id", "fw_tls");
    const tls_mod = pb.addModule("fw_tls", .{
        .root_source_file = pb.path("src/tls.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    tls_mod.addOptions("build_config", opts);
}

const update_dag = [_]DagEntry{
    .{ .name = "err", .src = "src/internal/err.zig" },
    .{ .name = "pipeline", .src = "src/internal/pipeline.zig", .deps = &.{"err"} },
    .{ .name = "session", .src = "src/internal/session.zig", .deps = &.{ "err", "pipeline" } },
    .{ .name = "bundle", .src = "src/internal/bundle.zig", .deps = &.{ "err", "pipeline", "session" } },
    .{ .name = "reconcile", .src = "src/internal/reconcile.zig", .deps = &.{ "err", "bundle" } },
    .{ .name = "update_api", .src = "src/update.zig", .deps = &.{ "err", "pipeline", "session" } },
    .{ .name = "bundle_api", .src = "src/bundle.zig", .deps = &.{ "err", "pipeline", "session", "bundle", "update_api" } },
    .{ .name = "reconcile_api", .src = "src/reconcile.zig", .deps = &.{ "err", "bundle", "reconcile" } },
};

fn buildFwUpdate(pb: *ws.PkgBuilder) void {
    const built = buildInternalDag(pb, &update_dag);
    for ([_][]const u8{ "err", "pipeline", "session", "bundle", "reconcile" }) |n| {
        pb.exportModule(n, built.get(n).?);
    }
    _ = pb.addModule("fw_update", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "update_api", .module = built.get("update_api").? },
            .{ .name = "bundle_api", .module = built.get("bundle_api").? },
            .{ .name = "reconcile_api", .module = built.get("reconcile_api").? },
        },
    });
}

fn buildFwC6link(pb: *ws.PkgBuilder) void {
    const public_h = pb.mod("src/internal/c6link_types.zig", &.{}, null);
    const rpc_h = pb.mod("src/internal/c6link_rpc_types.zig", &.{.{ .name = "c6link_h", .module = public_h }}, null);
    const c6proto = pb.addModule("c6proto", .{
        .root_source_file = pb.path("src/proto/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = pb.addModule("fw_c6link", .{
        .root_source_file = pb.path("src/fw_c6link.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "c6link_h", .module = public_h },
            .{ .name = "c6link_rpc_h", .module = rpc_h },
            .{ .name = "c6proto", .module = c6proto },
        },
    });
}

fn buildFwCamera(pb: *ws.PkgBuilder) void {
    const camera_abi_types_mod = pb.addModule("camera_abi_types", .{ .root_source_file = pb.path("src/abi_types.zig") });
    _ = pb.addModule("fw_camera", .{
        .root_source_file = pb.path("src/fw_camera.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
            .{ .name = "fw_jpeg", .module = pb.depMod("fw_jpeg", "fw_jpeg") },
            .{ .name = "fw_ov5640", .module = pb.depMod("fw_ov5640", "fw_ov5640") },
            .{ .name = "camera_abi_types", .module = camera_abi_types_mod },
        },
    });
}

fn buildFwEpdCal(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const cfg = pb.b.addOptions();
    cfg.addOption([]const u8, "pkg_id", "fw_epd_cal");
    cfg.addOption(?u16, "bench_vcom_mv", pb.opts.bench_vcom_mv);
    cfg.addOption(bool, "production_build", pb.opts.production_build orelse false);
    const epd_mod = pb.addModule("fw_epd_cal", .{
        .root_source_file = pb.path("src/fw_epd_cal.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    epd_mod.addOptions("build_config", cfg);
}

const jpeg_internal = [_]DagEntry{
    .{ .name = "spec", .src = "src/internal/spec.zig", .pic = true },
    .{ .name = "dct", .src = "src/internal/dct.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "quant", .src = "src/internal/quant.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "color", .src = "src/internal/color.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "sampling", .src = "src/internal/sampling.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "huffman", .src = "src/internal/huffman.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "sink", .src = "src/internal/sink.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "headers", .src = "src/internal/headers.zig", .deps = &.{ "spec", "huffman", "sink" }, .pic = true },
    .{ .name = "entropy", .src = "src/internal/entropy.zig", .deps = &.{ "spec", "dct", "quant", "huffman", "sink" }, .pic = true },
    .{ .name = "bitreader", .src = "src/internal/bitreader.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "huffdec", .src = "src/internal/huffdec.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "idct", .src = "src/internal/idct.zig", .deps = &.{ "spec", "dct" }, .pic = true },
    .{ .name = "ycc", .src = "src/internal/ycc.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "dims", .src = "src/internal/dims.zig", .deps = &.{"spec"}, .pic = true },
    .{ .name = "dec_ctx", .src = "src/internal/dec_ctx.zig", .deps = &.{ "spec", "huffdec" }, .pic = true },
    .{ .name = "segments", .src = "src/internal/segments.zig", .deps = &.{ "spec", "dec_ctx" }, .pic = true },
    .{ .name = "dispatch", .src = "src/internal/dispatch.zig", .deps = &.{ "spec", "dec_ctx", "segments" }, .pic = true },
    .{ .name = "block", .src = "src/internal/block.zig", .deps = &.{ "spec", "bitreader", "dec_ctx", "huffdec", "idct", "ycc" }, .pic = true },
    .{ .name = "mcu", .src = "src/internal/mcu.zig", .deps = &.{ "spec", "bitreader", "block", "dec_ctx" }, .pic = true },
    .{ .name = "whole", .src = "src/internal/whole.zig", .deps = &.{ "spec", "bitreader", "dec_ctx", "dispatch", "mcu", "ycc" }, .pic = true },
    .{ .name = "stream", .src = "src/internal/stream.zig", .deps = &.{ "spec", "bitreader", "dec_ctx", "dispatch", "mcu", "ycc" }, .pic = true },
};

fn buildFwJpeg(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const imgdec_mod = pb.depMod("fw_imgdec", "fw_imgdec");
    const built = buildInternalDag(pb, &jpeg_internal);
    const jpeg_mod = pb.addModule("fw_jpeg", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_imgdec", .module = imgdec_mod },
        },
    });
    for (jpeg_internal) |e| jpeg_mod.addImport(e.name, built.get(e.name).?);
}

fn buildFwKeyboard(pb: *ws.PkgBuilder) void {
    const imps = [_]Import{
        .{ .name = "fw_ui_core", .module = pb.depMod("fw_ui", "core") },
    };
    _ = pb.addModule("core", .{
        .root_source_file = pb.path("src/fw_keyboard_core.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &imps,
    });
    _ = pb.addModule("fw_keyboard", .{
        .root_source_file = pb.path("src/fw_keyboard_core.zig"),
        .imports = &imps,
    });
}

fn buildFwWidget(pb: *ws.PkgBuilder) void {
    const cap = pb.opts.widget_debug_record_cap orelse 256;
    if (cap == 0 or cap > 256) @panic("widget-debug-record-cap must be between 1 and 256");
    const dbg_opts = pb.b.addOptions();
    dbg_opts.addOption(usize, "widget_debug_record_cap", cap);

    const exported_debug = pb.addModule("debug", .{ .root_source_file = pb.path("src/widget_debug.zig") });
    exported_debug.addOptions("build_options", dbg_opts);

    const core_mod = pb.depMod("fw_core", "fw_core");
    const gfx_mod = pb.depMod("fw_gfx", "fw_gfx");
    const box_dep = pb.dependency("fw_box", .{ .target = pb.target, .optimize = pb.optimize });
    const ui_dep = pb.dependency("fw_ui", .{ .target = pb.target, .optimize = pb.optimize });
    const box_core = box_dep.module("core");
    const ui_core = ui_dep.module("core");

    const exported_widget = pb.addModule("fw_widget", .{
        .root_source_file = pb.path("src/fw_widget.zig"),
        .imports = &.{
            .{ .name = "debug", .module = exported_debug },
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_box_core", .module = box_core },
            .{ .name = "fw_ui_core", .module = ui_core },
        },
    });
    const panel_paint = pb.addModule("panel_paint", .{
        .root_source_file = pb.path("src/panel_paint.zig"),
        .imports = &.{.{ .name = "fw_gfx", .module = gfx_mod }},
    });
    _ = pb.addModule("widget_paint_abi", .{ .root_source_file = pb.path("src/widget_paint.zig") });
    _ = pb.addModule("fw_widget_host", .{
        .root_source_file = pb.path("src/host_package.zig"),
        .imports = &.{
            .{ .name = "fw_gfx", .module = gfx_mod },
            .{ .name = "panel_paint", .module = panel_paint },
            .{ .name = "box", .module = box_dep.module("fw_box") },
            .{ .name = "ui", .module = ui_dep.module("fw_ui") },
            .{ .name = "fw_widget", .module = exported_widget },
        },
    });
}

fn buildFwWifi(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const c6_mod = pb.depMod("fw_c6link", "fw_c6link");
    _ = pb.addModule("fw_wifi", .{
        .root_source_file = pb.path("src/fw_wifi.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_c6link", .module = c6_mod },
        },
    });
}

fn buildRa8Posix(pb: *ws.PkgBuilder) void {
    const imps = [_]Import{
        .{ .name = "fw_if_api", .module = pb.depMod("if", "fw_if_api") },
        .{ .name = "ra8_io", .module = pb.depMod("ra8_io", "ra8_io") },
        .{ .name = "fw_mem", .module = pb.depMod("fw_mem", "fw_mem") },
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
    };
    const opts = pb.b.addOptions();
    opts.addOption(bool, "posix_test", pb.opts.posix_test orelse false);
    const opts_mod = opts.createModule();

    const api_mod = pb.addModule("ra8_posix", .{
        .root_source_file = pb.path("src/posix_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .link_libc = !pb.isFreestanding(),
        .imports = &imps,
    });
    api_mod.addImport("build_options", opts_mod);
}

fn buildFwOsAudio(pb: *ws.PkgBuilder) void {
    const fw_rpc_mod = pb.depMod("fw_rpc", "fw_rpc");
    const fw_audio_dsp_mod = pb.b.createModule(.{
        .root_source_file = pb.b.path("libs/drivers/fw_audio/src/dsp/root.zig"),
    });
    const fw_audio_lossless_mod = pb.b.createModule(.{
        .root_source_file = pb.b.path("libs/drivers/fw_audio/src/lossless/root.zig"),
    });
    const fw_audio_lossy_mod = pb.b.createModule(.{
        .root_source_file = pb.b.path("libs/drivers/fw_audio/src/lossy/root.zig"),
    });
    _ = pb.addModule("fw_os_audio", .{
        .root_source_file = pb.path("src/root.zig"),
        .imports = &.{
            .{ .name = "fw_rpc", .module = fw_rpc_mod },
            .{ .name = "fw_audio_dsp", .module = fw_audio_dsp_mod },
            .{ .name = "fw_audio_lossless", .module = fw_audio_lossless_mod },
            .{ .name = "fw_audio_lossy", .module = fw_audio_lossy_mod },
        },
    });
}
