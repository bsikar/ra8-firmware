//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for IPC FIFO messaging, IRQ dispatch, attribution queries, and ISR
//! registration. Semaphore/NMI/ring stay in ipc_sem_ring.zig.

const builtin = @import("builtin");
const std = @import("std");
const common = @import("hal_common.zig");
const ipc = @import("internal/ipc.zig");
const options = @import("ra8_hal_options");

const tag = "IPC";
const is_cpu1 = builtin.os.tag == .freestanding and std.mem.eql(u8, builtin.cpu.model.name, "cortex_m33");
const use_ns_alias = is_cpu1 or options.periph_ns_alias;

var s_state: ipc.DispatcherState = .{};

const IsrHandler = *const fn (ctx: ?*anyopaque) callconv(.c) void;
extern fn ra8_isr_register(event: u16, handler: ?IsrHandler, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) u16;
extern fn ra8_isr_unregister(event: u16) u16;

const Hw = struct {
    pub fn read32(_: Hw, addr: usize) u32 {
        return @as(*const volatile u32, @ptrFromInt(addr)).*;
    }
    pub fn write32(_: Hw, addr: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(addr)).* = val;
    }
    pub fn barrier(_: Hw) void {
        if (comptime (builtin.cpu.arch.isArm() or builtin.cpu.arch.isThumb())) {
            asm volatile ("dmb 0xF" ::: .{ .memory = true });
        }
    }
    pub fn err(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn infoVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
};

fn internalIpcIsr(ctx: ?*anyopaque) callconv(.c) void {
    const unit: usize = @intFromPtr(ctx);
    if (unit >= ipc.nmi_unit_count) return;
    const base: u8 = @intCast(unit * 2);
    ra8_ipc_dispatch(base);
    ra8_ipc_dispatch(base + 1);
}

export fn ra8_ipc_init(cfg: ?*const ipc.Config) u16 {
    return ipc.init(Hw{}, &s_state, cfg, use_ns_alias);
}

export fn ra8_ipc_deinit(channel: u8) u16 {
    return ipc.deinit(Hw{}, &s_state, channel, use_ns_alias);
}

export fn ra8_ipc_reset_fifo(channel: u8) u16 {
    return ipc.resetFifo(Hw{}, channel, use_ns_alias);
}

export fn ra8_ipc_set_event_mask(channel: u8, mask: u32) u16 {
    return ipc.setEventMask(&s_state, channel, mask);
}

export fn ra8_ipc_channel_for_send(core: u8, pair: u8, out_channel: ?*u8) u16 {
    return ipc.channelForSend(Hw{}, core, pair, out_channel);
}

export fn ra8_ipc_channel_for_recv(core: u8, pair: u8, out_channel: ?*u8) u16 {
    return ipc.channelForRecv(Hw{}, core, pair, out_channel);
}

export fn ra8_ipc_send_event(channel: u8, event_id: u8) u16 {
    return ipc.sendEvent(Hw{}, channel, event_id, use_ns_alias);
}

export fn ra8_ipc_clear_event(channel: u8, event_id: u8) u16 {
    return ipc.clearEvent(Hw{}, channel, event_id, use_ns_alias);
}

export fn ra8_ipc_send_message(channel: u8, message: u32) u16 {
    return ipc.sendMessage(Hw{}, channel, message, use_ns_alias);
}

export fn ra8_ipc_send_message_retry(channel: u8, message: u32, max_retries: u16) u16 {
    return ipc.sendMessageRetry(Hw{}, channel, message, max_retries, use_ns_alias);
}

export fn ra8_ipc_send_burst(channel: u8, data: ?[*]const u32, count: u32, out_written: ?*u32) u16 {
    return ipc.sendBurst(Hw{}, channel, data, count, out_written, use_ns_alias);
}

export fn ra8_ipc_recv_message(channel: u8, out_msg: ?*u32) u16 {
    return ipc.recvMessage(Hw{}, channel, out_msg, use_ns_alias);
}

export fn ra8_ipc_recv_message_retry(channel: u8, out_msg: ?*u32, max_retries: u16) u16 {
    return ipc.recvMessageRetry(Hw{}, channel, out_msg, max_retries, use_ns_alias);
}

export fn ra8_ipc_recv_burst(channel: u8, out_data: ?[*]u32, capacity: u32, out_read: ?*u32) u16 {
    return ipc.recvBurst(Hw{}, channel, out_data, capacity, out_read, use_ns_alias);
}

export fn ra8_ipc_get_status(channel: u8, out_sta: ?*u32) u16 {
    return ipc.getStatus(Hw{}, channel, out_sta, use_ns_alias);
}

export fn ra8_ipc_clear_status(channel: u8, mask: u32) u16 {
    return ipc.clearStatus(Hw{}, channel, mask, use_ns_alias);
}

export fn ra8_ipc_clear_errors(channel: u8) u16 {
    return ipc.clearErrors(Hw{}, channel, use_ns_alias);
}

export fn ra8_ipc_can_send(channel: u8, out_can_send: ?*bool) u16 {
    return ipc.canSend(Hw{}, channel, out_can_send, use_ns_alias);
}

export fn ra8_ipc_has_data(channel: u8, out_has_data: ?*bool) u16 {
    return ipc.hasData(Hw{}, channel, out_has_data, use_ns_alias);
}

export fn ra8_ipc_get_attribution(channel: u8, out_attr: ?*ipc.Attr) u16 {
    return ipc.getAttribution(Hw{}, channel, out_attr);
}

export fn ra8_ipc_get_nmi_attribution(unit: u8, out_attr: ?*ipc.Attr) u16 {
    return ipc.getNmiAttribution(Hw{}, unit, out_attr);
}

export fn ra8_ipc_get_sem_attribution(group: u8, out_attr: ?*ipc.Attr) u16 {
    return ipc.getSemAttribution(Hw{}, group, out_attr);
}

export fn ra8_ipc_can_access(channel: u8, required: ?*const ipc.Attr, out_can_access: ?*bool) u16 {
    return ipc.canAccess(Hw{}, channel, required, out_can_access);
}

export fn ra8_ipc_attach_handler(func: ?ipc.EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    s_state.callback = func;
    s_state.context = ctx;
    return ipc.ok;
}

export fn ra8_ipc_attach_event_handler(channel: u8, event_id: u8, func: ?ipc.IrqFn, ctx: ?*anyopaque) u16 {
    if (channel >= ipc.channel_count or event_id >= ipc.irq_event_count) return ipc.invalid_arg;
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    s_state.channels[channel].per_event[event_id] = .{ .func = func, .ctx = ctx };
    return ipc.ok;
}

export fn ra8_ipc_dispatch(channel: u8) void {
    ipc.dispatch(Hw{}, &s_state, channel, use_ns_alias);
}

export fn ra8_ipc_install_isr(unit: u8, priority: u8) u16 {
    if (unit >= ipc.nmi_unit_count) return ipc.invalid_arg;
    if (s_state.isr_installed[unit]) return ipc.exists;
    const ev = ipc.unitToElcEvent(unit);
    const err = ra8_isr_register(ev, internalIpcIsr, @ptrFromInt(@as(usize, unit)), priority, null);
    if (err != ipc.ok) return err;
    s_state.isr_installed[unit] = true;
    return ipc.ok;
}

export fn ra8_ipc_uninstall_isr(unit: u8) u16 {
    if (unit >= ipc.nmi_unit_count) return ipc.invalid_arg;
    if (!s_state.isr_installed[unit]) return ipc.not_found;
    const err = ra8_isr_unregister(ipc.unitToElcEvent(unit));
    if (err != ipc.ok) return err;
    s_state.isr_installed[unit] = false;
    return ipc.ok;
}
