// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! First application consumer of ra8_net_pal: the stack-facing contract.

const k_npf_uart_chan: u8 = 8;
const k_npf_console_baud: u32 = 115200;
const k_npf_ring_probe: u32 = 64;
const k_npf_len_small: u16 = 64;
const k_npf_len_mid: u16 = 128;
const k_npf_len_zero: u16 = 0;
const k_npf_fill_a: u8 = 0xA5;
const k_npf_fill_b: u8 = 0x5A;
const k_npf_fill_c: u8 = 0x3C;
const k_npf_fill_probe: u8 = 0x11;
const k_npf_seed_mul: u32 = 31;
const k_npf_expect_txok: u32 = 3;

const k_ra8_ok: u16 = 0;
const k_ra8_err_no_mem: u16 = 258;
const k_ra8_err_invalid_arg: u16 = 259;
const k_ra8_err_invalid_state: u16 = 260;
const k_ra8_err_no_data: u16 = 266;
const k_ra8_err_null_ptr: u16 = 1284;

const k_ra8_net_pal_mac_addr_len: usize = 6;
const k_ra8_net_pal_frame_max: usize = 1518;
const k_ra8_net_pal_link_down: u8 = 0;
const k_ra8_net_pal_link_up: u8 = 1;
const k_ra8_net_pal_event_tx_done: u32 = 8;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const IoStream = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const NetPalMac = extern struct {
    bytes: [6]u8 = @splat(0),
};

const NetPalEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

extern fn ra8_log_init() callconv(.c) void;
inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_console_stream(out: *IoStream) u16 {
    const Abi = struct {
        extern fn ra8_board_console_stream(out: *IoStream) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_console_stream(out));
}
extern fn ra8_io_log_attach(s: *IoStream) callconv(.c) u16;
extern fn ra8_io_stream_puts(s: *IoStream, str: [*:0]const u8) callconv(.c) u16;
extern fn ra8_sci_flush(channel: u8) callconv(.c) u16;
extern fn ra8_net_pal_init(mac: ?*const NetPalMac) callconv(.c) u16;
extern fn ra8_net_pal_deinit() callconv(.c) u16;
extern fn ra8_net_pal_set_mac_addr(mac: ?*const NetPalMac) callconv(.c) u16;
extern fn ra8_net_pal_get_mac_addr(out_mac: ?*NetPalMac) callconv(.c) u16;
extern fn ra8_net_pal_send_frame(frame: ?[*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_net_pal_recv_frame(out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) u16;
extern fn ra8_net_pal_link_status(out_state: ?*u8) callconv(.c) u16;
extern fn ra8_net_pal_set_event_handler(cb: NetPalEventFn, ctx: ?*anyopaque) callconv(.c) u16;

const k_npf_mac_a = NetPalMac{ .bytes = .{ 0x02, 0x00, 0x5E, 0x10, 0x20, 0x30 } };
const k_npf_mac_b = NetPalMac{ .bytes = .{ 0x02, 0x00, 0x5E, 0xAA, 0xBB, 0xCC } };

var s_uart: IoStream = .{};
var s_tx: [k_ra8_net_pal_frame_max]u8 = @splat(0);
var s_rx: [k_ra8_net_pal_frame_max]u8 = @splat(0);
var s_event_mask: u32 = 0;
var s_event_count: u32 = 0;
var s_event_ctx: ?*anyopaque = null;

fn internalPrint(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn internalPattern(dst: [*]u8, len: u16, seed: u8) void {
    for (0..len) |i| {
        const idx_mul: u8 = @truncate(@as(u32, @intCast(i)) *% k_npf_seed_mul);
        dst[i] = seed ^ idx_mul;
    }
}

fn internalMatch(lhs: [*]const u8, rhs: [*]const u8, len: usize) bool {
    for (0..len) |i| {
        if (lhs[i] != rhs[i]) return false;
    }
    return true;
}

fn internalOnEvent(ctx: ?*anyopaque, event_mask: u32) callconv(.c) void {
    @as(*volatile ?*anyopaque, @ptrCast(&s_event_ctx)).* = ctx;
    const m = @as(*volatile u32, @ptrCast(&s_event_mask));
    m.* = m.* | event_mask;
    const c = @as(*volatile u32, @ptrCast(&s_event_count));
    c.* = c.* +% 1;
}

fn internalRoundTrip(len: u16, seed: u8) u16 {
    internalPattern(&s_tx, len, seed);
    const tx_err = ra8_net_pal_send_frame(&s_tx, len);
    if (tx_err != k_ra8_ok) return tx_err;

    var got: u16 = @intCast(k_ra8_net_pal_frame_max);
    const rx_err = ra8_net_pal_recv_frame(&s_rx, &got);
    if (rx_err != k_ra8_ok) return rx_err;
    if (got != len) return k_ra8_err_invalid_arg;
    return if (internalMatch(&s_tx, &s_rx, len)) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn internalCheckBind() u16 {
    const init_err = ra8_net_pal_init(&k_npf_mac_a);
    if (init_err != k_ra8_ok) return init_err;

    var got = NetPalMac{};
    const mac_err = ra8_net_pal_get_mac_addr(&got);
    if (mac_err != k_ra8_ok) return mac_err;
    if (!internalMatch(&got.bytes, &k_npf_mac_a.bytes, k_ra8_net_pal_mac_addr_len)) {
        return k_ra8_err_invalid_arg;
    }

    var link: u8 = k_ra8_net_pal_link_up;
    const link_err = ra8_net_pal_link_status(&link);
    if (link_err != k_ra8_ok) return link_err;
    return if (link == k_ra8_net_pal_link_down) k_ra8_ok else k_ra8_err_invalid_state;
}

fn internalCheckMac() u16 {
    const set_err = ra8_net_pal_set_mac_addr(&k_npf_mac_b);
    if (set_err != k_ra8_ok) return set_err;

    var got = NetPalMac{};
    const get_err = ra8_net_pal_get_mac_addr(&got);
    if (get_err != k_ra8_ok) return get_err;
    if (!internalMatch(&got.bytes, &k_npf_mac_b.bytes, k_ra8_net_pal_mac_addr_len)) {
        return k_ra8_err_invalid_arg;
    }
    if (ra8_net_pal_set_mac_addr(null) != k_ra8_err_null_ptr) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_get_mac_addr(null) != k_ra8_err_null_ptr) return k_ra8_err_invalid_arg;
    return k_ra8_ok;
}

fn internalCheckRing() u16 {
    const small_err = internalRoundTrip(k_npf_len_small, k_npf_fill_a);
    if (small_err != k_ra8_ok) return small_err;
    const mid_err = internalRoundTrip(k_npf_len_mid, k_npf_fill_b);
    if (mid_err != k_ra8_ok) return mid_err;
    return internalRoundTrip(@intCast(k_ra8_net_pal_frame_max), k_npf_fill_c);
}

fn internalCheckBackpressure() u16 {
    var len: u16 = @intCast(k_ra8_net_pal_frame_max);
    if (ra8_net_pal_recv_frame(&s_rx, &len) != k_ra8_err_no_data) return k_ra8_err_invalid_arg;

    var depth: u32 = 0;
    for (0..k_npf_ring_probe) |i| {
        internalPattern(&s_tx, k_npf_len_small, @truncate(i));
        const err = ra8_net_pal_send_frame(&s_tx, k_npf_len_small);
        if (err == k_ra8_err_no_mem) break;
        if (err != k_ra8_ok) return err;
        depth += 1;
    }
    if (depth == 0 or depth >= k_npf_ring_probe) return k_ra8_err_invalid_arg;

    internalPattern(&s_tx, k_npf_len_small, k_npf_fill_probe);
    if (ra8_net_pal_send_frame(&s_tx, k_npf_len_small) != k_ra8_err_no_mem) return k_ra8_err_invalid_arg;

    len = @intCast(k_ra8_net_pal_frame_max);
    const rx_err = ra8_net_pal_recv_frame(&s_rx, &len);
    if (rx_err != k_ra8_ok) return rx_err;
    internalPattern(&s_tx, k_npf_len_small, 0);
    if (len != k_npf_len_small or !internalMatch(&s_tx, &s_rx, k_npf_len_small)) {
        return k_ra8_err_invalid_arg;
    }

    internalPattern(&s_tx, k_npf_len_small, k_npf_fill_probe);
    const retry_err = ra8_net_pal_send_frame(&s_tx, k_npf_len_small);
    if (retry_err != k_ra8_ok) return retry_err;

    for (0..depth) |_| {
        len = @intCast(k_ra8_net_pal_frame_max);
        const err = ra8_net_pal_recv_frame(&s_rx, &len);
        if (err != k_ra8_ok) return err;
    }
    len = @intCast(k_ra8_net_pal_frame_max);
    return if (ra8_net_pal_recv_frame(&s_rx, &len) == k_ra8_err_no_data) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn internalCheckGuards() u16 {
    internalPattern(&s_tx, k_npf_len_small, k_npf_fill_probe);

    if (ra8_net_pal_send_frame(null, k_npf_len_small) != k_ra8_err_null_ptr) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_send_frame(&s_tx, k_npf_len_zero) != k_ra8_err_invalid_arg) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_send_frame(&s_tx, @intCast(k_ra8_net_pal_frame_max + 1)) != k_ra8_err_invalid_arg) {
        return k_ra8_err_invalid_arg;
    }

    var len: u16 = @intCast(k_ra8_net_pal_frame_max);
    if (ra8_net_pal_recv_frame(null, &len) != k_ra8_err_null_ptr) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_recv_frame(&s_rx, null) != k_ra8_err_null_ptr) return k_ra8_err_invalid_arg;

    var small_cap: u16 = @intCast(k_ra8_net_pal_frame_max - 1);
    if (ra8_net_pal_recv_frame(&s_rx, &small_cap) != k_ra8_err_invalid_arg) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_link_status(null) != k_ra8_err_null_ptr) return k_ra8_err_invalid_arg;

    len = @intCast(k_ra8_net_pal_frame_max);
    return if (ra8_net_pal_recv_frame(&s_rx, &len) == k_ra8_err_no_data) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn internalCheckEvents() u16 {
    @as(*volatile u32, @ptrCast(&s_event_mask)).* = 0;
    @as(*volatile u32, @ptrCast(&s_event_count)).* = 0;
    @as(*volatile ?*anyopaque, @ptrCast(&s_event_ctx)).* = null;

    const attach_err = ra8_net_pal_set_event_handler(internalOnEvent, @ptrCast(&s_uart));
    if (attach_err != k_ra8_ok) return attach_err;

    internalPattern(&s_tx, k_npf_len_small, k_npf_fill_a);
    for (0..k_npf_expect_txok) |_| {
        const err = ra8_net_pal_send_frame(&s_tx, k_npf_len_small);
        if (err != k_ra8_ok) return err;
    }

    if (ra8_net_pal_send_frame(&s_tx, k_npf_len_zero) != k_ra8_err_invalid_arg) return k_ra8_err_invalid_arg;

    if (@as(*const volatile u32, @ptrCast(&s_event_count)).* != k_npf_expect_txok) return k_ra8_err_invalid_arg;
    if ((@as(*const volatile u32, @ptrCast(&s_event_mask)).* & k_ra8_net_pal_event_tx_done) == 0) {
        return k_ra8_err_invalid_arg;
    }
    if (@as(*const volatile ?*anyopaque, @ptrCast(&s_event_ctx)).* != @as(?*anyopaque, @ptrCast(&s_uart))) {
        return k_ra8_err_invalid_arg;
    }

    const detach_err = ra8_net_pal_set_event_handler(null, null);
    if (detach_err != k_ra8_ok) return detach_err;

    const before = @as(*const volatile u32, @ptrCast(&s_event_count)).*;
    var len: u16 = @intCast(k_ra8_net_pal_frame_max);
    const rx_err = ra8_net_pal_recv_frame(&s_rx, &len);
    if (rx_err != k_ra8_ok) return rx_err;
    const tx_err = ra8_net_pal_send_frame(&s_tx, k_npf_len_small);
    if (tx_err != k_ra8_ok) return tx_err;
    if (@as(*const volatile u32, @ptrCast(&s_event_count)).* != before) return k_ra8_err_invalid_arg;

    for (0..k_npf_expect_txok) |_| {
        len = @intCast(k_ra8_net_pal_frame_max);
        const err = ra8_net_pal_recv_frame(&s_rx, &len);
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

fn internalCheckUnwind() u16 {
    const deinit_err = ra8_net_pal_deinit();
    if (deinit_err != k_ra8_ok) return deinit_err;

    var mac = NetPalMac{};
    var link: u8 = k_ra8_net_pal_link_down;
    var len: u16 = @intCast(k_ra8_net_pal_frame_max);

    internalPattern(&s_tx, k_npf_len_small, k_npf_fill_probe);

    if (ra8_net_pal_send_frame(&s_tx, k_npf_len_small) != k_ra8_err_invalid_state) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_recv_frame(&s_rx, &len) != k_ra8_err_invalid_state) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_set_mac_addr(&k_npf_mac_a) != k_ra8_err_invalid_state) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_get_mac_addr(&mac) != k_ra8_err_invalid_state) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_link_status(&link) != k_ra8_err_invalid_state) return k_ra8_err_invalid_arg;
    if (ra8_net_pal_set_event_handler(internalOnEvent, null) != k_ra8_err_invalid_state) return k_ra8_err_invalid_arg;
    return if (ra8_net_pal_deinit() == k_ra8_err_invalid_state) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn internalVerdict(label: [*:0]const u8, err: u16, pass: *bool) void {
    internalPrint("net_pal_frame_demo: ");
    internalPrint(label);
    if (err == k_ra8_ok) {
        internalPrint(" PASS\r\n");
        return;
    }
    internalPrint(" FAIL\r\n");
    pass.* = false;
}

fn internalSetup() u16 {
    const cfg = BringupCfg{ .console_baud = k_npf_console_baud };
    var rates = BringupOut{};
    return ra8_board_bringup(&cfg, &rates);
}

pub fn main() void {
    ra8_log_init();
    const setup_err = internalSetup();
    _ = ra8_board_console_stream(&s_uart);
    _ = ra8_io_log_attach(&s_uart);
    internalPrint("net_pal_frame_demo: boot\r\n");

    var pass = true;
    internalVerdict("setup", setup_err, &pass);

    if (setup_err == k_ra8_ok) {
        const bind_err = internalCheckBind();
        internalVerdict("bind", bind_err, &pass);

        if (bind_err == k_ra8_ok) {
            internalVerdict("mac", internalCheckMac(), &pass);
            internalVerdict("ring", internalCheckRing(), &pass);
            internalVerdict("backpressure", internalCheckBackpressure(), &pass);
            internalVerdict("guards", internalCheckGuards(), &pass);
            internalVerdict("events", internalCheckEvents(), &pass);
            internalVerdict("unwind", internalCheckUnwind(), &pass);
        }
    }

    internalPrint(if (pass) "net_pal_frame_demo: ALL PASS\r\n" else "net_pal_frame_demo: ALL FAIL\r\n");
    _ = ra8_sci_flush(k_npf_uart_chan);
    while (true) {}
}
