//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package definitions for the two in-tree packages the host test
//! graph (`tests/zig_host`) links beyond the root graph's other registries:
//! `fw_net_policy` and `ra8_posix`. Each mirrors
//! the package's own `build.zig` (which stays intact for standalone builds).

const std = @import("std");
const ws = @import("workspace.zig");

pub const specs: []const ws.Spec = &.{
    .{ .name = "fw_net_policy", .root = "libs/net/fw_net_policy", .build_fn = buildNetPolicy },
    .{ .name = "ra8_posix", .root = "libs/core/ra8_posix", .build_fn = buildPosix },
};

fn buildNetPolicy(pb: *ws.PkgBuilder) void {
    const library_module = pb.addModule("fw_net_policy", .{
        .root_source_file = pb.path("src/urlguard.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
    });
    const library = pb.addLibrary(.{
        .name = "fw_net_policy",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
}

const PosixDeps = struct {
    if_pkg: ws.Package,
    io_pkg: ws.Package,
    mem_pkg: ws.Package,
    core_pkg: ws.Package,

    fn wire(self: PosixDeps, mod: *std.Build.Module) void {
        mod.addImport("fw_if_api", self.if_pkg.module("fw_if_api"));
        mod.addImport("ra8_io", self.io_pkg.module("ra8_io"));
        mod.addImport("fw_mem", self.mem_pkg.module("fw_mem"));
        mod.addImport("fw_core", self.core_pkg.module("fw_core"));
    }
};

/// `libs/core/ra8_posix`: confined POSIX filesystem, raw-descriptor byte stream
/// backend, and host runtime composition. `-Dposix_test` (`Options.posix_test`)
/// enables the raw POSIX white-box directory-reader seam.
fn buildPosix(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const deps: PosixDeps = .{
        .if_pkg = pb.dependency("if", dep_opts),
        .io_pkg = pb.dependency("ra8_io", dep_opts),
        .mem_pkg = pb.dependency("fw_mem", dep_opts),
        .core_pkg = pb.dependency("fw_core", dep_opts),
    };

    const options = b.addOptions();
    options.addOption(bool, "posix_test", pb.opts.posix_test orelse false);
    const options_mod = options.createModule();

    const api_mod = pb.addModule("ra8_posix", .{
        .root_source_file = pb.path("src/posix_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .link_libc = pb.target.result.os.tag != .freestanding,
    });
    deps.wire(api_mod);
    api_mod.addImport("build_options", options_mod);

    const root_mod = b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
    });
    const library = pb.addLibrary(.{
        .name = "ra8_posix",
        .linkage = .static,
        .root_module = root_mod,
    });
    library.bundle_compiler_rt = false;
    library.link_function_sections = true;
    library.link_data_sections = true;

    const units = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "ra8_posix_io_stream", .path = "src/io_stream_posix.zig" },
        .{ .name = "ra8_posix_fs", .path = "src/fs_posix_entry.zig" },
        .{ .name = "ra8_posix_host", .path = "src/host.zig" },
    };
    for (units) |unit| {
        const mod = b.createModule(.{
            .root_source_file = pb.path(unit.path),
            .target = pb.target,
            .optimize = pb.optimize,
            .pic = true,
            .link_libc = true,
        });
        deps.wire(mod);
        mod.addImport("build_options", options_mod);
        const object = b.addObject(.{ .name = unit.name, .root_module = mod });
        object.bundle_compiler_rt = false;
        object.link_function_sections = true;
        object.link_data_sections = true;
        library.root_module.addObject(object);
    }
}
