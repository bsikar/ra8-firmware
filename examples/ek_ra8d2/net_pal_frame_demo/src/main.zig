// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! First application consumer of ra8_net_pal: the stack-facing contract.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const net_pal = @import("ra8_net_pal");

const npf_uart_chan: u8 = 8;
const npf_console_baud: u32 = 115200;
const npf_ring_probe: u32 = 64;
const npf_len_small: u16 = 64;
const npf_len_mid: u16 = 128;
const npf_len_zero: u16 = 0;
const npf_fill_a: u8 = 0xA5;
const npf_fill_b: u8 = 0x5A;
const npf_fill_c: u8 = 0x3C;
const npf_fill_probe: u8 = 0x11;
const npf_seed_mul: u32 = 31;
const npf_expect_txok: u32 = 3;

const ok: u16 = 0;
const no_mem: u16 = 258;
const invalid_arg: u16 = 259;
const invalid_state: u16 = 260;
const no_data: u16 = 266;
const null_ptr: u16 = 1284;

const ra8_net_pal_mac_addr_len: usize = 6;
const ra8_net_pal_frame_max: usize = 1518;
const ra8_net_pal_link_down: u8 = 0;
const ra8_net_pal_link_up: u8 = 1;
const ra8_net_pal_event_tx_done: u32 = 8;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const IoStream = io.Stream;

const NetPalMac = net_pal.Mac;

const NetPalEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

const npf_mac_a = NetPalMac{ .bytes = .{ 0x02, 0x00, 0x5E, 0x10, 0x20, 0x30 } };
const npf_mac_b = NetPalMac{ .bytes = .{ 0x02, 0x00, 0x5E, 0xAA, 0xBB, 0xCC } };

var uart: IoStream = .{ .iface = null, .ctx = null };
var tx: [ra8_net_pal_frame_max]u8 = @splat(0);
var rx: [ra8_net_pal_frame_max]u8 = @splat(0);
var event_mask_state: u32 = 0;
var event_count: u32 = 0;
var event_ctx: ?*anyopaque = null;

fn print(text: [:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(&uart, text.ptr);
}

fn pattern(dst: [*]u8, len: u16, seed: u8) void {
    for (0..len) |i| {
        const idx_mul: u8 = @truncate(@as(u32, @intCast(i)) *% npf_seed_mul);
        dst[i] = seed ^ idx_mul;
    }
}

fn match(lhs: [*]const u8, rhs: [*]const u8, len: usize) bool {
    for (0..len) |i| {
        if (lhs[i] != rhs[i]) return false;
    }
    return true;
}

fn onEvent(ctx: ?*anyopaque, event_mask: u32) callconv(.c) void {
    @as(*volatile ?*anyopaque, @ptrCast(&event_ctx)).* = ctx;
    const m = @as(*volatile u32, @ptrCast(&event_mask_state));
    m.* = m.* | event_mask;
    const c = @as(*volatile u32, @ptrCast(&event_count));
    c.* = c.* +% 1;
}

fn roundTrip(len: u16, seed: u8) u16 {
    pattern(&tx, len, seed);
    const tx_err = net_pal.abi.ra8_net_pal_send_frame(&tx, len);
    if (tx_err != ok) return tx_err;

    var got: u16 = @intCast(ra8_net_pal_frame_max);
    const rx_err = net_pal.abi.ra8_net_pal_recv_frame(&rx, &got);
    if (rx_err != ok) return rx_err;
    if (got != len) return invalid_arg;
    return if (match(&tx, &rx, len)) ok else invalid_arg;
}

fn checkBind() u16 {
    const init_err = net_pal.abi.ra8_net_pal_init(&npf_mac_a);
    if (init_err != ok) return init_err;

    var got = NetPalMac{};
    const mac_err = net_pal.abi.ra8_net_pal_get_mac_addr(&got);
    if (mac_err != ok) return mac_err;
    if (!match(&got.bytes, &npf_mac_a.bytes, ra8_net_pal_mac_addr_len)) {
        return invalid_arg;
    }

    var link: u8 = ra8_net_pal_link_up;
    const link_err = net_pal.abi.ra8_net_pal_link_status(&link);
    if (link_err != ok) return link_err;
    return if (link == ra8_net_pal_link_down) ok else invalid_state;
}

fn checkMac() u16 {
    const set_err = net_pal.abi.ra8_net_pal_set_mac_addr(&npf_mac_b);
    if (set_err != ok) return set_err;

    var got = NetPalMac{};
    const get_err = net_pal.abi.ra8_net_pal_get_mac_addr(&got);
    if (get_err != ok) return get_err;
    if (!match(&got.bytes, &npf_mac_b.bytes, ra8_net_pal_mac_addr_len)) {
        return invalid_arg;
    }
    if (net_pal.abi.ra8_net_pal_set_mac_addr(null) != null_ptr) return invalid_arg;
    if (net_pal.abi.ra8_net_pal_get_mac_addr(null) != null_ptr) return invalid_arg;
    return ok;
}

fn checkRing() u16 {
    const small_err = roundTrip(npf_len_small, npf_fill_a);
    if (small_err != ok) return small_err;
    const mid_err = roundTrip(npf_len_mid, npf_fill_b);
    if (mid_err != ok) return mid_err;
    return roundTrip(@intCast(ra8_net_pal_frame_max), npf_fill_c);
}

fn checkBackpressure() u16 {
    var len: u16 = @intCast(ra8_net_pal_frame_max);
    if (net_pal.abi.ra8_net_pal_recv_frame(&rx, &len) != no_data) return invalid_arg;

    var depth: u32 = 0;
    for (0..npf_ring_probe) |i| {
        pattern(&tx, npf_len_small, @truncate(i));
        const err = net_pal.abi.ra8_net_pal_send_frame(&tx, npf_len_small);
        if (err == no_mem) break;
        if (err != ok) return err;
        depth += 1;
    }
    if (depth == 0 or depth >= npf_ring_probe) return invalid_arg;

    pattern(&tx, npf_len_small, npf_fill_probe);
    if (net_pal.abi.ra8_net_pal_send_frame(&tx, npf_len_small) != no_mem) return invalid_arg;

    len = @intCast(ra8_net_pal_frame_max);
    const rx_err = net_pal.abi.ra8_net_pal_recv_frame(&rx, &len);
    if (rx_err != ok) return rx_err;
    pattern(&tx, npf_len_small, 0);
    if (len != npf_len_small or !match(&tx, &rx, npf_len_small)) {
        return invalid_arg;
    }

    pattern(&tx, npf_len_small, npf_fill_probe);
    const retry_err = net_pal.abi.ra8_net_pal_send_frame(&tx, npf_len_small);
    if (retry_err != ok) return retry_err;

    for (0..depth) |_| {
        len = @intCast(ra8_net_pal_frame_max);
        const err = net_pal.abi.ra8_net_pal_recv_frame(&rx, &len);
        if (err != ok) return err;
    }
    len = @intCast(ra8_net_pal_frame_max);
    return if (net_pal.abi.ra8_net_pal_recv_frame(&rx, &len) == no_data) ok else invalid_arg;
}

fn checkGuards() u16 {
    pattern(&tx, npf_len_small, npf_fill_probe);

    if (@extern(*const fn (?[*]const u8, u16) callconv(.c) u16, .{ .name = "ra8_net_pal_send_frame" })(null, npf_len_small) != null_ptr) return invalid_arg;
    if (net_pal.abi.ra8_net_pal_send_frame(&tx, npf_len_zero) != invalid_arg) return invalid_arg;
    if (net_pal.abi.ra8_net_pal_send_frame(&tx, @intCast(ra8_net_pal_frame_max + 1)) != invalid_arg) {
        return invalid_arg;
    }

    var len: u16 = @intCast(ra8_net_pal_frame_max);
    if (@extern(*const fn (?[*]u8, ?*u16) callconv(.c) u16, .{ .name = "ra8_net_pal_recv_frame" })(null, &len) != null_ptr) return invalid_arg;
    if (@extern(*const fn (?[*]u8, ?*u16) callconv(.c) u16, .{ .name = "ra8_net_pal_recv_frame" })(&rx, null) != null_ptr) return invalid_arg;

    var small_cap: u16 = @intCast(ra8_net_pal_frame_max - 1);
    if (net_pal.abi.ra8_net_pal_recv_frame(&rx, &small_cap) != invalid_arg) return invalid_arg;
    if (@extern(*const fn (?*u8) callconv(.c) u16, .{ .name = "ra8_net_pal_link_status" })(null) != null_ptr) return invalid_arg;

    len = @intCast(ra8_net_pal_frame_max);
    return if (net_pal.abi.ra8_net_pal_recv_frame(&rx, &len) == no_data) ok else invalid_arg;
}

fn checkEvents() u16 {
    @as(*volatile u32, @ptrCast(&event_mask_state)).* = 0;
    @as(*volatile u32, @ptrCast(&event_count)).* = 0;
    @as(*volatile ?*anyopaque, @ptrCast(&event_ctx)).* = null;

    const attach_err = net_pal.abi.ra8_net_pal_set_event_handler(onEvent, @ptrCast(&uart));
    if (attach_err != ok) return attach_err;

    pattern(&tx, npf_len_small, npf_fill_a);
    for (0..npf_expect_txok) |_| {
        const err = net_pal.abi.ra8_net_pal_send_frame(&tx, npf_len_small);
        if (err != ok) return err;
    }

    if (net_pal.abi.ra8_net_pal_send_frame(&tx, npf_len_zero) != invalid_arg) return invalid_arg;

    if (@as(*const volatile u32, @ptrCast(&event_count)).* != npf_expect_txok) return invalid_arg;
    if ((@as(*const volatile u32, @ptrCast(&event_mask_state)).* & ra8_net_pal_event_tx_done) == 0) {
        return invalid_arg;
    }
    if (@as(*const volatile ?*anyopaque, @ptrCast(&event_ctx)).* != @as(?*anyopaque, @ptrCast(&uart))) {
        return invalid_arg;
    }

    const detach_err = net_pal.abi.ra8_net_pal_set_event_handler(null, null);
    if (detach_err != ok) return detach_err;

    const before = @as(*const volatile u32, @ptrCast(&event_count)).*;
    var len: u16 = @intCast(ra8_net_pal_frame_max);
    const rx_err = net_pal.abi.ra8_net_pal_recv_frame(&rx, &len);
    if (rx_err != ok) return rx_err;
    const tx_err = net_pal.abi.ra8_net_pal_send_frame(&tx, npf_len_small);
    if (tx_err != ok) return tx_err;
    if (@as(*const volatile u32, @ptrCast(&event_count)).* != before) return invalid_arg;

    for (0..npf_expect_txok) |_| {
        len = @intCast(ra8_net_pal_frame_max);
        const err = net_pal.abi.ra8_net_pal_recv_frame(&rx, &len);
        if (err != ok) return err;
    }
    return ok;
}

fn checkUnwind() u16 {
    const deinit_err = net_pal.abi.ra8_net_pal_deinit();
    if (deinit_err != ok) return deinit_err;

    var mac = NetPalMac{};
    var link: u8 = ra8_net_pal_link_down;
    var len: u16 = @intCast(ra8_net_pal_frame_max);

    pattern(&tx, npf_len_small, npf_fill_probe);

    if (net_pal.abi.ra8_net_pal_send_frame(&tx, npf_len_small) != invalid_state) return invalid_arg;
    if (net_pal.abi.ra8_net_pal_recv_frame(&rx, &len) != invalid_state) return invalid_arg;
    if (net_pal.abi.ra8_net_pal_set_mac_addr(&npf_mac_a) != invalid_state) return invalid_arg;
    if (net_pal.abi.ra8_net_pal_get_mac_addr(&mac) != invalid_state) return invalid_arg;
    if (net_pal.abi.ra8_net_pal_link_status(&link) != invalid_state) return invalid_arg;
    if (net_pal.abi.ra8_net_pal_set_event_handler(onEvent, null) != invalid_state) return invalid_arg;
    return if (net_pal.abi.ra8_net_pal_deinit() == invalid_state) ok else invalid_arg;
}

fn verdict(label: [:0]const u8, err: u16, pass: *bool) void {
    print("net_pal_frame_demo: ");
    print(label);
    if (err == ok) {
        print(" PASS\r\n");
        return;
    }
    print(" FAIL\r\n");
    pass.* = false;
}

fn setup() u16 {
    const cfg = BringupCfg{ .console_baud = npf_console_baud };
    var rates = BringupOut{};
    return board.bringup.run(&cfg, &rates);
}

pub fn main() void {
    core.log.init();
    const setup_err = setup();
    _ = board.console_stream.open(@ptrCast(&uart));
    _ = io.abi.ra8_io_log_attach(&uart);
    print("net_pal_frame_demo: boot\r\n");

    var pass = true;
    verdict("setup", setup_err, &pass);

    if (setup_err == ok) {
        const bind_err = checkBind();
        verdict("bind", bind_err, &pass);

        if (bind_err == ok) {
            verdict("mac", checkMac(), &pass);
            verdict("ring", checkRing(), &pass);
            verdict("backpressure", checkBackpressure(), &pass);
            verdict("guards", checkGuards(), &pass);
            verdict("events", checkEvents(), &pass);
            verdict("unwind", checkUnwind(), &pass);
        }
    }

    print(if (pass) "net_pal_frame_demo: ALL PASS\r\n" else "net_pal_frame_demo: ALL FAIL\r\n");
    _ = hal.abi.ra8_sci_flush(npf_uart_chan);
    while (true) {}
}
