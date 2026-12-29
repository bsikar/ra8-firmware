//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `fw_core`.
//!
//! WHAT THIS LIBRARY SHIPS DEPENDS ON WHO LINKS IT:
//!
//! A HOST build emits TWO static archives so bare libc symbol names do not
//! collide with the host libc:
//! - `fw_core` (`src/freestanding_root.zig`): freestanding libc primitives
//!   (`memcpy`, `memset`, `strlen`, `abs`, `rand`). `-Dabi-prefix=ra8_`
//!   prefixes that surface for host tests that link against it directly.
//! - `fw_core_zig` (`src/root.zig`): all `ra8_*` core units (time, log,
//!   decomp, crashlog, error handler/sink, infrastructure, sbrk trap, boot
//!   region, pin validator, secure compare/scrub).
//!
//! A FREESTANDING build emits ONE static archive, `fw_core`
//! (`src/image_root.zig`), combining both roots.
//!
//! Both host archives are compiled PIC so PIE host executables can link them.
//! `bundle_compiler_rt` is disabled so Zig's compiler_rt does not duplicate
//! `memcpy`/`memset`/`memmove`/`memcmp`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

/// Units under `src/internal/freestanding/`. Each is its own module so the
/// tests can import the same module objects the archive does.
const freestanding_units = [_][]const u8{ "mem", "str", "math", "rand" };

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const abi_prefix = b.option(
        []const u8,
        "abi-prefix",
        "Prefix for the freestanding archive's exported C symbols (\"ra8_\" for the host suite, empty for an image)",
    ) orelse "";

    const build_options = b.addOptions();
    build_options.addOption([]const u8, "abi_prefix", abi_prefix);

    const test_step = b.step("test", "Run Zig fw_core tests");
    const zig_api_mod = b.createModule(.{
        .root_source_file = b.path("src/zig_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    const freestanding_api_mod = b.addModule("ra8_freestanding", .{
        .root_source_file = b.path("src/freestanding_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    freestanding_api_mod.addOptions("build_options", build_options);

    // ---- the freestanding archive -------------------------------------
    var freestanding_modules = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (freestanding_units) |unit| {
        const module = b.createModule(.{
            .root_source_file = b.path(b.fmt("src/internal/freestanding/{s}.zig", .{unit})),
            .target = target,
            .optimize = optimize,
        });
        freestanding_modules.put(unit, module) catch @panic("OOM");
    }

    const freestanding_unit = b.createModule(.{
        .root_source_file = b.path("src/freestanding.zig"),
        .target = target,
        .optimize = optimize,
    });
    freestanding_unit.addOptions("build_options", build_options);
    freestanding_api_mod.addImport("freestanding_unit", freestanding_unit);
    inline for (freestanding_units) |unit| {
        freestanding_unit.addImport(b.fmt("freestanding_{s}", .{unit}), freestanding_modules.get(unit).?);
    }

    const freestanding_root = b.createModule(.{
        .root_source_file = b.path("src/freestanding_root.zig"),
        .target = target,
        .optimize = optimize,
    });
    freestanding_root.addImport("freestanding_unit", freestanding_unit);

    // A freestanding target takes the one composed archive below instead, so
    // only a host build installs the split halves.
    const image_build = target.result.os.tag == .freestanding;

    if (!image_build) {
        const freestanding_library = b.addLibrary(.{
            .name = "fw_core",
            .linkage = .static,
            .root_module = freestanding_root,
        });
        freestanding_library.bundle_compiler_rt = false;
        freestanding_library.root_module.pic = true;
        b.installArtifact(freestanding_library);
    }

    const freestanding_tests = b.createModule(.{
        .root_source_file = b.path("tests/freestanding.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (freestanding_units) |unit| {
        freestanding_tests.addImport(b.fmt("freestanding_{s}", .{unit}), freestanding_modules.get(unit).?);
    }
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = freestanding_tests })).step);

    // ---- the general archive ------------------------------------------
    const pin_validator_registry = b.createModule(.{
        .root_source_file = b.path("src/internal/pin_validator/registry.zig"),
        .target = target,
        .optimize = optimize,
    });

    const pin_validator_unit = b.createModule(.{
        .root_source_file = b.path("src/pin_validator.zig"),
        .target = target,
        .optimize = optimize,
    });
    pin_validator_unit.addImport("pin_validator_registry", pin_validator_registry);

    const time_interface_systick_unit = b.createModule(.{
        .root_source_file = b.path("src/time_interface_systick.zig"),
        .target = target,
        .optimize = optimize,
    });

    const time_units = [_][]const u8{ "reload", "tick", "cpu", "delay", "hooks" };
    var time_modules_by_unit = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (time_units) |unit| {
        const module = b.createModule(.{
            .root_source_file = b.path(b.fmt("src/internal/time/{s}.zig", .{unit})),
            .target = target,
            .optimize = optimize,
        });
        time_modules_by_unit.put(unit, module) catch @panic("OOM");
    }
    const time_cpu = time_modules_by_unit.get("cpu").?;
    time_modules_by_unit.get("delay").?.addImport("time_cpu", time_cpu);
    time_modules_by_unit.get("delay").?.addImport("time_tick", time_modules_by_unit.get("tick").?);
    time_modules_by_unit.get("hooks").?.addImport("time_cpu", time_cpu);

    const time_unit = b.createModule(.{
        .root_source_file = b.path("src/time.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (time_units) |unit| {
        time_unit.addImport(b.fmt("time_{s}", .{unit}), time_modules_by_unit.get(unit).?);
    }

    const log_format = b.createModule(.{
        .root_source_file = b.path("src/internal/log/format.zig"),
        .target = target,
        .optimize = optimize,
    });

    const log_err_names = b.createModule(.{
        .root_source_file = b.path("src/internal/log/err_names.zig"),
        .target = target,
        .optimize = optimize,
    });

    const log_itm = b.createModule(.{
        .root_source_file = b.path("src/internal/log/itm.zig"),
        .target = target,
        .optimize = optimize,
    });

    const log_line = b.createModule(.{
        .root_source_file = b.path("src/internal/log/line.zig"),
        .target = target,
        .optimize = optimize,
    });
    log_line.addImport("log_format", log_format);

    const log_unit = b.createModule(.{
        .root_source_file = b.path("src/log.zig"),
        .target = target,
        .optimize = optimize,
    });
    log_unit.addImport("log_itm", log_itm);
    log_unit.addImport("log_line", log_line);
    log_unit.addImport("log_err_names", log_err_names);

    const decomp_units = [_][]const u8{ "policy", "ratio", "budget", "zip_eocd" };
    var decomp_modules_by_unit = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (decomp_units) |unit| {
        const module = b.createModule(.{
            .root_source_file = b.path(b.fmt("src/internal/decomp/{s}.zig", .{unit})),
            .target = target,
            .optimize = optimize,
        });
        decomp_modules_by_unit.put(unit, module) catch @panic("OOM");
    }
    const decomp_policy = decomp_modules_by_unit.get("policy").?;
    const decomp_ratio = decomp_modules_by_unit.get("ratio").?;
    decomp_ratio.addImport("decomp_policy", decomp_policy);
    decomp_modules_by_unit.get("budget").?.addImport("decomp_policy", decomp_policy);
    decomp_modules_by_unit.get("budget").?.addImport("decomp_ratio", decomp_ratio);

    const decomp_unit = b.createModule(.{
        .root_source_file = b.path("src/decomp.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (decomp_units) |unit| {
        decomp_unit.addImport(b.fmt("decomp_{s}", .{unit}), decomp_modules_by_unit.get(unit).?);
    }

    // Cross-reset crash log: pure-C/Zig state machine + CRC-32 over the fault
    // record layout owned by `libs/core/fw_arch_armv8m` (`fw_arch_armv8m`, RA8FW-300).
    const arch_dep = b.dependency("fw_arch_armv8m", .{
        .target = target,
        .optimize = optimize,
    });
    const fault_record = arch_dep.module("fault_record");
    const fault_crc32 = b.createModule(.{
        .root_source_file = b.path("src/internal/fault/crc32.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fault_crashlog = b.createModule(.{
        .root_source_file = b.path("src/internal/fault/crashlog.zig"),
        .target = target,
        .optimize = optimize,
    });
    fault_crashlog.addImport("fault_record", fault_record);
    fault_crashlog.addImport("fault_crc32", fault_crc32);

    // The error sink pair. `ra8_fatal_error` is where every failed check
    // ends and `g_ra8_error_sink_log` is the non-fatal counterpart; the
    // allow-list already paired them, because both reach the same log
    // backend and neither is meaningful without the other's contract.
    const error_units = [_][]const u8{ "fatal", "sink" };
    var error_modules_by_unit = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (error_units) |unit| {
        const module = b.createModule(.{
            .root_source_file = b.path(b.fmt("src/internal/error/{s}.zig", .{unit})),
            .target = target,
            .optimize = optimize,
        });
        error_modules_by_unit.put(unit, module) catch @panic("OOM");
    }

    const error_units_mod = [_][]const u8{ "error_handler", "error_sink" };
    var error_unit_modules = std.StringHashMap(*std.Build.Module).init(b.allocator);
    inline for (error_units_mod) |name| {
        const module = b.createModule(.{
            .root_source_file = b.path(b.fmt("src/{s}.zig", .{name})),
            .target = target,
            .optimize = optimize,
        });
        inline for (error_units) |unit| {
            module.addImport(b.fmt("error_{s}", .{unit}), error_modules_by_unit.get(unit).?);
        }
        error_unit_modules.put(name, module) catch @panic("OOM");
    }

    // Application-layer bring-up. One internal unit, because the canary
    // region is the only thing here with any logic in it; the order of the
    // three bring-up calls is the membrane's own contract.
    const infrastructure_canary = b.createModule(.{
        .root_source_file = b.path("src/internal/infrastructure/canary.zig"),
        .target = target,
        .optimize = optimize,
    });

    const infrastructure_unit = b.createModule(.{
        .root_source_file = b.path("src/infrastructure.zig"),
        .target = target,
        .optimize = optimize,
    });
    infrastructure_unit.addImport("infrastructure_canary", infrastructure_canary);
    infrastructure_unit.addImport("pin_validator", pin_validator_unit);

    // The newlib heap trap. No internal logic to split out: the policy
    // constants are the unit, and the membrane is three lines on top of
    // them. It exports bare `_sbrk` from THIS archive rather than the
    // freestanding one, because it calls `ra8_fatal_error` and that archive
    // is a self-contained libc subset with no ra8_* dependency.
    const heap_sbrk = b.createModule(.{
        .root_source_file = b.path("src/internal/heap/sbrk.zig"),
        .target = target,
        .optimize = optimize,
    });

    const sbrk_trap_unit = b.createModule(.{
        .root_source_file = b.path("src/sbrk_trap.zig"),
        .target = target,
        .optimize = optimize,
    });
    sbrk_trap_unit.addImport("heap_sbrk", heap_sbrk);

    // The two security primitives, kept apart because they are two
    // purposes: a compare whose work cannot depend on the bytes, and a
    // scrub the optimiser is not allowed to delete.
    const secure_compare = b.createModule(.{
        .root_source_file = b.path("src/internal/secure/compare.zig"),
        .target = target,
        .optimize = optimize,
    });

    const secure_scrub = b.createModule(.{
        .root_source_file = b.path("src/internal/secure/scrub.zig"),
        .target = target,
        .optimize = optimize,
    });

    const secure_unit = b.createModule(.{
        .root_source_file = b.path("src/secure.zig"),
        .target = target,
        .optimize = optimize,
    });
    secure_unit.addImport("secure_compare", secure_compare);
    secure_unit.addImport("secure_scrub", secure_scrub);

    const exported_err = b.addModule("err", .{
        .root_source_file = b.path("src/internal/err.zig"),
        .target = target,
        .optimize = optimize,
    });
    exported_err.addImport("log_err_names", log_err_names);

    const exported_decomp = b.addModule("decomp", .{
        .root_source_file = b.path("src/internal/decomp/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (decomp_units) |unit| {
        exported_decomp.addImport(b.fmt("decomp_{s}", .{unit}), decomp_modules_by_unit.get(unit).?);
    }
    exported_decomp.addImport("err", exported_err);

    const exported_secure = b.addModule("secure", .{
        .root_source_file = b.path("src/internal/secure/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    exported_secure.addImport("secure_compare", secure_compare);
    exported_secure.addImport("secure_scrub", secure_scrub);

    const exported_core = b.addModule("fw_core", .{
        .root_source_file = b.path("src/fw_core.zig"),
        .target = target,
        .optimize = optimize,
    });
    exported_core.addImport("err", exported_err);
    exported_core.addImport("decomp", exported_decomp);
    exported_core.addImport("secure", exported_secure);
    exported_core.addImport("zig_api", zig_api_mod);

    // The startup zero-fill for `.sdram_data`. One internal unit: the
    // half-open span rule and the byte fill, plus the target/host split over
    // where the section actually is, which is the same shape the stack
    // canary uses.
    const boot_region = b.createModule(.{
        .root_source_file = b.path("src/internal/boot/region.zig"),
        .target = target,
        .optimize = optimize,
    });

    const boot_region_unit = b.createModule(.{
        .root_source_file = b.path("src/boot_region.zig"),
        .target = target,
        .optimize = optimize,
    });
    boot_region_unit.addImport("boot_region", boot_region);

    zig_api_mod.addImport("fault_crashlog", fault_crashlog);
    zig_api_mod.addImport("fault_record", fault_record);

    const crashlog_unit = b.createModule(.{
        .root_source_file = b.path("src/crashlog.zig"),
        .target = target,
        .optimize = optimize,
    });
    crashlog_unit.addImport("fault_crashlog", fault_crashlog);
    crashlog_unit.addImport("fault_record", fault_record);
    crashlog_unit.addImport("fault_crc32", fault_crc32);

    const root = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root.addImport("pin_validator_unit", pin_validator_unit);
    root.addImport("time_interface_systick_unit", time_interface_systick_unit);
    root.addImport("time_unit", time_unit);
    root.addImport("log_unit", log_unit);
    root.addImport("decomp_unit", decomp_unit);
    root.addImport("crashlog_unit", crashlog_unit);
    root.addImport("error_sink", error_unit_modules.get("error_sink").?);
    root.addImport("infrastructure_unit", infrastructure_unit);
    root.addImport("sbrk_trap_unit", sbrk_trap_unit);
    root.addImport("boot_region_unit", boot_region_unit);
    root.addImport("secure_unit", secure_unit);

    // Keep weak ra8_fatal_error in its own archive member so intra-archive callers
    // (_sbrk, boot_region_unit) emit an external relocation rather than a
    // fixed PC-relative jump that bypasses a consumer's strong override.
    const error_handler_mod = error_unit_modules.get("error_handler").?;

    if (!image_build) {
        error_handler_mod.pic = true;
        const error_handler_obj = b.addObject(.{
            .name = "error_handler",
            .root_module = error_handler_mod,
        });
        const library = b.addLibrary(.{
            .name = "fw_core_zig",
            .linkage = .static,
            .root_module = root,
        });
        library.bundle_compiler_rt = false;
        library.root_module.pic = true;
        root.addObject(error_handler_obj);
        b.installArtifact(library);
    } else {
        error_handler_mod.unwind_tables = .none;
        const error_handler_obj = b.addObject(.{
            .name = "error_handler",
            .root_module = error_handler_mod,
        });
        error_handler_obj.link_function_sections = true;
        error_handler_obj.link_data_sections = true;

        const image_root = b.createModule(.{
            .root_source_file = b.path("src/image_root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
        image_root.addImport("freestanding_unit", freestanding_unit);
        image_root.addImport("pin_validator_unit", pin_validator_unit);
        image_root.addImport("time_interface_systick_unit", time_interface_systick_unit);
        image_root.addImport("time_unit", time_unit);
        image_root.addImport("log_unit", log_unit);
        image_root.addImport("decomp_unit", decomp_unit);
        image_root.addImport("crashlog_unit", crashlog_unit);
        image_root.addImport("error_sink", error_unit_modules.get("error_sink").?);
        image_root.addImport("infrastructure_unit", infrastructure_unit);
        image_root.addImport("sbrk_trap_unit", sbrk_trap_unit);
        image_root.addImport("boot_region_unit", boot_region_unit);
        image_root.addImport("secure_unit", secure_unit);

        const image_library = b.addLibrary(.{
            .name = "fw_core",
            .linkage = .static,
            .root_module = image_root,
        });
        image_library.bundle_compiler_rt = false;
        image_library.link_function_sections = true;
        image_library.link_data_sections = true;
        image_root.addObject(error_handler_obj);
        b.installArtifact(image_library);
    }

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = pin_validator_registry })).step);

    const time_tests = b.createModule(.{
        .root_source_file = b.path("tests/time.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (time_units) |unit| {
        time_tests.addImport(b.fmt("time_{s}", .{unit}), time_modules_by_unit.get(unit).?);
    }
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = time_tests })).step);

    const log_tests = b.createModule(.{
        .root_source_file = b.path("tests/log.zig"),
        .target = target,
        .optimize = optimize,
    });
    log_tests.addImport("log_format", log_format);
    log_tests.addImport("log_line", log_line);
    log_tests.addImport("log_err_names", log_err_names);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = log_tests })).step);

    const decomp_tests = b.createModule(.{
        .root_source_file = b.path("tests/decomp.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (decomp_units) |unit| {
        decomp_tests.addImport(b.fmt("decomp_{s}", .{unit}), decomp_modules_by_unit.get(unit).?);
    }
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = decomp_tests })).step);

    const fault_tests = b.createModule(.{
        .root_source_file = b.path("tests/fault.zig"),
        .target = target,
        .optimize = optimize,
    });
    fault_tests.addImport("fault_crashlog", fault_crashlog);
    fault_tests.addImport("fault_crc32", fault_crc32);
    fault_tests.addImport("fault_record", fault_record);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = fault_tests })).step);

    const error_tests = b.createModule(.{
        .root_source_file = b.path("tests/error.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (error_units) |unit| {
        error_tests.addImport(b.fmt("error_{s}", .{unit}), error_modules_by_unit.get(unit).?);
    }
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = error_tests })).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = infrastructure_canary })).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = heap_sbrk })).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = boot_region })).step);

    const secure_tests = b.createModule(.{
        .root_source_file = b.path("tests/secure.zig"),
        .target = target,
        .optimize = optimize,
    });
    secure_tests.addImport("secure_compare", secure_compare);
    secure_tests.addImport("secure_scrub", secure_scrub);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = secure_tests })).step);

    const di_tests = b.createModule(.{
        .root_source_file = b.path("tests/di.zig"),
        .target = target,
        .optimize = optimize,
    });
    di_tests.addImport("fw_core", exported_core);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = di_tests })).step);
}
