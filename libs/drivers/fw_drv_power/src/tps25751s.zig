//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TI TPS25751S USB-C PD 3.x controller I2C driver (7-bit address `0x20` for
//! Port A, `0x21` for Port B; length-prefixed TI host interface registers).
//! Decodes negotiated 5V/9V/12V/15V/20V contracts, source/sink role,
//! `desktop_amp_capable` gating (`>= 20 W` active sink PD contract with zero
//! faults), overcurrent/OVP/wet-port faults, contract transitions, sink PDO
//! negotiation state machine, and a 4CC `I2Cr`/`I2Cw` proxy `I2cBus` for
//! devices on the private `I2C_PD_LOCAL` bus (e.g. `BQ25798` at `0x6B`).

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_addr_port_a: u7 = 0x20;
pub const default_addr_port_b: u7 = 0x21;

/// Minimum negotiated USB-PD sink power required to unlock Desktop Amp mode.
pub const desktop_amp_min_power_mw: u32 = 20_000;
/// Maximum SPR Fixed PDO voltage supported by the 2S BQ25798 front end.
pub const max_safe_sink_voltage_mv: u16 = 20_500;

/// TI TPS25751S Host Interface register addresses (SLVUCR8).
pub const reg = struct {
    pub const mode: u8 = 0x03;
    pub const cmd1: u8 = 0x08;
    pub const data1: u8 = 0x09;
    pub const int_event1: u8 = 0x14;
    pub const int_clear1: u8 = 0x18;
    pub const status: u8 = 0x1A;
    pub const active_contract_pdo: u8 = 0x34;
    pub const active_contract_rdo: u8 = 0x35;
    pub const power_status: u8 = 0x3F;
    pub const liquid_detection: u8 = 0x98;
};

/// Bit positions in `INT_EVENT1` (byte-addressed little-endian 11-byte bitfield).
pub const int_event = struct {
    pub const plug_event_byte: usize = 0;
    pub const plug_event_mask: u8 = 1 << 3;
    pub const new_contract_consumer_byte: usize = 1;
    pub const new_contract_consumer_mask: u8 = 1 << 4;
    pub const new_contract_provider_byte: usize = 1;
    pub const new_contract_provider_mask: u8 = 1 << 5;
    pub const overcurrent_byte: usize = 3;
    pub const overcurrent_mask: u8 = 1 << 3;
    pub const vbus_ovp_byte: usize = 3;
    pub const vbus_ovp_mask: u8 = 1 << 4;
    pub const liquid_detected_byte: usize = 6;
    pub const liquid_detected_mask: u8 = 1 << 0;
};

pub const Error = bus.BusError || bus.GpioError || error{
    InvalidRegisterLength,
    InvalidAddress,
};

pub const ControllerMode = enum {
    app,
    patch,
    boot,
    f211,
    unknown,

    pub fn fromBytes(b: [4]u8) ControllerMode {
        if (std.mem.eql(u8, &b, "APP ")) return .app;
        if (std.mem.eql(u8, &b, "PTCH")) return .patch;
        if (std.mem.eql(u8, &b, "BOOT")) return .boot;
        if (std.mem.eql(u8, &b, "F211")) return .f211;
        return .unknown;
    }
};

pub const PowerRole = enum {
    detached,
    sink,
    source,
};

pub const VoltageProfile = enum {
    none,
    v5,
    v9,
    v12,
    v15,
    v20,
    other,

    pub fn fromVoltageMv(mv: u16) VoltageProfile {
        if (mv == 0) return .none;
        if (mv >= 4500 and mv <= 5500) return .v5;
        if (mv >= 8500 and mv <= 9500) return .v9;
        if (mv >= 11500 and mv <= 12500) return .v12;
        if (mv >= 14500 and mv <= 15500) return .v15;
        if (mv >= 19500 and mv <= 20500) return .v20;
        return .other;
    }
};

pub const FaultStatus = struct {
    overcurrent: bool = false,
    vbus_ovp: bool = false,
    wet_port: bool = false,
    capability_mismatch: bool = false,
    not_in_app_mode: bool = false,

    pub fn any(self: FaultStatus) bool {
        return self.overcurrent or self.vbus_ovp or self.wet_port or
            self.capability_mismatch or self.not_in_app_mode;
    }
};

pub const Pdo = struct {
    raw: u32,
    voltage_mv: u16,
    max_current_ma: u16,
    is_fixed: bool,

    pub fn powerMw(self: Pdo) u32 {
        return (@as(u32, self.voltage_mv) * self.max_current_ma) / 1000;
    }

    pub fn decode(raw: u32) Pdo {
        if (raw == 0) {
            return .{ .raw = 0, .voltage_mv = 0, .max_current_ma = 0, .is_fixed = false };
        }
        const supply_type: u2 = @truncate(raw >> 30);
        if (supply_type == 0) {
            const v_50mv: u16 = @truncate((raw >> 10) & 0x3FF);
            const i_10ma: u16 = @truncate(raw & 0x3FF);
            return .{
                .raw = raw,
                .voltage_mv = v_50mv *| 50,
                .max_current_ma = i_10ma *| 10,
                .is_fixed = true,
            };
        }
        if (supply_type == 2) {
            const v_50mv: u16 = @truncate((raw >> 10) & 0x3FF);
            const i_10ma: u16 = @truncate(raw & 0x3FF);
            return .{
                .raw = raw,
                .voltage_mv = v_50mv *| 50,
                .max_current_ma = i_10ma *| 10,
                .is_fixed = false,
            };
        }
        return .{ .raw = raw, .voltage_mv = 0, .max_current_ma = 0, .is_fixed = false };
    }

    pub fn encodeFixed(voltage_mv: u16, max_current_ma: u16) u32 {
        const v_units: u32 = @min(voltage_mv / 50, 0x3FF);
        const i_units: u32 = @min(max_current_ma / 10, 0x3FF);
        return (v_units << 10) | i_units;
    }
};

pub const Rdo = struct {
    raw: u32,
    object_position: u4,
    operating_current_ma: u16,
    max_current_ma: u16,
    capability_mismatch: bool,

    pub fn decode(raw: u32) Rdo {
        const pos: u4 = @truncate((raw >> 28) & 0x0F);
        const op_10ma: u16 = @truncate((raw >> 10) & 0x3FF);
        const max_10ma: u16 = @truncate(raw & 0x3FF);
        return .{
            .raw = raw,
            .object_position = pos,
            .operating_current_ma = op_10ma *| 10,
            .max_current_ma = max_10ma *| 10,
            .capability_mismatch = (raw & (1 << 26)) != 0,
        };
    }

    pub fn encodeFixed(object_position: u4, operating_ma: u16, max_ma: u16, mismatch: bool) u32 {
        const op_u: u32 = @min(operating_ma / 10, 0x3FF);
        const max_u: u32 = @min(max_ma / 10, 0x3FF);
        return (@as(u32, object_position) << 28) |
            (if (mismatch) @as(u32, 1 << 26) else 0) |
            (op_u << 10) | max_u;
    }
};

pub const PowerStatus = struct {
    connected: bool,
    role: PowerRole,
    typec_current_ma: u16,

    pub fn decode(bytes: [2]u8) PowerStatus {
        const b0 = bytes[0];
        const connected = (b0 & 0x01) != 0;
        const is_sink = (b0 & 0x02) != 0;
        const typec_bits: u2 = @truncate((b0 >> 2) & 0x03);
        const typec_ma: u16 = switch (typec_bits) {
            0 => 500,
            1 => 1500,
            2, 3 => 3000,
        };
        return .{
            .connected = connected,
            .role = if (!connected) .detached else if (is_sink) .sink else .source,
            .typec_current_ma = if (connected) typec_ma else 0,
        };
    }
};

pub const Contract = struct {
    attached: bool = false,
    role: PowerRole = .detached,
    voltage_mv: u16 = 0,
    current_ma: u16 = 0,
    power_mw: u32 = 0,
    profile: VoltageProfile = .none,
    pd_active: bool = false,
    desktop_amp_capable: bool = false,
    faults: FaultStatus = .{},
    mode: ControllerMode = .unknown,
};

pub const ContractTransition = struct {
    previous: Contract,
    current: Contract,
    profile_changed: bool,
    role_changed: bool,
    desktop_amp_gained: bool,
    desktop_amp_lost: bool,
    fault_entered: bool,
};

pub const SinkPreference = struct {
    max_voltage_mv: u16 = 20_000,
    max_current_ma: u16 = 3000,
    min_desktop_power_mw: u32 = desktop_amp_min_power_mw,
    negotiate_timeout_ms: u32 = 1500,
    max_retries: u8 = 2,
};

pub const SelectedPdo = struct {
    object_position: u4,
    pdo: Pdo,
    request_current_ma: u16,
    power_mw: u32,
};

/// Select the highest-power safe fixed source PDO within the 2S sink envelope.
pub fn selectBestSourcePdo(source_pdos: []const Pdo, pref: SinkPreference) ?SelectedPdo {
    const v_cap = @min(pref.max_voltage_mv, max_safe_sink_voltage_mv);
    var best: ?SelectedPdo = null;

    for (source_pdos, 0..) |pdo, idx| {
        if (idx >= 7) break;
        if (!pdo.is_fixed or pdo.voltage_mv == 0 or pdo.voltage_mv > v_cap) continue;
        const req_ma = @min(pdo.max_current_ma, pref.max_current_ma);
        if (req_ma == 0) continue;
        const mw: u32 = (@as(u32, pdo.voltage_mv) * req_ma) / 1000;
        const candidate: SelectedPdo = .{
            .object_position = @intCast(idx + 1),
            .pdo = pdo,
            .request_current_ma = req_ma,
            .power_mw = mw,
        };
        if (best) |cur| {
            if (candidate.power_mw > cur.power_mw or
                (candidate.power_mw == cur.power_mw and candidate.pdo.voltage_mv > cur.pdo.voltage_mv))
            {
                best = candidate;
            }
        } else {
            best = candidate;
        }
    }
    return best;
}

pub const NegotiationState = enum {
    detached,
    negotiating,
    established,
    fallback_5v,
    fault_lockout,
};

pub const NegotiationEvent = enum {
    none,
    attached,
    contract_established,
    desktop_amp_unlocked,
    downgraded_to_5v,
    renegotiate_retry,
    fallback_5v_timeout,
    fault_locked_out,
    detached,
};

/// Sink PDO negotiation state machine managing attach, renegotiation retries
/// via 4CC `"ANeg"`, 5V fallback on timeout, and latched fault lockout until detach.
pub const SinkPdoNegotiator = struct {
    pref: SinkPreference = .{},
    state: NegotiationState = .detached,
    state_entered_ms: u64 = 0,
    retries_used: u8 = 0,
    last_contract: Contract = .{},

    pub fn init(pref: SinkPreference) SinkPdoNegotiator {
        return .{ .pref = pref };
    }

    pub fn clearFaultLockout(self: *SinkPdoNegotiator, now_ms: u64) void {
        if (self.state == .fault_lockout) {
            self.state = .negotiating;
            self.state_entered_ms = now_ms;
            self.retries_used = 0;
        }
    }

    pub fn step(self: *SinkPdoNegotiator, pd: *Tps25751s, clock: bus.Clock) Error!NegotiationEvent {
        const now = clock.nowMs();
        const ct = try pd.pollContract();
        const prev = self.last_contract;
        self.last_contract = ct;

        if (!ct.attached) {
            const was_attached = self.state != .detached;
            self.state = .detached;
            self.retries_used = 0;
            self.state_entered_ms = now;
            return if (was_attached) .detached else .none;
        }

        if (ct.faults.any()) {
            const entered = self.state != .fault_lockout;
            self.state = .fault_lockout;
            return if (entered) .fault_locked_out else .none;
        }

        if (self.state == .fault_lockout) return .none;

        if (self.state == .detached) {
            self.state = .negotiating;
            self.state_entered_ms = now;
            self.retries_used = 0;
            if (ct.role == .sink and ct.pd_active) {
                self.state = .established;
                return if (ct.desktop_amp_capable) .desktop_amp_unlocked else .contract_established;
            }
            return .attached;
        }

        if (ct.role == .sink and ct.pd_active) {
            const was_desktop = prev.desktop_amp_capable;
            const was_established = self.state == .established;
            self.state = .established;
            self.retries_used = 0;
            if (!was_desktop and ct.desktop_amp_capable) return .desktop_amp_unlocked;
            if (was_desktop and !ct.desktop_amp_capable and ct.profile == .v5) return .downgraded_to_5v;
            if (!was_established) return .contract_established;
            return .none;
        }

        if (self.state == .negotiating and (now -| self.state_entered_ms >= self.pref.negotiate_timeout_ms)) {
            if (self.retries_used < self.pref.max_retries) {
                self.retries_used += 1;
                self.state_entered_ms = now;
                try pd.sendFourCcCommand("ANeg");
                return .renegotiate_retry;
            }
            self.state = .fallback_5v;
            return .fallback_5v_timeout;
        }

        return .none;
    }
};

/// Proxy `I2cBus` adapter that tunnels I2C register reads and writes through
/// TPS25751S 4CC `I2Cr`/`I2Cw` host commands onto the private `I2C_PD_LOCAL` bus.
pub const I2cProxy = struct {
    pub const max_payload_bytes: usize = 16;

    pd: *const Tps25751s,
    clock: bus.Clock,
    poll_interval_ms: u32 = 1,
    max_poll_attempts: u16 = 50,

    pub fn interface(self: *I2cProxy) bus.I2cBus {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable: bus.I2cBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .writeRead = writeReadImpl,
    };

    fn waitCmdComplete(self: *const I2cProxy) bus.BusError!void {
        var attempt: u16 = 0;
        while (attempt < self.max_poll_attempts) : (attempt += 1) {
            var raw: [5]u8 = undefined;
            try self.pd.i2c.writeRead(self.pd.addr, &.{reg.cmd1}, &raw);
            if (raw[0] < 4) return bus.BusError.InvalidLength;
            if (std.mem.eql(u8, raw[1..5], &.{ 0, 0, 0, 0 })) return;
            if (std.mem.eql(u8, raw[1..5], "!CMD")) return bus.BusError.IoError;
            self.clock.delayMs(self.poll_interval_ms);
        }
        return bus.BusError.Timeout;
    }

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) bus.BusError!void {
        const self: *I2cProxy = @ptrCast(@alignCast(ctx));
        if (data.len == 0 or data.len > max_payload_bytes) return bus.BusError.InvalidLength;

        var data1: [3 + max_payload_bytes]u8 = undefined;
        data1[0] = addr;
        data1[1] = @intCast(data.len);
        data1[2] = 0x00;
        @memcpy(data1[3 .. 3 + data.len], data);

        self.pd.writeBlock(reg.data1, data1[0 .. 3 + data.len]) catch return bus.BusError.IoError;
        self.pd.writeBlock(reg.cmd1, "I2Cw") catch return bus.BusError.IoError;
        try self.waitCmdComplete();

        var resp: [2]u8 = undefined;
        try self.pd.i2c.writeRead(self.pd.addr, &.{reg.data1}, &resp);
        if (resp[0] < 1) return bus.BusError.InvalidLength;
        if (resp[1] != 0x00) return bus.BusError.Nack;
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) bus.BusError!void {
        return writeReadImpl(ctx, addr, &.{0x00}, buf);
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) bus.BusError!void {
        const self: *I2cProxy = @ptrCast(@alignCast(ctx));
        if (write_data.len != 1 or read_buf.len == 0 or read_buf.len > max_payload_bytes) {
            return bus.BusError.InvalidLength;
        }

        const req = [3]u8{ addr, write_data[0], @intCast(read_buf.len) };
        self.pd.writeBlock(reg.data1, &req) catch return bus.BusError.IoError;
        self.pd.writeBlock(reg.cmd1, "I2Cr") catch return bus.BusError.IoError;
        try self.waitCmdComplete();

        var resp: [2 + max_payload_bytes]u8 = undefined;
        const need = 1 + read_buf.len;
        try self.pd.i2c.writeRead(self.pd.addr, &.{reg.data1}, resp[0 .. 1 + need]);
        if (resp[0] < 1) return bus.BusError.InvalidLength;
        if (resp[1] != 0x00) return bus.BusError.Nack;
        if (resp[0] < need) return bus.BusError.InvalidLength;
        @memcpy(read_buf, resp[2 .. 2 + read_buf.len]);
    }
};

pub const Tps25751s = struct {
    i2c: bus.I2cBus,
    addr: u7 = default_addr_port_a,
    wet_port_fault_n: ?bus.GpioPin = null,
    pd_pwr_good: ?bus.GpioPin = null,
    last_contract: Contract = .{},

    pub fn init(
        i2c: bus.I2cBus,
        addr: u7,
        wet_port_fault_n: ?bus.GpioPin,
        pd_pwr_good: ?bus.GpioPin,
    ) Error!Tps25751s {
        if (addr < 0x20 or addr > 0x23) return Error.InvalidAddress;
        return .{
            .i2c = i2c,
            .addr = addr,
            .wet_port_fault_n = wet_port_fault_n,
            .pd_pwr_good = pd_pwr_good,
        };
    }

    /// Create an `I2cProxy` exposing TPS25751S `I2Cr`/`I2Cw` 4CC commands as a
    /// standard `bus.I2cBus` for private `I2C_PD_LOCAL` targets such as `BQ25798`.
    pub fn i2cProxy(self: *const Tps25751s, clock: bus.Clock) I2cProxy {
        return .{
            .pd = self,
            .clock = clock,
        };
    }

    /// Issue a 4-character host command (e.g. `"ANeg"`, `"HRST"`, `"SWSk"`) to `CMD1`.
    pub fn sendFourCcCommand(self: Tps25751s, cmd: *const [4]u8) Error!void {
        try self.writeBlock(reg.cmd1, cmd);
    }

    fn readBlock(self: Tps25751s, reg_addr: u8, comptime expected_len: usize) Error![expected_len]u8 {
        var raw: [expected_len + 1]u8 = undefined;
        try self.i2c.writeRead(self.addr, &.{reg_addr}, &raw);
        if (raw[0] < expected_len) return Error.InvalidRegisterLength;
        return raw[1 .. expected_len + 1].*;
    }

    fn writeBlock(self: Tps25751s, reg_addr: u8, payload: []const u8) Error!void {
        if (payload.len > 64) return Error.InvalidRegisterLength;
        var buf: [66]u8 = undefined;
        buf[0] = reg_addr;
        buf[1] = @intCast(payload.len);
        @memcpy(buf[2 .. 2 + payload.len], payload);
        try self.i2c.write(self.addr, buf[0 .. 2 + payload.len]);
    }

    pub fn readMode(self: Tps25751s) Error!ControllerMode {
        const bytes = try self.readBlock(reg.mode, 4);
        return ControllerMode.fromBytes(bytes);
    }

    pub fn readPowerStatus(self: Tps25751s) Error!PowerStatus {
        const bytes = try self.readBlock(reg.power_status, 2);
        return PowerStatus.decode(bytes);
    }

    pub fn readActivePdo(self: Tps25751s) Error!Pdo {
        const bytes = try self.readBlock(reg.active_contract_pdo, 6);
        const raw = std.mem.readInt(u32, bytes[0..4], .little);
        return Pdo.decode(raw);
    }

    pub fn readActiveRdo(self: Tps25751s) Error!Rdo {
        const bytes = try self.readBlock(reg.active_contract_rdo, 6);
        const raw = std.mem.readInt(u32, bytes[0..4], .little);
        return Rdo.decode(raw);
    }

    pub fn readLiquidDetected(self: Tps25751s) Error!bool {
        if (self.wet_port_fault_n) |pin| {
            if (try pin.isLow()) return true;
        }
        const bytes = try self.readBlock(reg.liquid_detection, 2);
        return (bytes[0] & 0x01) != 0;
    }

    pub fn readInterruptEvents(self: Tps25751s) Error![11]u8 {
        return self.readBlock(reg.int_event1, 11);
    }

    pub fn clearInterrupts(self: Tps25751s, mask: [11]u8) Error!void {
        try self.writeBlock(reg.int_clear1, &mask);
    }

    pub fn pollContract(self: *Tps25751s) Error!Contract {
        const mode = try self.readMode();
        const ps = try self.readPowerStatus();
        const pdo = try self.readActivePdo();
        const rdo = try self.readActiveRdo();
        const events = try self.readInterruptEvents();
        const wet_reg_or_pin = try self.readLiquidDetected();

        const faults: FaultStatus = .{
            .overcurrent = (events[int_event.overcurrent_byte] & int_event.overcurrent_mask) != 0,
            .vbus_ovp = (events[int_event.vbus_ovp_byte] & int_event.vbus_ovp_mask) != 0,
            .wet_port = wet_reg_or_pin or ((events[int_event.liquid_detected_byte] & int_event.liquid_detected_mask) != 0),
            .capability_mismatch = ps.connected and rdo.capability_mismatch,
            .not_in_app_mode = mode != .app,
        };

        const pd_active = ps.connected and pdo.raw != 0 and pdo.voltage_mv > 0;
        var voltage_mv: u16 = 0;
        var current_ma: u16 = 0;
        if (ps.connected) {
            if (pd_active) {
                voltage_mv = pdo.voltage_mv;
                current_ma = if (rdo.operating_current_ma > 0)
                    @min(pdo.max_current_ma, rdo.operating_current_ma)
                else
                    pdo.max_current_ma;
            } else {
                voltage_mv = 5000;
                current_ma = ps.typec_current_ma;
            }
        }

        const power_mw: u32 = (@as(u32, voltage_mv) * current_ma) / 1000;
        const hw_pwr_good = if (self.pd_pwr_good) |pin| try pin.isHigh() else true;
        const desktop_amp_capable = ps.connected and
            ps.role == .sink and
            pd_active and
            hw_pwr_good and
            power_mw >= desktop_amp_min_power_mw and
            !faults.any();

        const contract: Contract = .{
            .attached = ps.connected,
            .role = ps.role,
            .voltage_mv = voltage_mv,
            .current_ma = current_ma,
            .power_mw = power_mw,
            .profile = VoltageProfile.fromVoltageMv(voltage_mv),
            .pd_active = pd_active,
            .desktop_amp_capable = desktop_amp_capable,
            .faults = faults,
            .mode = mode,
        };
        self.last_contract = contract;
        return contract;
    }

    pub fn pollTransition(self: *Tps25751s) Error!ContractTransition {
        const prev = self.last_contract;
        const curr = try self.pollContract();
        return .{
            .previous = prev,
            .current = curr,
            .profile_changed = prev.profile != curr.profile or prev.attached != curr.attached,
            .role_changed = prev.role != curr.role,
            .desktop_amp_gained = !prev.desktop_amp_capable and curr.desktop_amp_capable,
            .desktop_amp_lost = prev.desktop_amp_capable and !curr.desktop_amp_capable,
            .fault_entered = !prev.faults.any() and curr.faults.any(),
        };
    }
};

fn seedPdDevice(
    dev: *mock.MockI2cDevice,
    mode_str: *const [4]u8,
    connected: bool,
    is_sink: bool,
    voltage_mv: u16,
    current_ma: u16,
    rdo_ma: u16,
) void {
    dev.block_mode = true;
    dev.setBlock(reg.mode, mode_str);
    const p0: u8 = (if (connected) @as(u8, 0x01) else 0) |
        (if (is_sink) @as(u8, 0x02) else 0) |
        (0x02 << 2);
    dev.setBlock(reg.power_status, &.{ p0, 0x00 });

    var pdo_buf: [6]u8 = @splat(0);
    if (connected and voltage_mv > 0) {
        std.mem.writeInt(u32, pdo_buf[0..4], Pdo.encodeFixed(voltage_mv, current_ma), .little);
    }
    dev.setBlock(reg.active_contract_pdo, &pdo_buf);

    var rdo_buf: [6]u8 = @splat(0);
    if (connected and rdo_ma > 0) {
        std.mem.writeInt(u32, rdo_buf[0..4], Rdo.encodeFixed(2, rdo_ma, current_ma, false), .little);
    }
    dev.setBlock(reg.active_contract_rdo, &rdo_buf);

    const zero_ev: [11]u8 = @splat(0);
    dev.setBlock(reg.int_event1, &zero_ev);
    dev.setBlock(reg.liquid_detection, &.{ 0x00, 0x00 });
}

test "tps25751s decodes 5V/9V/12V/15V/20V contracts and gates desktop_amp_capable at >=20W" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr_port_a);
    var drv = try Tps25751s.init(m.interface(), default_addr_port_a, null, null);

    const cases = [_]struct {
        mv: u16,
        ma: u16,
        profile: VoltageProfile,
        expected_mw: u32,
        desktop_ok: bool,
    }{
        .{ .mv = 5000, .ma = 3000, .profile = .v5, .expected_mw = 15_000, .desktop_ok = false },
        .{ .mv = 9000, .ma = 2220, .profile = .v9, .expected_mw = 19_980, .desktop_ok = false },
        .{ .mv = 9000, .ma = 3000, .profile = .v9, .expected_mw = 27_000, .desktop_ok = true },
        .{ .mv = 12000, .ma = 2000, .profile = .v12, .expected_mw = 24_000, .desktop_ok = true },
        .{ .mv = 15000, .ma = 3000, .profile = .v15, .expected_mw = 45_000, .desktop_ok = true },
        .{ .mv = 20000, .ma = 3000, .profile = .v20, .expected_mw = 60_000, .desktop_ok = true },
    };

    for (cases) |c| {
        seedPdDevice(dev, "APP ", true, true, c.mv, c.ma, c.ma);
        const ct = try drv.pollContract();
        try std.testing.expect(ct.attached);
        try std.testing.expectEqual(PowerRole.sink, ct.role);
        try std.testing.expectEqual(c.profile, ct.profile);
        try std.testing.expectEqual(c.expected_mw, ct.power_mw);
        try std.testing.expectEqual(c.desktop_ok, ct.desktop_amp_capable);
    }
}

test "tps25751s blocks desktop_amp_capable in source role, overcurrent, or wet-port fault" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr_port_a);
    var wet_pin = mock.MockGpio{ .level = .high };
    var drv = try Tps25751s.init(m.interface(), default_addr_port_a, wet_pin.interface(), null);

    seedPdDevice(dev, "APP ", true, true, 20000, 3000, 3000);
    const initial = try drv.pollContract();
    try std.testing.expect(initial.desktop_amp_capable);

    seedPdDevice(dev, "APP ", true, false, 20000, 3000, 3000);
    const as_src = try drv.pollTransition();
    try std.testing.expectEqual(PowerRole.source, as_src.current.role);
    try std.testing.expect(!as_src.current.desktop_amp_capable);
    try std.testing.expect(as_src.desktop_amp_lost);
    try std.testing.expect(as_src.role_changed);

    seedPdDevice(dev, "APP ", true, true, 15000, 3000, 3000);
    _ = try drv.pollContract();
    var ev: [11]u8 = @splat(0);
    ev[int_event.overcurrent_byte] = int_event.overcurrent_mask;
    dev.setBlock(reg.int_event1, &ev);
    const oc = try drv.pollTransition();
    try std.testing.expect(oc.current.faults.overcurrent);
    try std.testing.expect(!oc.current.desktop_amp_capable);
    try std.testing.expect(oc.desktop_amp_lost);
    try std.testing.expect(oc.fault_entered);

    const zero_ev: [11]u8 = @splat(0);
    dev.setBlock(reg.int_event1, &zero_ev);
    _ = try drv.pollContract();
    wet_pin.level = .low;
    const wet = try drv.pollTransition();
    try std.testing.expect(wet.current.faults.wet_port);
    try std.testing.expect(!wet.current.desktop_amp_capable);
    try std.testing.expect(wet.desktop_amp_lost);
}

test "tps25751s tracks transitions across attach, upgrade, downgrade, and detach" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr_port_b);
    var drv = try Tps25751s.init(m.interface(), default_addr_port_b, null, null);

    seedPdDevice(dev, "APP ", false, false, 0, 0, 0);
    const t0 = try drv.pollTransition();
    try std.testing.expect(!t0.current.attached);
    try std.testing.expectEqual(VoltageProfile.none, t0.current.profile);

    seedPdDevice(dev, "APP ", true, true, 5000, 3000, 3000);
    const t1 = try drv.pollTransition();
    try std.testing.expect(t1.profile_changed);
    try std.testing.expect(!t1.desktop_amp_gained);

    seedPdDevice(dev, "APP ", true, true, 15000, 3000, 3000);
    const t2 = try drv.pollTransition();
    try std.testing.expect(t2.profile_changed);
    try std.testing.expect(t2.desktop_amp_gained);
    try std.testing.expect(t2.current.desktop_amp_capable);

    seedPdDevice(dev, "APP ", true, true, 5000, 3000, 3000);
    const t3 = try drv.pollTransition();
    try std.testing.expect(t3.desktop_amp_lost);
    try std.testing.expect(!t3.current.desktop_amp_capable);
}

test "tps25751s sink PDO selector chooses highest safe SPR profile <=20V" {
    const pdos = [_]Pdo{
        Pdo.decode(Pdo.encodeFixed(5000, 3000)),
        Pdo.decode(Pdo.encodeFixed(9000, 3000)),
        Pdo.decode(Pdo.encodeFixed(15000, 3000)),
        Pdo.decode(Pdo.encodeFixed(20000, 3000)),
        Pdo.decode(Pdo.encodeFixed(28000, 5000)),
    };
    const best = selectBestSourcePdo(&pdos, .{}).?;
    try std.testing.expectEqual(@as(u4, 4), best.object_position);
    try std.testing.expectEqual(@as(u16, 20000), best.pdo.voltage_mv);
    try std.testing.expectEqual(@as(u32, 60_000), best.power_mw);

    const capped = selectBestSourcePdo(&pdos, .{ .max_voltage_mv = 15_000 }).?;
    try std.testing.expectEqual(@as(u4, 3), capped.object_position);
    try std.testing.expectEqual(@as(u16, 15000), capped.pdo.voltage_mv);
}

test "tps25751s sink PDO negotiator handles attach, retry ANeg, 5V fallback, desktop unlock, and fault lockout" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr_port_a);
    var clk = mock.MockClock{ .now_ms = 0 };
    var drv = try Tps25751s.init(m.interface(), default_addr_port_a, null, null);
    var neg = SinkPdoNegotiator.init(.{ .negotiate_timeout_ms = 1000, .max_retries = 1 });

    seedPdDevice(dev, "APP ", false, false, 0, 0, 0);
    try std.testing.expectEqual(NegotiationEvent.none, try neg.step(&drv, clk.interface()));

    seedPdDevice(dev, "APP ", true, true, 0, 0, 0);
    try std.testing.expectEqual(NegotiationEvent.attached, try neg.step(&drv, clk.interface()));
    try std.testing.expectEqual(NegotiationState.negotiating, neg.state);

    clk.advance(1000);
    try std.testing.expectEqual(NegotiationEvent.renegotiate_retry, try neg.step(&drv, clk.interface()));
    try std.testing.expectEqualStrings("ANeg", dev.getBlock(reg.cmd1));

    clk.advance(1000);
    try std.testing.expectEqual(NegotiationEvent.fallback_5v_timeout, try neg.step(&drv, clk.interface()));
    try std.testing.expectEqual(NegotiationState.fallback_5v, neg.state);

    seedPdDevice(dev, "APP ", true, true, 15000, 3000, 3000);
    try std.testing.expectEqual(NegotiationEvent.desktop_amp_unlocked, try neg.step(&drv, clk.interface()));
    try std.testing.expectEqual(NegotiationState.established, neg.state);

    var ev: [11]u8 = @splat(0);
    ev[int_event.overcurrent_byte] = int_event.overcurrent_mask;
    dev.setBlock(reg.int_event1, &ev);
    try std.testing.expectEqual(NegotiationEvent.fault_locked_out, try neg.step(&drv, clk.interface()));
    try std.testing.expectEqual(NegotiationState.fault_lockout, neg.state);

    seedPdDevice(dev, "APP ", false, false, 0, 0, 0);
    try std.testing.expectEqual(NegotiationEvent.detached, try neg.step(&drv, clk.interface()));
    try std.testing.expectEqual(NegotiationState.detached, neg.state);
}

test "tps25751s rejects out-of-range i2c addresses and patch mode disables desktop amp" {
    var m = mock.MockI2c{};
    try std.testing.expectError(Error.InvalidAddress, Tps25751s.init(m.interface(), 0x1F, null, null));
    try std.testing.expectError(Error.InvalidAddress, Tps25751s.init(m.interface(), 0x24, null, null));

    const dev = m.addDevice(default_addr_port_a);
    seedPdDevice(dev, "PTCH", true, true, 20000, 3000, 3000);
    var drv = try Tps25751s.init(m.interface(), default_addr_port_a, null, null);
    const ct = try drv.pollContract();
    try std.testing.expectEqual(ControllerMode.patch, ct.mode);
    try std.testing.expect(ct.faults.not_in_app_mode);
    try std.testing.expect(!ct.desktop_amp_capable);
}

test "tps25751s 4CC I2Cr/I2Cw proxy tunnels reads, writes, NACKs, !CMD, and timeouts" {
    var m = mock.MockI2c{};
    const pd_dev = m.addDevice(default_addr_port_a);
    seedPdDevice(pd_dev, "APP ", true, true, 15000, 3000, 3000);

    var private_charger = mock.MockI2cDevice{ .addr = 0x6B, .present = true };
    private_charger.setReg8(0x48, 0x19);
    pd_dev.proxy_target = &private_charger;

    var clk = mock.MockClock{};
    const pd = try Tps25751s.init(m.interface(), default_addr_port_a, null, null);
    var proxy = pd.i2cProxy(clk.interface());
    const proxy_bus = proxy.interface();

    try std.testing.expectEqual(@as(u8, 0x19), try proxy_bus.readReg8(0x6B, 0x48));
    try proxy_bus.writeReg16Be(0x6B, 0x01, 0x0348);
    try std.testing.expectEqual(@as(u16, 0x0348), private_charger.getReg16Be(0x01));
    try std.testing.expectEqual(@as(u16, 0x0348), try proxy_bus.readReg16Be(0x6B, 0x01));

    try std.testing.expectError(bus.BusError.Nack, proxy_bus.readReg8(0x50, 0x00));

    pd_dev.proxy_reject_cmd = true;
    try std.testing.expectError(bus.BusError.IoError, proxy_bus.readReg8(0x6B, 0x48));
    pd_dev.proxy_reject_cmd = false;

    pd_dev.proxy_hang_cmd = true;
    proxy.max_poll_attempts = 5;
    try std.testing.expectError(bus.BusError.Timeout, proxy_bus.readReg8(0x6B, 0x48));
    try std.testing.expectEqual(@as(u64, 5), clk.total_delayed_ms);
}
