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
    .{ .name = "fw_arch_armv8m", .root = "libs/core/fw_arch_armv8m", .build_fn = buildFwArchArmv8m },
    .{ .name = "fw_rtos", .root = "libs/os/fw_rtos", .build_fn = buildFwRtos },
    .{ .name = "if_ra8_cgc", .root = "libs/hal/if_ra8_cgc", .build_fn = buildIfRa8Cgc },
    .{ .name = "if_ra8_gpt", .root = "libs/hal/if_ra8_gpt", .build_fn = buildIfRa8Gpt },
    .{ .name = "fw_app", .root = "libs/os/fw_app", .build_fn = buildFwApp },
    .{ .name = "fw_modem_at", .root = "libs/net/fw_modem_at", .build_fn = buildFwModemAt },
    .{ .name = "fw_ota", .root = "libs/os/fw_ota", .build_fn = buildFwOta },
    .{ .name = "fw_tls", .root = "libs/security/fw_tls", .build_fn = buildFwTls },
    .{ .name = "fw_update", .root = "libs/os/fw_update", .build_fn = buildFwUpdate },
    .{ .name = "fw_c6link", .root = "libs/net/fw_c6link", .build_fn = buildFwC6link },
    .{ .name = "fw_camera", .root = "libs/drivers/fw_camera", .build_fn = buildFwCamera },
    .{ .name = "fw_epd_cal", .root = "libs/drivers/fw_epd_cal", .build_fn = buildFwEpdCal },
    .{ .name = "fw_jpeg", .root = "libs/codecs/fw_jpeg", .build_fn = buildFwJpeg },
    .{ .name = "fw_keyboard", .root = "libs/os/fw_keyboard", .build_fn = buildFwKeyboard },
    .{ .name = "fw_translate", .root = "libs/core/fw_translate", .build_fn = buildFwTranslate },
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
const core_time_units = [_][]const u8{ "reload", "tick", "cpu", "delay", "hooks" };
const core_decomp_units = [_][]const u8{ "policy", "ratio", "budget", "zip_eocd" };
const core_error_units = [_][]const u8{ "fatal", "sink" };

fn buildFwCore(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const free = pb.isFreestanding();
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "abi_prefix", pb.opts.abi_prefix orelse "");

    const zig_api_mod = pb.mod("src/zig_api.zig", &.{}, null);
    const fs_api = pb.addModule("ra8_freestanding", .{
        .root_source_file = pb.path("src/freestanding_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    fs_api.addOptions("build_options", build_options);

    const freestanding_unit = pb.mod("src/freestanding.zig", &.{}, null);
    freestanding_unit.addOptions("build_options", build_options);
    inline for (core_freestanding_units) |u| {
        freestanding_unit.addImport(
            b.fmt("freestanding_{s}", .{u}),
            pb.mod(b.fmt("src/internal/freestanding/{s}.zig", .{u}), &.{}, null),
        );
    }
    if (!free) {
        const fs_root = pb.mod("src/freestanding_root.zig", &.{
            .{ .name = "freestanding_unit", .module = freestanding_unit },
        }, true);
        _ = pb.staticLib("fw_core", fs_root, .{ .bundle_rt = .never });
    }

    const pin_val = pb.mod("src/pin_validator.zig", &.{
        .{ .name = "pin_validator_registry", .module = pb.mod("src/internal/pin_validator/registry.zig", &.{}, null) },
    }, null);
    const time_systick = pb.mod("src/time_interface_systick.zig", &.{}, null);

    var time_mods = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (core_time_units) |u| {
        time_mods.put(u, pb.mod(b.fmt("src/internal/time/{s}.zig", .{u}), &.{}, null)) catch @panic("OOM");
    }
    time_mods.get("delay").?.addImport("time_cpu", time_mods.get("cpu").?);
    time_mods.get("delay").?.addImport("time_tick", time_mods.get("tick").?);
    time_mods.get("hooks").?.addImport("time_cpu", time_mods.get("cpu").?);
    const time_unit = pb.mod("src/time.zig", &.{}, null);
    inline for (core_time_units) |u| {
        time_unit.addImport(b.fmt("time_{s}", .{u}), time_mods.get(u).?);
    }

    const log_fmt = pb.mod("src/internal/log/format.zig", &.{}, null);
    const log_err_names = pb.mod("src/internal/log/err_names.zig", &.{}, null);
    const log_itm = pb.mod("src/internal/log/itm.zig", &.{}, null);
    const log_line = pb.mod("src/internal/log/line.zig", &.{.{ .name = "log_format", .module = log_fmt }}, null);
    const log_unit = pb.mod("src/log.zig", &.{
        .{ .name = "log_itm", .module = log_itm },
        .{ .name = "log_line", .module = log_line },
        .{ .name = "log_err_names", .module = log_err_names },
    }, null);

    var decomp_mods = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (core_decomp_units) |u| {
        decomp_mods.put(u, pb.mod(b.fmt("src/internal/decomp/{s}.zig", .{u}), &.{}, null)) catch @panic("OOM");
    }
    decomp_mods.get("ratio").?.addImport("decomp_policy", decomp_mods.get("policy").?);
    decomp_mods.get("budget").?.addImport("decomp_policy", decomp_mods.get("policy").?);
    decomp_mods.get("budget").?.addImport("decomp_ratio", decomp_mods.get("ratio").?);
    const decomp_unit = pb.mod("src/decomp.zig", &.{}, null);
    inline for (core_decomp_units) |u| {
        decomp_unit.addImport(b.fmt("decomp_{s}", .{u}), decomp_mods.get(u).?);
    }

    const fault_record = pb.depMod("fw_arch_armv8m", "fault_record");
    const fault_crc32 = pb.mod("src/internal/fault/crc32.zig", &.{}, null);
    const fault_crashlog = pb.mod("src/internal/fault/crashlog.zig", &.{
        .{ .name = "fault_record", .module = fault_record },
        .{ .name = "fault_crc32", .module = fault_crc32 },
    }, null);

    var err_mods = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (core_error_units) |u| {
        err_mods.put(u, pb.mod(b.fmt("src/internal/error/{s}.zig", .{u}), &.{}, null)) catch @panic("OOM");
    }
    const err_handler = pb.mod("src/error_handler.zig", &.{}, null);
    const err_sink = pb.mod("src/error_sink.zig", &.{}, null);
    inline for (core_error_units) |u| {
        err_handler.addImport(b.fmt("error_{s}", .{u}), err_mods.get(u).?);
        err_sink.addImport(b.fmt("error_{s}", .{u}), err_mods.get(u).?);
    }

    const infra = pb.mod("src/infrastructure.zig", &.{
        .{ .name = "infrastructure_canary", .module = pb.mod("src/internal/infrastructure/canary.zig", &.{}, null) },
        .{ .name = "pin_validator", .module = pin_val },
    }, null);
    const sbrk = pb.mod("src/sbrk_trap.zig", &.{
        .{ .name = "heap_sbrk", .module = pb.mod("src/internal/heap/sbrk.zig", &.{}, null) },
    }, null);
    const sec_cmp = pb.mod("src/internal/secure/compare.zig", &.{}, null);
    const sec_scrub = pb.mod("src/internal/secure/scrub.zig", &.{}, null);
    const sec_unit = pb.mod("src/secure.zig", &.{
        .{ .name = "secure_compare", .module = sec_cmp },
        .{ .name = "secure_scrub", .module = sec_scrub },
    }, null);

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

    const boot_region = pb.mod("src/boot_region.zig", &.{
        .{ .name = "boot_region", .module = pb.mod("src/internal/boot/region.zig", &.{}, null) },
    }, null);
    const crashlog = pb.mod("src/crashlog.zig", &.{
        .{ .name = "fault_crashlog", .module = fault_crashlog },
        .{ .name = "fault_record", .module = fault_record },
        .{ .name = "fault_crc32", .module = fault_crc32 },
    }, null);

    const common_imports = [_]Import{
        .{ .name = "pin_validator_unit", .module = pin_val },
        .{ .name = "time_interface_systick_unit", .module = time_systick },
        .{ .name = "time_unit", .module = time_unit },
        .{ .name = "log_unit", .module = log_unit },
        .{ .name = "decomp_unit", .module = decomp_unit },
        .{ .name = "crashlog_unit", .module = crashlog },
        .{ .name = "error_sink", .module = err_sink },
        .{ .name = "infrastructure_unit", .module = infra },
        .{ .name = "sbrk_trap_unit", .module = sbrk },
        .{ .name = "boot_region_unit", .module = boot_region },
        .{ .name = "secure_unit", .module = sec_unit },
    };

    if (!free) {
        err_handler.pic = true;
        const eh_obj = b.addObject(.{ .name = "error_handler", .root_module = err_handler });
        const root = pb.mod("src/root.zig", &common_imports, true);
        _ = pb.staticLib("fw_core_zig", root, .{ .bundle_rt = .never });
        root.addObject(eh_obj);
    } else {
        err_handler.unwind_tables = .none;
        const eh_obj = b.addObject(.{ .name = "error_handler", .root_module = err_handler });
        eh_obj.link_function_sections = true;
        eh_obj.link_data_sections = true;
        const image_root = b.createModule(.{
            .root_source_file = pb.path("src/image_root.zig"),
            .target = pb.target,
            .optimize = pb.optimize,
            .unwind_tables = .none,
            .imports = &common_imports,
        });
        image_root.addImport("freestanding_unit", freestanding_unit);
        _ = pb.staticLib("fw_core", image_root, .{ .sections = true, .pic = false, .bundle_rt = .never });
        image_root.addObject(eh_obj);
    }
}

fn buildFwArchArmv8m(pb: *ws.PkgBuilder) void {
    const free = pb.isFreestanding();
    const fault_scb = pb.mod("src/internal/scb.zig", &.{}, null);
    const fault_record = pb.addModule("fault_record", .{
        .root_source_file = pb.path("src/internal/fault/record.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const scb_unit = pb.mod("src/scb.zig", &.{.{ .name = "fault_scb", .module = fault_scb }}, null);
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
    }, null);
    const root = pb.addModule("fw_arch_armv8m", .{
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
    _ = pb.staticLib("fw_arch_armv8m", root, .{
        .sections = free,
        .pic = !free,
        .bundle_rt = .never,
    });
}

fn buildFwRtos(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("fw_rtos", .{ .root_source_file = pb.path("src/root.zig") });
    _ = pb.addModule("rtos_runtime", .{ .root_source_file = pb.path("src/runtime.zig") });
    _ = pb.staticLib("fw_rtos", pb.mod("src/root.zig", &.{}, null), .{ .pic = false, .bundle_rt = .never });

    const host_rtos = pb.b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.b.graph.host,
        .optimize = .ReleaseFast,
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
    _ = pb.addModule("if_ra8_cgc", .{
        .root_source_file = pb.path("src/if_ra8_cgc.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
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
    const root = pb.mod("src/root.zig", &.{
        .{ .name = "clock_map_unit", .module = map_abi },
        .{ .name = "clock_ops_unit", .module = ops_abi },
        .{ .name = "clock_map", .module = clock_map },
    }, null);
    _ = pb.staticLib("if_ra8_cgc", root, .{ .pic = false });
}

fn buildIfRa8Gpt(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("if_ra8_gpt", .{
        .root_source_file = pb.path("src/if_ra8_gpt.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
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
    const root = pb.mod("src/root.zig", &.{
        .{ .name = "timer_ra8", .module = pb.mod("src/timer_ra8.zig", &abi_imps, null) },
        .{ .name = "pwm_ra8", .module = pb.mod("src/pwm_ra8.zig", &abi_imps, null) },
        .{ .name = "claim", .module = claim },
    }, null);
    _ = pb.staticLib("if_ra8_gpt", root, .{ .pic = false });
}

fn buildFwApp(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const exports = [_]struct { name: []const u8, src: []const u8 }{
        .{ .name = "fw_app", .src = "src/internal/root.zig" },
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
    _ = pb.staticLib("fw_app", pb.mod("src/fw_app.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true), .{});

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
    const test_helpers = pb.opts.test_helpers orelse false;
    const opts = pb.b.addOptions();
    opts.addOption(bool, "test_helpers", test_helpers);
    const lib_mod = pb.addModule("fw_modem_at", .{
        .root_source_file = pb.path("src/modem_at.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    lib_mod.addOptions("build_options", opts);
    _ = pb.staticLib(if (test_helpers) "fw_modem_at_test_helpers" else "fw_modem_at", lib_mod, .{});
}

fn buildFwOta(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    _ = pb.addModule("fw_ota", .{
        .root_source_file = pb.path("src/fw_ota.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const upd = pb.dependency("fw_update", .{ .target = pb.target, .optimize = pb.optimize });
    const lib_mod = pb.mod("src/ota.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "err", .module = upd.module("err") },
        .{ .name = "pipeline", .module = upd.module("pipeline") },
        .{ .name = "session", .module = upd.module("session") },
        .{ .name = "bundle", .module = upd.module("bundle") },
    }, true);
    const lib = pb.staticLib("fw_ota", lib_mod, .{});
    const reset_hook = pb.b.addObject(.{
        .name = "fw_ota_reset_hook",
        .root_module = pb.mod("src/reset_hook.zig", &.{}, null),
    });
    lib.root_module.addObject(reset_hook);
}

fn buildFwTls(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const opts = pb.b.addOptions();
    opts.addOption(bool, "off_target", pb.opts.off_target orelse !pb.isFreestanding());
    const tls_mod = pb.addModule("fw_tls", .{
        .root_source_file = pb.path("src/tls.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
    });
    const lib_mod = pb.mod("src/root.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true);
    lib_mod.addOptions("build_config", opts);
    _ = pb.staticLib("fw_tls", lib_mod, .{});

    const crypto_api = pb.mod("src/internal/core/crypto_api.zig", &.{.{ .name = "fw_tls", .module = tls_mod }}, true);
    _ = pb.staticLib("fw_tls_crypto", crypto_api, .{ .sections = true });
}

fn buildFwUpdate(pb: *ws.PkgBuilder) void {
    const err_mod = pb.addModule("err", .{
        .root_source_file = pb.path("src/internal/err.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const pipeline_mod = pb.addModule("pipeline", .{
        .root_source_file = pb.path("src/internal/pipeline.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "err", .module = err_mod }},
    });
    const session_mod = pb.addModule("session", .{
        .root_source_file = pb.path("src/internal/session.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "err", .module = err_mod },
            .{ .name = "pipeline", .module = pipeline_mod },
        },
    });
    const bundle_mod = pb.addModule("bundle", .{
        .root_source_file = pb.path("src/internal/bundle.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "err", .module = err_mod },
            .{ .name = "pipeline", .module = pipeline_mod },
            .{ .name = "session", .module = session_mod },
        },
    });
    const reconcile_mod = pb.addModule("reconcile", .{
        .root_source_file = pb.path("src/internal/reconcile.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "err", .module = err_mod },
            .{ .name = "bundle", .module = bundle_mod },
        },
    });
    const abi_mod = pb.mod("src/update.zig", &.{
        .{ .name = "err", .module = err_mod },
        .{ .name = "pipeline", .module = pipeline_mod },
        .{ .name = "session", .module = session_mod },
    }, null);
    const bundle_abi = pb.mod("src/bundle.zig", &.{
        .{ .name = "err", .module = err_mod },
        .{ .name = "pipeline", .module = pipeline_mod },
        .{ .name = "session", .module = session_mod },
        .{ .name = "bundle", .module = bundle_mod },
        .{ .name = "update_api", .module = abi_mod },
    }, null);
    const reconcile_abi = pb.mod("src/reconcile.zig", &.{
        .{ .name = "err", .module = err_mod },
        .{ .name = "bundle", .module = bundle_mod },
        .{ .name = "reconcile", .module = reconcile_mod },
    }, null);
    _ = pb.addModule("fw_update", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{
            .{ .name = "update_api", .module = abi_mod },
            .{ .name = "bundle_api", .module = bundle_abi },
            .{ .name = "reconcile_api", .module = reconcile_abi },
        },
    });
}

fn buildFwC6link(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("fw_c6link", .{
        .root_source_file = pb.path("src/fw_c6link.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const public_h = pb.mod("src/internal/c6link_types.zig", &.{}, null);
    const rpc_h = pb.mod("src/internal/c6link_rpc_types.zig", &.{.{ .name = "c6link_h", .module = public_h }}, null);
    const c6proto = pb.addModule("c6proto", .{
        .root_source_file = pb.path("src/proto/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const lib_mod = pb.mod("src/fw_c6link_lib.zig", &.{
        .{ .name = "c6link_h", .module = public_h },
        .{ .name = "c6link_rpc_h", .module = rpc_h },
        .{ .name = "c6proto", .module = c6proto },
    }, true);
    _ = pb.staticLib("fw_c6link", lib_mod, .{});
}

fn buildFwCamera(pb: *ws.PkgBuilder) void {
    const cam_mod = pb.addModule("fw_camera", .{
        .root_source_file = pb.path("src/fw_camera.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = pb.addModule("camera_abi_types", .{ .root_source_file = pb.path("src/abi_types.zig") });
    const cam_imports = [_]Import{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "fw_jpeg", .module = pb.depMod("fw_jpeg", "fw_jpeg") },
        .{ .name = "fw_ov5640", .module = pb.depMod("fw_ov5640", "fw_ov5640") },
        .{ .name = "fw_camera", .module = cam_mod },
    };
    const root_mod = pb.b.createModule(.{ .target = pb.target, .optimize = pb.optimize, .pic = true });
    const lib = pb.staticLib("fw_camera", root_mod, .{});
    for ([_][]const u8{
        "src/camera.zig",
        "src/source_memory.zig",
        "src/codec_passthrough.zig",
        "src/codec_jpeg_sw.zig",
    }) |src| {
        const obj = pb.b.addObject(.{
            .name = std.fs.path.stem(src),
            .root_module = pb.mod(src, &cam_imports, true),
        });
        lib.root_module.addObject(obj);
    }
}

fn buildFwEpdCal(pb: *ws.PkgBuilder) void {
    const core_mod = pb.depMod("fw_core", "fw_core");
    const cfg = pb.b.addOptions();
    cfg.addOption(?u16, "bench_vcom_mv", pb.opts.bench_vcom_mv);
    cfg.addOption(bool, "production_build", pb.opts.production_build orelse false);
    _ = pb.addModule("fw_epd_cal", .{ .root_source_file = pb.path("src/internal/root.zig") });
    const lib_mod = pb.mod("src/fw_epd_cal.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true);
    lib_mod.addOptions("build_config", cfg);
    _ = pb.staticLib("fw_epd_cal", lib_mod, .{});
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
    const built = buildInternalDag(pb, &jpeg_internal);
    _ = pb.addModule("fw_jpeg", .{
        .root_source_file = pb.path("src/fw_jpeg.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "fw_imgdec", .module = pb.depMod("fw_imgdec", "fw_imgdec") }},
    });
    const root_mod = pb.mod("src/root.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true);
    for (jpeg_internal) |e| root_mod.addImport(e.name, built.get(e.name).?);
    _ = pb.staticLib("fw_jpeg", root_mod, .{ .sections = true });
}

fn buildFwKeyboard(pb: *ws.PkgBuilder) void {
    const imps = [_]Import{
        .{ .name = "fw_core", .module = pb.depMod("fw_core", "fw_core") },
        .{ .name = "fw_ui_core", .module = pb.depMod("fw_ui", "core") },
    };
    const core_kbd = pb.addModule("core", .{
        .root_source_file = pb.path("src/fw_keyboard_core.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &imps,
    });
    _ = pb.addModule("fw_keyboard", .{
        .root_source_file = pb.path("src/fw_keyboard_core.zig"),
        .imports = &imps,
    });
    _ = pb.staticLib("fw_keyboard", pb.mod("src/fw_keyboard.zig", &.{.{ .name = "core", .module = core_kbd }}, true), .{});
}

const translate_dag = [_]DagEntry{
    .{ .name = "err", .src = "src/internal/err.zig" },
    .{ .name = "crc32", .src = "src/internal/crc32.zig" },
    .{ .name = "sidecar", .src = "src/internal/sidecar.zig", .deps = &.{ "crc32", "err" } },
    .{ .name = "lang", .src = "src/internal/lang.zig", .deps = &.{ "err", "sidecar" } },
    .{ .name = "glossary", .src = "src/internal/glossary.zig", .deps = &.{ "crc32", "err", "sidecar", "lang" } },
    .{ .name = "ocr", .src = "src/internal/ocr_preprocess.zig", .deps = &.{"err"} },
    .{ .name = "vocab", .src = "src/internal/vocab.zig", .deps = &.{ "crc32", "err" } },
    .{ .name = "tokenizer", .src = "src/internal/tokenizer.zig", .deps = &.{ "vocab", "err" } },
    .{ .name = "overlay_mask", .src = "src/internal/overlay_mask.zig", .deps = &.{"sidecar"} },
    .{ .name = "overlay", .src = "src/internal/overlay.zig", .deps = &.{ "err", "sidecar", "overlay_mask" } },
    .{ .name = "ctc_decode", .src = "src/internal/ctc_decode.zig", .deps = &.{ "crc32", "err", "lang" } },
    .{ .name = "detector_group", .src = "src/internal/detector_group.zig" },
    .{ .name = "detector_post", .src = "src/internal/detector_post.zig", .deps = &.{ "detector_group", "err" } },
    .{ .name = "chapter_checkpoint", .src = "src/internal/chapter_checkpoint.zig", .deps = &.{ "crc32", "err", "glossary", "sidecar" } },
    .{ .name = "chapter_job", .src = "src/internal/chapter_job.zig", .deps = &.{ "chapter_checkpoint", "err", "glossary", "lang", "overlay", "sidecar" } },
    .{ .name = "marian_ops", .src = "src/internal/marian_ops.zig" },
    .{ .name = "marian_container", .src = "src/internal/marian_container.zig", .deps = &.{ "crc32", "err" } },
    .{ .name = "marian", .src = "src/internal/marian.zig", .deps = &.{ "marian_ops", "marian_container", "err" } },
    .{ .name = "marian_batch_plan", .src = "src/internal/marian_batch_plan.zig", .deps = &.{ "marian_container", "err" } },
    .{ .name = "marian_batch_step", .src = "src/internal/marian_batch_step.zig", .deps = &.{ "marian_ops", "marian_container", "marian_batch_plan" } },
    .{ .name = "marian_batch", .src = "src/internal/marian_batch.zig", .deps = &.{ "marian_ops", "marian_batch_plan", "marian_batch_step" } },
    .{ .name = "fw_translate_abi", .src = "src/translate.zig", .deps = &.{ "err", "sidecar", "lang", "glossary", "ocr", "vocab", "tokenizer", "overlay" }, .pic = true },
    .{ .name = "ctc_decode_abi", .src = "src/ctc_decode.zig", .deps = &.{ "ctc_decode", "err" }, .pic = true },
    .{ .name = "detector_post_abi", .src = "src/detector_post.zig", .deps = &.{ "detector_post", "err" }, .pic = true },
    .{ .name = "chapter_job_abi", .src = "src/chapter_job.zig", .deps = &.{ "err", "chapter_job", "sidecar", "overlay" }, .pic = true },
    .{ .name = "marian_abi", .src = "src/marian.zig", .deps = &.{ "marian", "marian_batch", "err" }, .pic = true },
};

fn buildFwTranslate(pb: *ws.PkgBuilder) void {
    const built = buildInternalDag(pb, &translate_dag);
    const fw_mod = pb.addModule("fw_translate", .{
        .root_source_file = pb.path("src/fw_translate.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    for ([_][]const u8{
        "sidecar",     "vocab",            "overlay",
        "ctc_decode",  "detector_post",    "chapter_checkpoint",
        "chapter_job", "marian_container", "marian_batch_plan",
    }) |n| fw_mod.addImport(n, built.get(n).?);

    const root_mod = pb.mod("src/root.zig", &.{
        .{ .name = "fw_translate_abi", .module = built.get("fw_translate_abi").? },
        .{ .name = "ctc_decode_abi", .module = built.get("ctc_decode_abi").? },
        .{ .name = "detector_post_abi", .module = built.get("detector_post_abi").? },
        .{ .name = "chapter_job_abi", .module = built.get("chapter_job_abi").? },
        .{ .name = "marian_abi", .module = built.get("marian_abi").? },
    }, true);
    _ = pb.staticLib("fw_translate", root_mod, .{ .sections = true, .bundle_rt = .never });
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

    const lib_mod = pb.mod("src/fw_widget.zig", &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_box_core", .module = box_core },
        .{ .name = "fw_ui_core", .module = ui_core },
    }, null);
    if (pb.optimize == .debug) {
        const dbg_mod = pb.mod("src/widget_debug.zig", &.{}, null);
        dbg_mod.addOptions("build_options", dbg_opts);
        lib_mod.addImport("debug", dbg_mod);
    }
    _ = pb.staticLib("fw_widget", lib_mod, .{ .pic = false });
}

fn buildFwWifi(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("fw_wifi", .{
        .root_source_file = pb.path("src/fw_wifi.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const core_mod = pb.depMod("fw_core", "fw_core");
    const c6_mod = pb.depMod("fw_c6link", "fw_c6link");
    const lib = pb.staticLib("fw_wifi", pb.mod("src/wifi.zig", &.{.{ .name = "fw_core", .module = core_mod }}, true), .{});
    const backend = pb.b.addObject(.{
        .name = "fw_wifi_c6link",
        .root_module = pb.mod("src/wifi_c6link.zig", &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_c6link", .module = c6_mod },
        }, true),
    });
    lib.root_module.addObject(backend);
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

    const lib = pb.staticLib("ra8_posix", pb.mod("src/root.zig", &.{}, true), .{
        .sections = true,
        .bundle_rt = .never,
    });
    for ([_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "ra8_posix_io_stream", .path = "src/io_stream_posix.zig" },
        .{ .name = "ra8_posix_fs", .path = "src/fs_posix_entry.zig" },
        .{ .name = "ra8_posix_host", .path = "src/host.zig" },
    }) |u| {
        const um = pb.b.createModule(.{
            .root_source_file = pb.path(u.path),
            .target = pb.target,
            .optimize = pb.optimize,
            .pic = true,
            .link_libc = true,
            .imports = &imps,
        });
        um.addImport("build_options", opts_mod);
        const obj = pb.b.addObject(.{ .name = u.name, .root_module = um });
        obj.bundle_compiler_rt = false;
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        lib.root_module.addObject(obj);
    }
}
