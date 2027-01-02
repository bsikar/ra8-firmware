//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Strongly-typed `<app>/verify.zon` schema (RFC 0002 Rev 2 §2.2).
//!
//! Monotonicity invariant: `.shared` (EIL == HIL contract) and `.eil` (additive
//! emulator-only extensions) have strictly disjoint field sets enforced at
//! compile time, making it structurally unrepresentable for `.eil` to weaken
//! or override any `.shared` assertion.

const std = @import("std");

pub const schema_version_current: u32 = 1;

pub const VerifyMode = enum {
    uart_scrape,
    alive,
    jlink_memprobe,
    rtt_scrape,
    eth_tcp,
    c6_camera_livestream,
};

pub const EthProto = enum {
    tcp,
    udp,
};

pub const SdFsType = enum {
    fat16,
    fat32,
    exfat,
};

pub const SdRecipe = enum {
    import_reader_epub,
    font_otf,
};

pub const BlankSdSpec = struct {
    size_mib: u32 = 64,
    fs: SdFsType = .fat32,
};

pub const PrepopulatedSdSpec = struct {
    recipe: SdRecipe,
};

pub const SdCardFixture = union(enum) {
    none,
    blank: BlankSdSpec,
    prepopulated: PrepopulatedSdSpec,
};

pub const TouchTap = struct {
    x: u16,
    y: u16,
};

pub const TouchScript = union(enum) {
    none,
    sw1_down,
    tap: TouchTap,
    sequence: []const TouchTap,
};

pub const MemprobeSpec = struct {
    symbol: []const u8,
    min_advance: u64 = 1,
    probe_seconds: u32 = 3,
    boot_s: ?u32 = null,
    failure_symbol: ?[]const u8 = null,
    max_failure: u64 = 0,
    heartbeat_only: bool = false,
};

pub const RttSpec = struct {
    buf_symbol: []const u8,
    buf_bytes: u32 = 128,
};

pub const EthTcpSpec = struct {
    board_ip: []const u8,
    port: u16,
    proto: EthProto = .tcp,
    payload_bytes: u32 = 256,
    boot_timeout_s: u32 = 25,
    probe_timeout_s: u32 = 15,
};

pub const CameraLivestreamSpec = struct {
    frame_width: u32,
    frame_height: u32,
};

pub const FixturesSpec = struct {
    sd_card: SdCardFixture = .none,
    click_board: bool = false,
    usb_loop: bool = false,
    ethernet: bool = false,
    touch_script: TouchScript = .none,
    sw4_profile: ?[]const u8 = null,
};

/// 1. SHARED CONTRACT (EIL == HIL — executed identically by star-hil and ra8_eil).
pub const SharedContract = struct {
    lanes: []const []const u8,
    mode: VerifyMode,
    expect: ?[]const u8 = null,
    expect_short_ok: bool = false,
    expect_negative: []const []const u8 = &.{},
    hil_timeout_s: u32 = 30,
    boot_dwell_s: ?u32 = null,
    post_power_cycle_halt: bool = false,
    provision_wifi: bool = false,
    self_build: bool = false,
    memprobe: ?MemprobeSpec = null,
    rtt: ?RttSpec = null,
    eth_tcp: ?EthTcpSpec = null,
    camera_livestream: ?CameraLivestreamSpec = null,
    elf_rel: ?[]const u8 = null,
    cpu1_elf_rel: ?[]const u8 = null,
    fixtures: FixturesSpec = .{},
};

pub const DeviceOverride = enum {
    ek_ra8d2,
    fpb_ra8e1,
    fpb_ra4t1,
    ra8p1,

    pub fn toBoardName(self: DeviceOverride) []const u8 {
        return switch (self) {
            .ek_ra8d2 => "ek-ra8d2",
            .fpb_ra8e1 => "fpb-ra8e1",
            .fpb_ra4t1 => "fpb-ra4t1",
            .ra8p1 => "ra8p1",
        };
    }

    pub fn fromBoardOrPart(raw: []const u8) ?DeviceOverride {
        if (std.mem.eql(u8, raw, "ek-ra8d2") or std.mem.eql(u8, raw, "ek_ra8d2") or std.mem.eql(u8, raw, "ra8d2")) return .ek_ra8d2;
        if (std.mem.eql(u8, raw, "fpb-ra8e1") or std.mem.eql(u8, raw, "fpb_ra8e1") or std.mem.eql(u8, raw, "ra8e1")) return .fpb_ra8e1;
        if (std.mem.eql(u8, raw, "fpb-ra4t1") or std.mem.eql(u8, raw, "fpb_ra4t1") or std.mem.eql(u8, raw, "ra4t1")) return .fpb_ra4t1;
        if (std.mem.eql(u8, raw, "ra8p1") or std.mem.eql(u8, raw, "ek-ra8p1") or std.mem.eql(u8, raw, "ek_ra8p1")) return .ra8p1;
        return null;
    }
};

pub const CountRange = struct {
    min: u64,
    max: u64,
};

pub const CountRule = union(enum) {
    exact: u64,
    max: u64,
    min: u64,
    range: CountRange,
};

pub const BudgetsSpec = struct {
    max_virtual_ms: u64 = 5000,
    max_instructions: u64 = 40_000_000,
    max_dwt_cycles: ?u64 = null,
    max_irq_latency_cycles: ?u64 = null,
    max_msp_used_bytes: ?u64 = null,
};

pub const HardwareTruthSpec = struct {
    mpu_violations: CountRule = .{ .exact = 0 },
    sau_secure_faults: CountRule = .{ .exact = 0 },
    bus_faults: CountRule = .{ .exact = 0 },
    ecc_single_bit: CountRule = .{ .exact = 0 },
    ecc_double_bit: CountRule = .{ .exact = 0 },
    poeg_trips: CountRule = .{ .exact = 0 },
    wdt_underflows: CountRule = .{ .exact = 0 },
    iwdt_underflows: CountRule = .{ .exact = 0 },
    mipi_phy_errors: CountRule = .{ .exact = 0 },
    allow_bkpt: bool = false,
    allow_unmapped_access: bool = false,
};

pub const DisplaySpec = struct {
    settle_window_ns: u64 = 0,
    width: ?u32 = null,
    height: ?u32 = null,
    min_unique_colors: ?u32 = null,
    golden_crc32: ?u32 = null,
    golden_file: ?[]const u8 = null,
};

pub const CoverageSpec = struct {
    min_edges: u64 = 0,
    required_symbols: []const []const u8 = &.{},
};

pub const CheckpointTrigger = union(enum) {
    uart_contains: []const u8,
    at_virtual_ms: u64,
    at_symbol: []const u8,
};

pub const I2cNackSpec = struct {
    bus: u8,
    addr: u8,
    n: u32,
};

pub const I2cBusLowSpec = struct {
    bus: u8,
    duration_ms: u32,
};

pub const SpiGarbageSpec = struct {
    bus: u8,
    byte: u8,
};

pub const FaultActionKind = union(enum) {
    unplug: []const u8,
    plug: []const u8,
    i2c_nack_every: I2cNackSpec,
    i2c_bus_low: I2cBusLowSpec,
    spi_garbage: SpiGarbageSpec,
    uart_stuck: u8,
    power_cut_sd: u8,
};

pub const FaultAction = struct {
    at_offset_ms: u64 = 0,
    kind: FaultActionKind,
};

pub const FaultExpect = struct {
    uart_contains: ?[]const u8 = null,
    no_crash: bool = true,
    max_virtual_ms: u64 = 5000,
};

pub const FaultScenario = struct {
    name: []const u8,
    checkpoint: CheckpointTrigger,
    actions: []const FaultAction = &.{},
    expect: FaultExpect = .{},
};

/// 2. EIL-ONLY EXTENSIONS (Strictly Additive — NEVER overrides `.shared`).
pub const EilExtensions = struct {
    enabled: bool = true,
    skip_reason: ?[]const u8 = null,
    device_override: ?DeviceOverride = null,
    bus_errors: bool = true,
    idle_skip: bool = true,
    budgets: BudgetsSpec = .{},
    hardware_truth: HardwareTruthSpec = .{},
    display: ?DisplaySpec = null,
    coverage: ?CoverageSpec = null,
    fault_scenarios: []const FaultScenario = &.{},
};

pub const ExcludeSpec = struct {
    reason: []const u8,
    ticket: []const u8,
};

pub const VerifyManifest = struct {
    schema_version: u32,
    exclude: ?ExcludeSpec = null,
    shared: SharedContract,
    eil: EilExtensions = .{},
};

// Compile-time monotonicity proof: EilExtensions must never redeclare any
// field name belonging to SharedContract.
comptime {
    const shared_names = @typeInfo(SharedContract).@"struct".field_names;
    const eil_names = @typeInfo(EilExtensions).@"struct".field_names;
    for (shared_names) |sf| {
        for (eil_names) |ef| {
            if (std.mem.eql(u8, sf, ef)) {
                @compileError("Monotonicity violation: EilExtensions must not shadow SharedContract." ++ sf);
            }
        }
    }
}

pub fn parseVerifyZon(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    source: [:0]const u8,
    diagnostics: *std.zon.parse.Diagnostics,
) error{ OutOfMemory, ParseZon }!VerifyManifest {
    return std.zon.parse.fromSlice(VerifyManifest, .{
        .gpa = gpa,
        .arena = arena,
        .source = source,
        .diagnostics = diagnostics,
        .ignore_unknown_fields = false,
    });
}

pub fn serializeVerifyZon(alloc: std.mem.Allocator, manifest: VerifyManifest) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    @setEvalBranchQuota(20_000);
    try std.zon.stringify.serialize(manifest, .{
        .whitespace = true,
        .emit_default_optional_fields = false,
    }, &aw.writer);
    try aw.writer.writeByte('\n');
    return aw.toOwnedSlice();
}

pub fn isValidTicketId(ticket: []const u8) bool {
    const prefixes = [_][]const u8{ "RA8FW-", "RA8EMU-", "RA8CI-", "RA8HW-" };
    for (prefixes) |pfx| {
        if (std.mem.startsWith(u8, ticket, pfx)) {
            const digits = ticket[pfx.len..];
            if (digits.len == 0) return false;
            for (digits) |c| {
                if (!std.ascii.isDigit(c)) return false;
            }
            return true;
        }
    }
    return false;
}
