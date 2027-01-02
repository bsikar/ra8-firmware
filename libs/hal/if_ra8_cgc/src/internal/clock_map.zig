//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The RA8 module-to-clock table, and nothing else.
//!
//! This unit includes no register header and reads no hardware, so the whole
//! mapping is a pure function of its arguments and every row can be driven on
//! the host without a fake peripheral block. The ops in `clock_ops.zig`
//! all funnel through `resolve`, so a row proven here is the row they use.
//!
//! Supports RA8D2/RA8P1 (including NPUCLK and DMAC0/DTC0 + DMAC1/DTC1) as well
//! as device-specific tables for RA8E1 and RA4T1 via `resolveForDevice`.

const std = @import("std");

/// Supported Renesas RA family variants for device-specific resolution.
pub const Device = enum(u8) {
    ra8d2 = 0,
    ra8p1 = 1,
    ra8e1 = 2,
    ra4t1 = 3,
};

/// `ra8_clock_id`, the clock-tree domains queryable at runtime.
pub const Domain = enum(u8) {
    cpuclk0 = 0,
    cpuclk1 = 1,
    iclk = 2,
    pclka = 3,
    pclkb = 4,
    pclkc = 5,
    pclkd = 6,
    pclke = 7,
    fclk = 8,
    mriclk = 9,
    npuclk = 10,
};

/// `Ra8Mstp`, a packed `(register << 8) | bit` module-stop identifier.
/// The host test suite verifies parity against `libs/hal/ra8_hal/src/regs`
/// MSTP definitions.
pub const Mstp = struct {
    pub const Reg = enum(u16) { a = 0, b = 1, c = 2, d = 3, e = 4 };

    fn id(reg: Reg, bit: u8) u16 {
        return (@as(u16, @backingInt(reg)) << 8) | bit;
    }

    pub const sram0: u16 = id(.a, 0);
    pub const npu: u16 = id(.a, 16);
    pub const dmac0_dtc0: u16 = id(.a, 22);
    pub const dmac1_dtc1: u16 = id(.a, 23);
    pub const etherc0: u16 = id(.b, 15);
    pub const sci0: u16 = id(.b, 31);
    pub const sci9: u16 = id(.b, 22);
    pub const spi0: u16 = id(.b, 19);
    pub const iic0: u16 = id(.b, 9);
    pub const canfd0: u16 = id(.c, 27);
    pub const tfu: u16 = id(.c, 20);
    pub const sdhi0: u16 = id(.c, 12);
    pub const glcdc: u16 = id(.c, 4);
    pub const ceu: u16 = id(.c, 16);
    pub const eswm: u16 = id(.c, 30);
    pub const rsip: u16 = id(.c, 31);
    pub const adc12_0: u16 = id(.d, 16);
    pub const dac12_0: u16 = id(.d, 20);
    pub const adc16h: u16 = id(.d, 21);
};

/// `fw_clock_module_kind`. The count is the table's length, so a kind added
/// to the port without a row here fails to compile rather than resolving to
/// whatever follows the array.
pub const Kind = enum(u8) {
    none = 0,
    core = 1,
    uart = 2,
    spi = 3,
    i2c = 4,
    can = 5,
    timer = 6,
    pwm = 7,
    adc = 8,
    dac = 9,
    dma = 10,
    display = 11,
    camera = 12,
    usb = 13,
    ethernet = 14,
    sdhost = 15,
    crypto = 16,
    rtc = 17,
    watchdog = 18,
    memory = 19,
};

/// Device-specific blocks outside the flat `fw_clock_module_kind` enum.
pub const Special = enum(u8) {
    npu = 0,
    cpu1 = 1,
    tfu = 2,
};

const kind_count: u8 = 20;

/// What this adapter knows about one module instance. Both fields are absent
/// for a kind it carries no row for, which `resolve` reports as `NotFound`
/// rather than handing back a row of nothing.
pub const Row = struct {
    domain: ?Domain = null,
    gate: ?u16 = null,
};

pub const Fault = error{
    /// Kind outside the enumeration.
    BadKind,
    /// No row for that kind and index.
    NotFound,
};

/// One row of the per-kind table.
///
/// `gate_base` is instance zero's module-stop id and `gate_step` gives the
/// per-instance bit delta within one MSTPCRx word (`-1` for descending runs
/// like SCI0..9 / IIC0..2 / SPI0..1 / CANFD0..1 / SDHI0..1 / DAC12, `+1` for
/// ascending runs like DMAC0/DTC0 MSTPA22 -> DMAC1/DTC1 MSTPA23).
const KindRow = struct {
    domain: ?Domain = null,
    gate_base: ?u16 = null,
    gate_step: i8 = -1,
    instances: u8 = 0,
};

/// Instance counts, named so the table reads as hardware rather than as a
/// column of integers.
const Instances = struct {
    pub const one: u8 = 1;
    pub const two: u8 = 2;
    pub const three: u8 = 3;
    pub const five: u8 = 5;
    pub const sci: u8 = 10;
};

pub const kinds = blk: {
    var table: [kind_count]KindRow = @splat(.{});
    table[@backingInt(Kind.core)] = .{ .domain = .cpuclk0, .instances = Instances.one };
    table[@backingInt(Kind.uart)] = .{ .domain = .pclka, .gate_base = Mstp.sci0, .instances = Instances.sci };
    table[@backingInt(Kind.spi)] = .{ .domain = .pclka, .gate_base = Mstp.spi0, .instances = Instances.two };
    table[@backingInt(Kind.i2c)] = .{ .domain = .pclka, .gate_base = Mstp.iic0, .instances = Instances.three };
    table[@backingInt(Kind.can)] = .{ .domain = .pclka, .gate_base = Mstp.canfd0, .instances = Instances.two };
    table[@backingInt(Kind.adc)] = .{ .gate_base = Mstp.adc16h, .instances = Instances.one };
    table[@backingInt(Kind.dac)] = .{ .gate_base = Mstp.dac12_0, .instances = Instances.two };
    table[@backingInt(Kind.dma)] = .{ .domain = .iclk, .gate_base = Mstp.dmac0_dtc0, .gate_step = 1, .instances = Instances.two };
    table[@backingInt(Kind.display)] = .{ .gate_base = Mstp.glcdc, .instances = Instances.one };
    table[@backingInt(Kind.camera)] = .{ .domain = .pclkd, .gate_base = Mstp.ceu, .instances = Instances.one };
    table[@backingInt(Kind.ethernet)] = .{ .gate_base = Mstp.eswm, .instances = Instances.one };
    table[@backingInt(Kind.sdhost)] = .{ .domain = .pclka, .gate_base = Mstp.sdhi0, .instances = Instances.two };
    table[@backingInt(Kind.crypto)] = .{ .gate_base = Mstp.rsip, .instances = Instances.one };
    table[@backingInt(Kind.memory)] = .{ .domain = .fclk, .instances = Instances.one };
    break :blk table;
};

pub const kinds_ra8e1 = blk: {
    var table: [kind_count]KindRow = @splat(.{});
    table[@backingInt(Kind.core)] = .{ .domain = .iclk, .instances = Instances.one };
    table[@backingInt(Kind.uart)] = .{ .domain = .pclka, .gate_base = Mstp.sci0, .instances = Instances.five };
    table[@backingInt(Kind.spi)] = .{ .domain = .pclka, .gate_base = Mstp.spi0, .instances = Instances.two };
    table[@backingInt(Kind.i2c)] = .{ .domain = .pclka, .gate_base = Mstp.iic0, .instances = Instances.two };
    table[@backingInt(Kind.can)] = .{ .domain = .pclka, .gate_base = Mstp.canfd0, .instances = Instances.one };
    table[@backingInt(Kind.adc)] = .{ .domain = .pclkc, .gate_base = Mstp.adc12_0, .instances = Instances.two };
    table[@backingInt(Kind.dac)] = .{ .domain = .pclkb, .gate_base = Mstp.dac12_0, .instances = Instances.one };
    table[@backingInt(Kind.dma)] = .{ .domain = .iclk, .gate_base = Mstp.dmac0_dtc0, .gate_step = 1, .instances = Instances.one };
    table[@backingInt(Kind.camera)] = .{ .domain = .pclkd, .gate_base = Mstp.ceu, .instances = Instances.one };
    table[@backingInt(Kind.ethernet)] = .{ .domain = .pclka, .gate_base = Mstp.etherc0, .instances = Instances.one };
    table[@backingInt(Kind.crypto)] = .{ .gate_base = Mstp.rsip, .instances = Instances.one };
    table[@backingInt(Kind.memory)] = .{ .domain = .fclk, .instances = Instances.one };
    break :blk table;
};

pub const kinds_ra4t1 = blk: {
    var table: [kind_count]KindRow = @splat(.{});
    table[@backingInt(Kind.core)] = .{ .domain = .iclk, .instances = Instances.one };
    table[@backingInt(Kind.spi)] = .{ .domain = .pclka, .gate_base = Mstp.spi0, .instances = Instances.one };
    table[@backingInt(Kind.i2c)] = .{ .domain = .pclka, .gate_base = Mstp.iic0, .instances = Instances.one };
    table[@backingInt(Kind.can)] = .{ .domain = .pclka, .gate_base = Mstp.canfd0, .instances = Instances.one };
    table[@backingInt(Kind.adc)] = .{ .domain = .pclkc, .gate_base = Mstp.adc12_0, .instances = Instances.one };
    table[@backingInt(Kind.dac)] = .{ .domain = .pclkb, .gate_base = Mstp.dac12_0, .instances = Instances.one };
    table[@backingInt(Kind.dma)] = .{ .domain = .iclk, .gate_base = Mstp.dmac0_dtc0, .gate_step = 1, .instances = Instances.one };
    table[@backingInt(Kind.memory)] = .{ .domain = .fclk, .instances = Instances.one };
    break :blk table;
};

fn resolveTable(table: *const [kind_count]KindRow, kind_raw: u8, index: u8) Fault!Row {
    if (kind_raw >= kind_count) return error.BadKind;

    const row = table[kind_raw];
    if (index >= row.instances) return error.NotFound;

    const gate: ?u16 = if (row.gate_base) |base| blk: {
        const delta: i32 = @as(i32, row.gate_step) * @as(i32, index);
        break :blk @intCast(@as(i32, base) + delta);
    } else null;

    return .{
        .domain = row.domain,
        .gate = gate,
    };
}

/// Resolve a neutral module onto its default RA8D2/RA8P1 domain and module-stop bit.
pub fn resolve(kind_raw: u8, index: u8) Fault!Row {
    return resolveTable(&kinds, kind_raw, index);
}

/// Resolve a neutral module onto its device-specific domain and module-stop bit.
pub fn resolveForDevice(device: Device, kind_raw: u8, index: u8) Fault!Row {
    if (kind_raw >= kind_count) return error.BadKind;
    return switch (device) {
        .ra8d2, .ra8p1 => resolveTable(&kinds, kind_raw, index),
        .ra8e1 => resolveTable(&kinds_ra8e1, kind_raw, index),
        .ra4t1 => {
            // RA4T1 exposes non-contiguous SCI0 (MSTPB31) and SCI9 (MSTPB22).
            if (kind_raw == @backingInt(Kind.uart)) {
                return switch (index) {
                    0 => .{ .domain = .pclka, .gate = Mstp.sci0 },
                    1 => .{ .domain = .pclka, .gate = Mstp.sci9 },
                    else => error.NotFound,
                };
            }
            return resolveTable(&kinds_ra4t1, kind_raw, index);
        },
    };
}

/// Resolve device-specific blocks (RA8P1 NPU/NPUCLK, dual-core CPU1, RA4T1 TFU).
pub fn resolveSpecial(device: Device, special: Special) ?Row {
    return switch (special) {
        .npu => if (device == .ra8p1) .{ .domain = .npuclk, .gate = Mstp.npu } else null,
        .cpu1 => if (device == .ra8d2 or device == .ra8p1) .{ .domain = .cpuclk1, .gate = null } else null,
        .tfu => if (device == .ra4t1) .{ .domain = .iclk, .gate = Mstp.tfu } else null,
    };
}

const map = @This();

/// Module kinds this adapter is expected to resolve at index zero.
const resolvable = [_]Kind{
    .core, .uart,    .spi,    .i2c,      .can,    .adc,    .dac,
    .dma,  .display, .camera, .ethernet, .sdhost, .crypto, .memory,
};

/// Module kinds this adapter deliberately carries no row for.
const absent = [_]Kind{ .none, .timer, .pwm, .usb, .rtc, .watchdog };

test "every row this adapter claims resolves at index 0" {
    for (resolvable) |kind| {
        const row = try map.resolve(@backingInt(kind), 0);
        try std.testing.expect(row.domain != null or row.gate != null);
    }
}

test "kinds with no row report not_found" {
    for (absent) |kind| {
        try std.testing.expectError(error.NotFound, map.resolve(@backingInt(kind), 0));
    }
}

test "uart 0..9 walk SCI0 down to SCI9" {
    for (0..10) |i| {
        const row = try map.resolve(@backingInt(Kind.uart), @intCast(i));
        try std.testing.expectEqual(Mstp.sci0 - @as(u16, @intCast(i)), row.gate.?);
        try std.testing.expectEqual(map.Domain.pclka, row.domain.?);
    }
}

test "the multi-instance runs descend within one MSTPCRx word" {
    const i2c2 = try map.resolve(@backingInt(Kind.i2c), 2);
    try std.testing.expectEqual(Mstp.iic0 - 2, i2c2.gate.?);

    const spi1 = try map.resolve(@backingInt(Kind.spi), 1);
    try std.testing.expectEqual(Mstp.spi0 - 1, spi1.gate.?);

    const can1 = try map.resolve(@backingInt(Kind.can), 1);
    try std.testing.expectEqual(Mstp.canfd0 - 1, can1.gate.?);

    const sd1 = try map.resolve(@backingInt(Kind.sdhost), 1);
    try std.testing.expectEqual(Mstp.sdhi0 - 1, sd1.gate.?);

    const dac1 = try map.resolve(@backingInt(Kind.dac), 1);
    try std.testing.expectEqual(Mstp.dac12_0 - 1, dac1.gate.?);
}

test "dma resolves DMAC0/DTC0 (MSTPA22) and DMAC1/DTC1 (MSTPA23) on ICLK" {
    const d0 = try map.resolve(@backingInt(Kind.dma), 0);
    try std.testing.expectEqual(map.Domain.iclk, d0.domain.?);
    try std.testing.expectEqual(Mstp.dmac0_dtc0, d0.gate.?);

    const d1 = try map.resolve(@backingInt(Kind.dma), 1);
    try std.testing.expectEqual(map.Domain.iclk, d1.domain.?);
    try std.testing.expectEqual(Mstp.dmac1_dtc1, d1.gate.?);

    try std.testing.expectError(error.NotFound, map.resolve(@backingInt(Kind.dma), 2));
}

test "one past the last instance of a run is not_found" {
    try std.testing.expectError(error.NotFound, map.resolve(@backingInt(Kind.uart), 10));
    try std.testing.expectError(error.NotFound, map.resolve(@backingInt(Kind.i2c), 3));
    try std.testing.expectError(error.NotFound, map.resolve(@backingInt(Kind.core), 1));
}

test "a kind outside the enumeration is rejected, not clamped" {
    try std.testing.expectError(error.BadKind, map.resolve(map.kind_count, 0));
    try std.testing.expectError(error.BadKind, map.resolve(255, 0));
}

test "the core and memory rows read a rate but cannot be gated" {
    const core = try map.resolve(@backingInt(Kind.core), 0);
    try std.testing.expectEqual(map.Domain.cpuclk0, core.domain.?);
    try std.testing.expect(core.gate == null);

    const memory = try map.resolve(@backingInt(Kind.memory), 0);
    try std.testing.expectEqual(map.Domain.fclk, memory.domain.?);
    try std.testing.expect(memory.gate == null);
}

test "gate-only rows carry no feed domain" {
    const gate_only = [_]Kind{ .adc, .dac, .display, .ethernet, .crypto };
    for (gate_only) |kind| {
        const row = try map.resolve(@backingInt(kind), 0);
        try std.testing.expect(row.domain == null);
        try std.testing.expect(row.gate != null);
    }
}

test "the camera row is the only PCLKD row" {
    const camera = try map.resolve(@backingInt(Kind.camera), 0);
    try std.testing.expectEqual(map.Domain.pclkd, camera.domain.?);
    try std.testing.expectEqual(Mstp.ceu, camera.gate.?);
}

test "RA8P1 NPUCLK and RA8E1/RA4T1 device maps resolve exact domains and MSTP bits" {
    const npu = map.resolveSpecial(.ra8p1, .npu).?;
    try std.testing.expectEqual(map.Domain.npuclk, npu.domain.?);
    try std.testing.expectEqual(Mstp.npu, npu.gate.?);
    try std.testing.expectEqual(@as(?map.Row, null), map.resolveSpecial(.ra8d2, .npu));
    try std.testing.expectEqual(@as(?map.Row, null), map.resolveSpecial(.ra8e1, .npu));

    const cpu1 = map.resolveSpecial(.ra8d2, .cpu1).?;
    try std.testing.expectEqual(map.Domain.cpuclk1, cpu1.domain.?);
    try std.testing.expectEqual(@as(?map.Row, null), map.resolveSpecial(.ra8e1, .cpu1));

    const tfu = map.resolveSpecial(.ra4t1, .tfu).?;
    try std.testing.expectEqual(map.Domain.iclk, tfu.domain.?);
    try std.testing.expectEqual(Mstp.tfu, tfu.gate.?);

    // RA8E1: ETHERC0 on MSTPB15, ADC12 on MSTPD16..15, single-core DMAC0 only
    const e1_eth = try map.resolveForDevice(.ra8e1, @backingInt(Kind.ethernet), 0);
    try std.testing.expectEqual(map.Domain.pclka, e1_eth.domain.?);
    try std.testing.expectEqual(Mstp.etherc0, e1_eth.gate.?);
    const e1_adc1 = try map.resolveForDevice(.ra8e1, @backingInt(Kind.adc), 1);
    try std.testing.expectEqual(map.Domain.pclkc, e1_adc1.domain.?);
    try std.testing.expectEqual(Mstp.adc12_0 - 1, e1_adc1.gate.?);
    try std.testing.expectError(error.NotFound, map.resolveForDevice(.ra8e1, @backingInt(Kind.dma), 1));
    try std.testing.expectError(error.NotFound, map.resolveForDevice(.ra8e1, @backingInt(Kind.display), 0));

    // RA4T1: SCI0/SCI9, ADC12_0, no Ethernet/camera/display
    const t1_u0 = try map.resolveForDevice(.ra4t1, @backingInt(Kind.uart), 0);
    try std.testing.expectEqual(Mstp.sci0, t1_u0.gate.?);
    const t1_u1 = try map.resolveForDevice(.ra4t1, @backingInt(Kind.uart), 1);
    try std.testing.expectEqual(Mstp.sci9, t1_u1.gate.?);
    try std.testing.expectError(error.NotFound, map.resolveForDevice(.ra4t1, @backingInt(Kind.uart), 2));
    try std.testing.expectError(error.NotFound, map.resolveForDevice(.ra4t1, @backingInt(Kind.ethernet), 0));
    try std.testing.expectError(error.NotFound, map.resolveForDevice(.ra4t1, @backingInt(Kind.dma), 1));
}

test "the table length is the port's kind count" {
    try std.testing.expectEqual(map.kind_count, map.kinds.len);
    try std.testing.expectEqual(map.kind_count, @backingInt(Kind.memory) + 1);
}
