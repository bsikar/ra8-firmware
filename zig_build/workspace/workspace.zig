//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Memoized in-tree package registry replacing root `build.zig.zon` `.path`
//! dependencies. Each package is constructed at most once per unique
//! `(name, target, optimize, options)` tuple, matching `b.dependency`
//! semantics without spawning nested `build.zig` configurators.

const std = @import("std");
const builtin = @import("builtin");

pub const Options = struct {
    target: ?std.Build.ResolvedTarget = null,
    optimize: ?std.lang.OptimizeMode = null,
    // Package options (null = package default):
    off_target: ?bool = null,
    production_build: ?bool = null,
    bench_vcom_mv: ?u16 = null,
    periph_ns_alias: ?bool = null,
    insecure_stub_crypto: ?bool = null,
    ofs1: ?[]const u8 = null,
    ofs1_sec: ?[]const u8 = null,
    dlm_lockdown_opt_in: ?bool = null,
    allow_test_signing_key: ?bool = null,
    appimg_pubkey_hex: ?[]const u8 = null,
    abi_prefix: ?[]const u8 = null,
    test_helpers: ?bool = null,
    reflow_v2_engine: ?bool = null,
    widget_debug_record_cap: ?usize = null,
    boot_cache_mpu: ?bool = null,
    boot_enable_cache_mpu: ?bool = null,
    units: ?[]const u8 = null,
    trust_zone: ?bool = null,
    app_uart_log: ?bool = null,
    has_ek_ra8d2_panel: ?bool = null,
    full_nsc_surface: ?bool = null,
    enable_root_of_trust: ?bool = null,
    host_capture: ?bool = null,
    enable_test_hooks: ?bool = null,
    posix_test: ?bool = null,
};

pub const BuildFn = *const fn (*PkgBuilder) void;

pub const Spec = struct {
    name: []const u8,
    root: []const u8,
    build_fn: BuildFn,
};

pub const Entry = struct {
    modules: std.StringHashMap(*std.Build.Module),
    artifacts: std.StringHashMap(*std.Build.Step.Compile),
    steps: std.StringHashMap(*std.Build.Step),

    fn init(allocator: std.mem.Allocator) Entry {
        return .{
            .modules = std.StringHashMap(*std.Build.Module).init(allocator),
            .artifacts = std.StringHashMap(*std.Build.Step.Compile).init(allocator),
            .steps = std.StringHashMap(*std.Build.Step).init(allocator),
        };
    }
};

pub const Package = struct {
    ws: *Workspace,
    name: []const u8,
    root: []const u8,
    entry: *Entry,

    pub fn module(self: Package, name: []const u8) *std.Build.Module {
        return self.entry.modules.get(name) orelse std.debug.panic(
            "workspace: package '{s}' does not export module '{s}'",
            .{ self.name, name },
        );
    }

    pub fn artifact(self: Package, name: []const u8) *std.Build.Step.Compile {
        return self.entry.artifacts.get(name) orelse std.debug.panic(
            "workspace: package '{s}' does not export artifact '{s}'",
            .{ self.name, name },
        );
    }

    pub fn path(self: Package, rel: []const u8) std.Build.LazyPath {
        return self.ws.b.path(joinPath(self.ws.b.allocator, self.root, rel));
    }

    pub fn step(self: Package, name: []const u8) *std.Build.Step {
        return self.findStep(name) orelse std.debug.panic(
            "workspace: package '{s}' does not export step '{s}'",
            .{ self.name, name },
        );
    }

    pub fn findStep(self: Package, name: []const u8) ?*std.Build.Step {
        return self.entry.steps.get(name);
    }
};

pub const PkgBuilder = struct {
    ws: *Workspace,
    b: *std.Build,
    name: []const u8,
    root: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    opts: Options,
    entry: *Entry,

    pub fn join(self: *PkgBuilder, rel: []const u8) []const u8 {
        return joinPath(self.b.allocator, self.root, rel);
    }

    pub fn path(self: *PkgBuilder, rel: []const u8) std.Build.LazyPath {
        return self.b.path(self.join(rel));
    }

    pub fn dependency(self: *PkgBuilder, name: []const u8, opts: Options) Package {
        return self.ws.dependency(name, opts);
    }

    pub fn addModule(
        self: *PkgBuilder,
        name: []const u8,
        mod_opts: std.Build.Module.CreateOptions,
    ) *std.Build.Module {
        const mod = self.b.createModule(mod_opts);
        self.exportModule(name, mod);
        return mod;
    }

    pub fn exportModule(self: *PkgBuilder, name: []const u8, mod: *std.Build.Module) void {
        self.entry.modules.put(name, mod) catch @panic("OOM");
    }

    pub fn addLibrary(
        self: *PkgBuilder,
        lib_opts: std.Build.LibraryOptions,
    ) *std.Build.Step.Compile {
        const lib = self.b.addLibrary(lib_opts);
        self.exportArtifact(lib_opts.name, lib);
        return lib;
    }

    pub fn exportArtifact(
        self: *PkgBuilder,
        name: []const u8,
        art: *std.Build.Step.Compile,
    ) void {
        self.entry.artifacts.put(name, art) catch @panic("OOM");
    }

    pub fn addStep(
        self: *PkgBuilder,
        name: []const u8,
        description: []const u8,
    ) *std.Build.Step {
        const step_info = self.b.graph.arena.create(std.Build.Step.TopLevel) catch @panic("OOM");
        const step_name = std.fmt.allocPrint(
            self.b.graph.arena,
            "{s}:{s}",
            .{ self.name, name },
        ) catch @panic("OOM");
        step_info.* = .{
            .step = .init(.{
                .tag = .top_level,
                .name = step_name,
                .owner = self.b,
            }),
            .description = self.b.graph.dupeString(description),
        };
        self.exportStep(name, &step_info.step);
        return &step_info.step;
    }

    pub fn exportStep(self: *PkgBuilder, name: []const u8, s: *std.Build.Step) void {
        self.entry.steps.put(name, s) catch @panic("OOM");
    }

    /// Mirrors `ra8_zig_build.configureHostTestRun` without crossing package
    /// boundaries: skips execution on foreign hosts while still compiling.
    pub fn configureHostTestRun(
        self: *PkgBuilder,
        test_step: *std.Build.Step,
        tests: *std.Build.Step.Compile,
        run: *std.Build.Step.Run,
    ) void {
        _ = self;
        const resolved = tests.rootModuleTarget();
        run.skip_foreign_checks = resolved.cpu.arch != builtin.cpu.arch or
            resolved.os.tag != builtin.os.tag;
        test_step.dependOn(&tests.step);
    }
};

pub const Workspace = struct {
    b: *std.Build,
    specs: std.StringHashMap(Spec),
    cache: std.StringHashMap(*Entry),
    default_target: ?std.Build.ResolvedTarget = null,
    default_optimize: std.lang.OptimizeMode = .debug,

    pub fn init(b: *std.Build, registries: []const []const Spec) Workspace {
        var ws: Workspace = .{
            .b = b,
            .specs = std.StringHashMap(Spec).init(b.allocator),
            .cache = std.StringHashMap(*Entry).init(b.allocator),
        };
        for (registries) |reg| ws.register(reg);
        return ws;
    }

    pub fn register(self: *Workspace, specs: []const Spec) void {
        for (specs) |spec| {
            const gop = self.specs.getOrPut(spec.name) catch @panic("OOM");
            if (gop.found_existing) {
                std.debug.panic("workspace: duplicate package '{s}'", .{spec.name});
            }
            gop.value_ptr.* = spec;
        }
    }

    pub fn dependency(self: *Workspace, name: []const u8, opts: Options) Package {
        const spec = self.specs.get(name) orelse std.debug.panic(
            "workspace: unknown package '{s}'",
            .{name},
        );
        const target = opts.target orelse self.default_target orelse self.b.graph.host;
        const optimize = opts.optimize orelse self.default_optimize;
        const key = buildCacheKey(self.b.allocator, name, target, optimize, opts);

        if (self.cache.get(key)) |entry| {
            return .{ .ws = self, .name = spec.name, .root = spec.root, .entry = entry };
        }

        const entry = self.b.allocator.create(Entry) catch @panic("OOM");
        entry.* = Entry.init(self.b.allocator);
        self.cache.put(key, entry) catch @panic("OOM");

        var pb: PkgBuilder = .{
            .ws = self,
            .b = self.b,
            .name = spec.name,
            .root = spec.root,
            .target = target,
            .optimize = optimize,
            .opts = opts,
            .entry = entry,
        };
        spec.build_fn(&pb);

        return .{ .ws = self, .name = spec.name, .root = spec.root, .entry = entry };
    }
};

fn joinPath(allocator: std.mem.Allocator, root: []const u8, rel: []const u8) []const u8 {
    var trimmed = rel;
    while (std.mem.startsWith(u8, trimmed, "./")) {
        trimmed = trimmed[2..];
    }
    if (trimmed.len == 0 or std.mem.eql(u8, trimmed, ".")) {
        return root;
    }
    return std.fmt.allocPrint(allocator, "{s}/{s}", .{ root, trimmed }) catch @panic("OOM");
}

fn buildCacheKey(
    allocator: std.mem.Allocator,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    opts: Options,
) []const u8 {
    var aw: std.Io.Writer.Allocating = .init(allocator);
    const w = &aw.writer;
    const res = target.result;
    w.print("{s}|{s}-{s}-{s}|{s}|{s}|", .{
        name,
        @tagName(res.cpu.arch),
        @tagName(res.os.tag),
        @tagName(res.abi),
        res.cpu.model.name,
        @tagName(optimize),
    }) catch @panic("OOM");
    for (res.cpu.features.ints) |word| {
        w.print("{x}:", .{word}) catch @panic("OOM");
    }
    const info = @typeInfo(Options).@"struct";
    inline for (info.field_names, info.field_types) |field_name, field_type| {
        if (comptime std.mem.eql(u8, field_name, "target") or
            std.mem.eql(u8, field_name, "optimize")) continue;
        if (@field(opts, field_name)) |val| {
            w.print("|{s}=", .{field_name}) catch @panic("OOM");
            const Child = @typeInfo(field_type).optional.child;
            if (Child == bool) {
                w.print("{}", .{val}) catch @panic("OOM");
            } else if (Child == []const u8) {
                w.print("{d}:{s}", .{ val.len, val }) catch @panic("OOM");
            } else {
                w.print("{d}", .{val}) catch @panic("OOM");
            }
        }
    }
    return aw.toOwnedSlice() catch @panic("OOM");
}
