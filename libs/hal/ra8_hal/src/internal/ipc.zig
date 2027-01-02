//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure IPC message FIFO, IRQ event, attribution, and ISR logic (HUM Ch 3)
//! paired with ipc.zig.

const mmio_bus = @import("mmio_bus.zig");
pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const busy: u16 = 0x109;
pub const no_data: u16 = 0x10A;
pub const exists: u16 = 0x10C;
pub const not_found: u16 = 0x106;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const ipc_base: usize = 0x4002_0000;
const ns_alias_offset: usize = 0x1000_0000;
const off_ipc0_ch0: usize = 0x0C0;
pub const channel_stride: usize = 0x20;
const ipcsar_addr: usize = 0x4000_8610;
const ipcpar_addr: usize = 0x4000_8614;

pub const channel_count: usize = 4;
pub const nmi_unit_count: usize = 2;
pub const irq_event_count: usize = 8;
pub const retry_max: u16 = 1024;

const off_sta: usize = 0x00;
pub const off_iset: usize = 0x04;
const off_txd: usize = 0x08;
const off_rxd: usize = 0x0C;
pub const off_clr: usize = 0x10;

pub const evt_irq_all: u32 = 0x0000_00FF;
const evt_msg_ready: u32 = 0x0001_0000;
pub const evt_fifo_full: u32 = 0x0002_0000;
pub const evt_err_empty: u32 = 0x0100_0000;
pub const evt_err_full: u32 = 0x0200_0000;
pub const evt_full_mask: u32 = evt_irq_all | evt_msg_ready | evt_fifo_full | evt_err_empty | evt_err_full;

pub const sta_rdy: u32 = 0x0001_0000;
pub const sta_full: u32 = 0x0002_0000;

pub const clr_irq_all: u32 = 0x0000_00FF;
pub const clr_rst: u32 = 0x0001_0000;
pub const clr_rclr: u32 = 0x0100_0000;
pub const clr_fclr: u32 = 0x0200_0000;

pub const elc_event_irq0: u16 = 0x05B;
pub const elc_event_irq1: u16 = 0x05C;

pub const EventFn = *const fn (ctx: ?*anyopaque, channel: u8, event_mask: u32, message: u32) void;
pub const IrqFn = *const fn (ctx: ?*anyopaque, channel: u8, event_id: u8) void;

pub const Config = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};

pub const Attr = extern struct {
    world: u8 = 0,
    access: u8 = 0,
};

pub const IrqSlot = struct {
    func: ?IrqFn = null,
    ctx: ?*anyopaque = null,
};

pub const ChannelState = struct {
    event_mask: u32 = 0,
    active: bool = false,
    per_event: [irq_event_count]IrqSlot = @splat(.{}),
};

pub const DispatcherState = struct {
    channels: [channel_count]ChannelState = @splat(.{}),
    callback: ?EventFn = null,
    context: ?*anyopaque = null,
    isr_installed: [nmi_unit_count]bool = .{ false, false },
};

fn channelAddr(channel: u8, ns_alias: bool, off: usize) usize {
    const base = ipc_base + (if (ns_alias) ns_alias_offset else 0);
    return base + off_ipc0_ch0 + @as(usize, channel) * channel_stride + off;
}

pub fn eventToClr(event_mask: u32) u32 {
    var clr: u32 = event_mask & clr_irq_all;
    if ((event_mask & evt_msg_ready) != 0) clr |= clr_rst;
    if ((event_mask & evt_err_empty) != 0) clr |= clr_rclr;
    if ((event_mask & evt_err_full) != 0) clr |= clr_fclr;
    return clr;
}

pub fn unitToElcEvent(unit: u8) u16 {
    return if (unit == 0) elc_event_irq0 else elc_event_irq1;
}

pub fn init(hw: anytype, st: *DispatcherState, cfg_opt: ?*const Config, ns_alias: bool) u16 {
    const cfg = cfg_opt orelse {
        hw.err("cfg must not be nullptr");
        return null_ptr;
    };
    if (cfg.channel >= channel_count) return invalid_arg;
    const clr_addr = channelAddr(cfg.channel, ns_alias, off_clr);
    if (cfg.reset_fifo) hw.write32(clr_addr, clr_rst);
    if (cfg.clear_status) hw.write32(clr_addr, clr_irq_all | clr_rclr | clr_fclr);
    st.channels[cfg.channel] = .{
        .event_mask = cfg.event_mask,
        .active = true,
        .per_event = @splat(.{}),
    };
    hw.infoVal("ipc_init channel", cfg.channel);
    return ok;
}

pub fn deinit(hw: anytype, st: *DispatcherState, channel: u8, ns_alias: bool) u16 {
    if (channel >= channel_count) return invalid_arg;
    hw.write32(channelAddr(channel, ns_alias, off_clr), clr_irq_all | clr_rst | clr_rclr | clr_fclr);
    st.channels[channel] = .{};
    return ok;
}

pub fn resetFifo(hw: anytype, channel: u8, ns_alias: bool) u16 {
    if (channel >= channel_count) return invalid_arg;
    hw.write32(channelAddr(channel, ns_alias, off_clr), clr_rst);
    return ok;
}

pub fn setEventMask(st: *DispatcherState, channel: u8, mask: u32) u16 {
    if (channel >= channel_count) return invalid_arg;
    st.channels[channel].event_mask = mask;
    return ok;
}

pub fn channelForSend(hw: anytype, core: u8, pair: u8, out_opt: ?*u8) u16 {
    const out = out_opt orelse {
        hw.err("out_channel must not be nullptr");
        return null_ptr;
    };
    if (core > 1 or pair > 1) return invalid_arg;
    out.* = if (core == 0) (@as(u8, @intCast(channel_count / 2)) + pair) else pair;
    return ok;
}

pub fn channelForRecv(hw: anytype, core: u8, pair: u8, out_opt: ?*u8) u16 {
    const out = out_opt orelse {
        hw.err("out_channel must not be nullptr");
        return null_ptr;
    };
    if (core > 1 or pair > 1) return invalid_arg;
    out.* = if (core == 0) pair else (@as(u8, @intCast(channel_count / 2)) + pair);
    return ok;
}

pub fn sendEvent(hw: anytype, channel: u8, event_id: u8, ns_alias: bool) u16 {
    if (channel >= channel_count or event_id >= irq_event_count) return invalid_arg;
    hw.barrier();
    hw.write32(channelAddr(channel, ns_alias, off_iset), @as(u32, 1) << @intCast(event_id));
    return ok;
}

pub fn clearEvent(hw: anytype, channel: u8, event_id: u8, ns_alias: bool) u16 {
    if (channel >= channel_count or event_id >= irq_event_count) return invalid_arg;
    hw.write32(channelAddr(channel, ns_alias, off_clr), @as(u32, 1) << @intCast(event_id));
    return ok;
}

pub fn sendMessage(hw: anytype, channel: u8, message: u32, ns_alias: bool) u16 {
    if (channel >= channel_count) return invalid_arg;
    if ((hw.read32(channelAddr(channel, ns_alias, off_sta)) & sta_full) != 0) return busy;
    hw.barrier();
    hw.write32(channelAddr(channel, ns_alias, off_txd), message);
    return ok;
}

pub fn sendMessageRetry(hw: anytype, channel: u8, message: u32, max_retries: u16, ns_alias: bool) u16 {
    if (channel >= channel_count) return invalid_arg;
    const cap = @min(max_retries, retry_max);
    hw.barrier();
    var i: u16 = 0;
    while (i <= cap) : (i += 1) {
        if ((hw.read32(channelAddr(channel, ns_alias, off_sta)) & sta_full) == 0) {
            hw.write32(channelAddr(channel, ns_alias, off_txd), message);
            return ok;
        }
        hw.write32(channelAddr(channel, ns_alias, off_clr), clr_fclr);
    }
    return hw_timeout;
}

pub fn sendBurst(hw: anytype, channel: u8, data_opt: ?[*]const u32, count: u32, out_opt: ?*u32, ns_alias: bool) u16 {
    const data = data_opt orelse {
        hw.err("data must not be nullptr");
        return null_ptr;
    };
    const out_written = out_opt orelse {
        hw.err("out_written must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count or count == 0) return invalid_arg;
    hw.barrier();
    var written: u32 = 0;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        if ((hw.read32(channelAddr(channel, ns_alias, off_sta)) & sta_full) != 0) break;
        hw.write32(channelAddr(channel, ns_alias, off_txd), data[i]);
        written += 1;
    }
    out_written.* = written;
    return ok;
}

pub fn recvMessage(hw: anytype, channel: u8, out_opt: ?*u32, ns_alias: bool) u16 {
    const out_msg = out_opt orelse {
        hw.err("out_msg must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    if ((hw.read32(channelAddr(channel, ns_alias, off_sta)) & sta_rdy) == 0) return no_data;
    out_msg.* = hw.read32(channelAddr(channel, ns_alias, off_rxd));
    return ok;
}

pub fn recvMessageRetry(hw: anytype, channel: u8, out_opt: ?*u32, max_retries: u16, ns_alias: bool) u16 {
    const out_msg = out_opt orelse {
        hw.err("out_msg must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    const cap = @min(max_retries, retry_max);
    var i: u16 = 0;
    while (i <= cap) : (i += 1) {
        if ((hw.read32(channelAddr(channel, ns_alias, off_sta)) & sta_rdy) != 0) {
            out_msg.* = hw.read32(channelAddr(channel, ns_alias, off_rxd));
            return ok;
        }
        hw.write32(channelAddr(channel, ns_alias, off_clr), clr_rclr);
    }
    return hw_timeout;
}

pub fn recvBurst(hw: anytype, channel: u8, data_opt: ?[*]u32, capacity: u32, out_opt: ?*u32, ns_alias: bool) u16 {
    const out_data = data_opt orelse {
        hw.err("out_data must not be nullptr");
        return null_ptr;
    };
    const out_read = out_opt orelse {
        hw.err("out_read must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count or capacity == 0) return invalid_arg;
    var read_cnt: u32 = 0;
    var i: u32 = 0;
    while (i < capacity) : (i += 1) {
        if ((hw.read32(channelAddr(channel, ns_alias, off_sta)) & sta_rdy) == 0) break;
        out_data[i] = hw.read32(channelAddr(channel, ns_alias, off_rxd));
        read_cnt += 1;
    }
    out_read.* = read_cnt;
    return ok;
}

pub fn getStatus(hw: anytype, channel: u8, out_opt: ?*u32, ns_alias: bool) u16 {
    const out_sta = out_opt orelse {
        hw.err("out_sta must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    out_sta.* = hw.read32(channelAddr(channel, ns_alias, off_sta));
    return ok;
}

pub fn clearStatus(hw: anytype, channel: u8, mask: u32, ns_alias: bool) u16 {
    if (channel >= channel_count) return invalid_arg;
    const clr = eventToClr(mask);
    if (clr != 0) hw.write32(channelAddr(channel, ns_alias, off_clr), clr);
    return ok;
}

pub fn clearErrors(hw: anytype, channel: u8, ns_alias: bool) u16 {
    if (channel >= channel_count) return invalid_arg;
    hw.write32(channelAddr(channel, ns_alias, off_clr), clr_rclr | clr_fclr);
    return ok;
}

pub fn canSend(hw: anytype, channel: u8, out_opt: ?*bool, ns_alias: bool) u16 {
    const out = out_opt orelse {
        hw.err("out_can_send must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    out.* = (hw.read32(channelAddr(channel, ns_alias, off_sta)) & sta_full) == 0;
    return ok;
}

pub fn hasData(hw: anytype, channel: u8, out_opt: ?*bool, ns_alias: bool) u16 {
    const out = out_opt orelse {
        hw.err("out_has_data must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    out.* = (hw.read32(channelAddr(channel, ns_alias, off_sta)) & sta_rdy) != 0;
    return ok;
}

fn readAttrBit(hw: anytype, bit: u32, out: *Attr) void {
    const sar = hw.read32(ipcsar_addr);
    const par = hw.read32(ipcpar_addr);
    out.world = if ((sar & bit) != 0) 1 else 0;
    out.access = if ((par & bit) != 0) 1 else 0;
}

pub fn getAttribution(hw: anytype, channel: u8, out_opt: ?*Attr) u16 {
    const out = out_opt orelse {
        hw.err("out_attr must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    readAttrBit(hw, @as(u32, 1) << @intCast(16 + channel), out);
    return ok;
}

pub fn getNmiAttribution(hw: anytype, unit: u8, out_opt: ?*Attr) u16 {
    const out = out_opt orelse {
        hw.err("out_attr must not be nullptr");
        return null_ptr;
    };
    if (unit >= nmi_unit_count) return invalid_arg;
    readAttrBit(hw, @as(u32, 1) << @intCast(8 + unit), out);
    return ok;
}

pub fn getSemAttribution(hw: anytype, group: u8, out_opt: ?*Attr) u16 {
    const out = out_opt orelse {
        hw.err("out_attr must not be nullptr");
        return null_ptr;
    };
    if (group > 1) return invalid_arg;
    readAttrBit(hw, @as(u32, 1) << @intCast(group), out);
    return ok;
}

pub fn canAccess(hw: anytype, channel: u8, req_opt: ?*const Attr, out_opt: ?*bool) u16 {
    const req = req_opt orelse {
        hw.err("required must not be nullptr");
        return null_ptr;
    };
    const out = out_opt orelse {
        hw.err("out_can_access must not be nullptr");
        return null_ptr;
    };
    var live = Attr{ .world = 0, .access = 0 };
    const err = getAttribution(hw, channel, &live);
    if (err != ok) return err;
    out.* = (live.world == req.world) and (live.access == req.access);
    return ok;
}

/// Hardware RX FIFO depth per IPC channel (HUM Ch 16, 4 words).
pub const fifo_depth: u32 = 4;

pub fn dispatch(hw: anytype, st: *const DispatcherState, channel: u8, ns_alias: bool) void {
    if (channel >= channel_count) return;
    const sta_addr = channelAddr(channel, ns_alias, off_sta);
    const rxd_addr = channelAddr(channel, ns_alias, off_rxd);
    const clr_addr = channelAddr(channel, ns_alias, off_clr);
    const sta = hw.read32(sta_addr);
    const configured = st.channels[channel].event_mask;
    const fired = sta & configured & evt_full_mask;
    if (fired == 0) return;

    const irq_bits = fired & evt_irq_all;
    if (irq_bits != 0) {
        var i: u8 = 0;
        while (i < irq_event_count) : (i += 1) {
            if ((irq_bits & (@as(u32, 1) << @intCast(i))) == 0) continue;
            if (st.channels[channel].per_event[i].func) |f| {
                f(st.channels[channel].per_event[i].ctx, channel, i);
            }
        }
    }

    // Clear only IRQ and error latches; NEVER write IPCCLR.RST on message
    // receive because RST flushes all remaining queued RX FIFO words (RA8FW-2211).
    const clr = eventToClr(fired & ~evt_msg_ready);
    if (clr != 0) hw.write32(clr_addr, clr);

    if ((fired & evt_msg_ready) != 0) {
        var popped: u32 = 0;
        while (popped < fifo_depth) : (popped += 1) {
            if (popped > 0 and (hw.read32(sta_addr) & sta_rdy) == 0) break;
            const message = hw.read32(rxd_addr);
            const ev = if (popped == 0) fired else evt_msg_ready;
            if (st.callback) |cb| cb(st.context, channel, ev, message);
        }
    } else {
        if (st.callback) |cb| cb(st.context, channel, fired, 0);
    }
}

const std = @import("std");
const ipc = @This();

const FakeHw = struct {
    regs: [4][8]u32 = .{ @splat(0), @splat(0), @splat(0), @splat(0) },
    ipcsar: u32 = 0,
    ipcpar: u32 = 0,

    pub fn read32(self: *const FakeHw, addr: usize) u32 {
        if (addr == ipc.ipcsar_addr) return self.ipcsar;
        if (addr == ipc.ipcpar_addr) return self.ipcpar;
        const rel = (addr & ~ipc.ns_alias_offset) - ipc.ipc_base - ipc.off_ipc0_ch0;
        return self.regs[rel / ipc.channel_stride][(rel % ipc.channel_stride) / 4];
    }
    pub fn write32(self: *FakeHw, addr: usize, val: u32) void {
        const rel = (addr & ~ipc.ns_alias_offset) - ipc.ipc_base - ipc.off_ipc0_ch0;
        self.regs[rel / ipc.channel_stride][(rel % ipc.channel_stride) / 4] = val;
    }
    pub fn barrier(_: *FakeHw) void {}
    pub const err = mmio_bus.NoopOps.err;
    pub const infoVal = mmio_bus.NoopOps.infoVal;
};

test "ipc Config layout, channel routing, NS alias, messaging, attribution" {
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(ipc.Config));
    try std.testing.expectEqual(@as(usize, 2), @sizeOf(ipc.Attr));
    try std.testing.expectEqual(ipc.ipc_base + ipc.ns_alias_offset + ipc.off_ipc0_ch0, ipc.channelAddr(0, true, 0));

    var hw = FakeHw{};
    var st = ipc.DispatcherState{};
    const cfg = ipc.Config{ .channel = 0, .reset_fifo = true, .clear_status = true, .event_mask = ipc.evt_msg_ready };
    try std.testing.expectEqual(ipc.ok, ipc.init(&hw, &st, &cfg, false));
    try std.testing.expect(st.channels[0].active);

    var ch: u8 = 0;
    try std.testing.expectEqual(ipc.ok, ipc.channelForSend(&hw, 0, 1, &ch));
    try std.testing.expectEqual(@as(u8, 3), ch);
    try std.testing.expectEqual(ipc.ok, ipc.channelForRecv(&hw, 1, 1, &ch));
    try std.testing.expectEqual(@as(u8, 3), ch);

    try std.testing.expectEqual(ipc.ok, ipc.sendMessage(&hw, 0, 0xCAFE, false));
    try std.testing.expectEqual(@as(u32, 0xCAFE), hw.read32(ipc.channelAddr(0, false, ipc.off_txd)));
    hw.write32(ipc.channelAddr(0, false, ipc.off_sta), ipc.sta_rdy);
    hw.write32(ipc.channelAddr(0, false, ipc.off_rxd), 0x1234);
    var msg: u32 = 0;
    try std.testing.expectEqual(ipc.ok, ipc.recvMessage(&hw, 0, &msg, false));
    try std.testing.expectEqual(@as(u32, 0x1234), msg);

    hw.ipcsar = @as(u32, 1) << 16;
    var ok_acc = false;
    const req = ipc.Attr{ .world = 1, .access = 0 };
    try std.testing.expectEqual(ipc.ok, ipc.canAccess(&hw, 0, &req, &ok_acc));
    try std.testing.expect(ok_acc);

    try std.testing.expectEqual(ipc.ok, ipc.deinit(&hw, &st, 0, false));
    try std.testing.expect(!st.channels[0].active);
}

test "dispatch drains multi-word RX FIFO without writing IPCCLR.RST (RA8FW-2211)" {
    const FifoHw = struct {
        fifo: [4]u32 = .{ 0x1111, 0x2222, 0x3333, 0 },
        head: usize = 0,
        count: usize = 3,
        irq_sta: u32 = 0x01,
        last_clr: u32 = 0,
        clr_writes: u32 = 0,

        pub fn read32(self: *@This(), addr: usize) u32 {
            const rel = (addr & ~ipc.ns_alias_offset) - ipc.ipc_base - ipc.off_ipc0_ch0;
            const reg_off = rel % ipc.channel_stride;
            if (reg_off == ipc.off_sta) {
                return self.irq_sta | (if (self.head < self.count) ipc.sta_rdy else 0);
            }
            if (reg_off == ipc.off_rxd) {
                const v = self.fifo[self.head];
                self.head += 1;
                return v;
            }
            return 0;
        }
        pub fn write32(self: *@This(), addr: usize, val: u32) void {
            const rel = (addr & ~ipc.ns_alias_offset) - ipc.ipc_base - ipc.off_ipc0_ch0;
            const reg_off = rel % ipc.channel_stride;
            if (reg_off == ipc.off_clr) {
                self.last_clr = val;
                self.clr_writes += 1;
                self.irq_sta &= ~(val & ipc.clr_irq_all);
            }
        }
        pub fn barrier(_: *@This()) void {}
        pub const err = mmio_bus.NoopOps.err;
        pub const infoVal = mmio_bus.NoopOps.infoVal;
    };
    const Rec = struct {
        msgs: [4]u32 = @splat(0),
        n: usize = 0,
        fn cb(ctx: ?*anyopaque, _: u8, _: u32, msg: u32) void {
            const r: *@This() = @ptrCast(@alignCast(ctx.?));
            r.msgs[r.n] = msg;
            r.n += 1;
        }
    };
    var hw = FifoHw{};
    var st = ipc.DispatcherState{};
    var rec = Rec{};
    const cfg = ipc.Config{ .channel = 0, .reset_fifo = false, .clear_status = false, .event_mask = ipc.evt_msg_ready | 0x01 };
    try std.testing.expectEqual(ipc.ok, ipc.init(&hw, &st, &cfg, false));
    st.callback = Rec.cb;
    st.context = &rec;

    ipc.dispatch(&hw, &st, 0, false);
    try std.testing.expectEqual(@as(usize, 3), rec.n);
    try std.testing.expectEqualSlices(u32, &.{ 0x1111, 0x2222, 0x3333 }, rec.msgs[0..3]);
    try std.testing.expectEqual(@as(u32, 0x01), hw.last_clr);
    try std.testing.expectEqual(@as(u32, 0), hw.last_clr & ipc.clr_rst);
}
