// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! L3 Ethernet switch / frame-forwarding config demo (ra8_eth_mfwd + ra8_layer3_switch).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_l3_baud: u32 = 115200;
const k_l3_period_ms: u32 = 1000;
const k_l3_route_ip: u32 = 0xC0A80100;
const k_l3_route_mask: u32 = 0xFFFFFF00;

const k_l3_mtu_bytes: u16 = 1500;

const k_l3_radix: u32 = 10;
const k_l3_dec_u32_max: usize = 10;
const k_l3_mask_entries: usize = 3;
const k_l3_fwd_mask_all: u8 = 0x7F;
const k_l3_src_port: u8 = 0;
const k_l3_rx_queue: u8 = 0;
const k_l3_egress_port: u8 = 1;
const k_l3_port_count: u8 = 2;
const k_l3_promisc_off: u8 = 0;

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const Layer3Cfg = extern struct {
    port_count: u8 = 0,
    mtu_bytes: u16 = 0,
    promiscuous: u8 = 0,
};

const Layer3Route = extern struct {
    dst_ip: u32 = 0,
    mask: u32 = 0,
    egress_port: u8 = 0,
};

extern fn ra8_layer3_switch_open(cfg: *const Layer3Cfg) callconv(.c) u16;
extern fn ra8_layer3_switch_status_get(out_open: *u8, out_promisc: *u8) callconv(.c) u16;
extern fn ra8_layer3_switch_route_add(route: *const Layer3Route) callconv(.c) u16;
extern fn ra8_layer3_switch_close() callconv(.c) u16;

fn l3PanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn l3Write(data: []const u8) void {
    if (data.len == 0) return;
    _ = board.console.write(data);
}

fn l3U32ToDec(buf: *[k_l3_dec_u32_max]u8, val: u32) usize {
    if (val == 0) {
        buf[0] = '0';
        return 1;
    }
    var tmp: [k_l3_dec_u32_max]u8 = @splat(0);
    var n: usize = 0;
    var v = val;
    while (v != 0) : (n += 1) {
        tmp[n] = '0' + @as(u8, @intCast(v % k_l3_radix));
        v /= k_l3_radix;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    return n;
}

fn l3WriteU32(val: u32) void {
    var buf: [k_l3_dec_u32_max]u8 = @splat(0);
    const n = l3U32ToDec(&buf, val);
    l3Write(buf[0..n]);
}

fn l3ProgramForwarding() bool {
    var ok = true;
    const masks = [k_l3_mask_entries]u8{
        k_l3_fwd_mask_all,
        k_l3_fwd_mask_all,
        k_l3_fwd_mask_all,
    };
    if (hal.eth.mfwd.ra8_eth_mfwd_set_forwarding_masks(&masks) != k_ra8_ok) ok = false;
    if (hal.eth.mfwd.ra8_eth_mfwd_route_queue(k_l3_src_port, k_l3_rx_queue) != k_ra8_ok) ok = false;
    var sts: u32 = 0;
    if (hal.eth.mfwd.ra8_eth_mfwd_get_status(&sts) != k_ra8_ok) ok = false;
    l3Write("l3sw: fwd_sts=0x");
    l3WriteU32(sts);
    l3Write("\r\n");
    return ok;
}

fn l3RunFacade() bool {
    var ok = true;
    const cfg = Layer3Cfg{
        .port_count = k_l3_port_count,
        .mtu_bytes = k_l3_mtu_bytes,
        .promiscuous = k_l3_promisc_off,
    };
    if (ra8_layer3_switch_open(&cfg) != k_ra8_ok) ok = false;
    var is_open: u8 = 0;
    var promisc: u8 = 0;
    if (ra8_layer3_switch_status_get(&is_open, &promisc) != k_ra8_ok) ok = false;
    l3Write("l3sw: l3_open=");
    l3WriteU32(is_open);
    l3Write(" promisc=");
    l3WriteU32(promisc);
    l3Write("\r\n");

    const route = Layer3Route{
        .dst_ip = k_l3_route_ip,
        .mask = k_l3_route_mask,
        .egress_port = k_l3_egress_port,
    };
    const route_err = ra8_layer3_switch_route_add(&route);
    l3Write("l3sw: route_add=");
    l3WriteU32(route_err);
    l3Write(" (placeholder)\r\n");

    if (ra8_layer3_switch_close() != k_ra8_ok) ok = false;
    return ok;
}

fn l3RunCycle() bool {
    var ok = true;
    if (!l3ProgramForwarding()) ok = false;
    if (!l3RunFacade()) ok = false;
    return ok;
}

fn l3SetupOrHalt() void {
    const bringup_cfg = BringupCfg{
        .console_baud = k_l3_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        l3PanicHalt();
    }
}

pub fn main() void {
    l3SetupOrHalt();
    hal.isr.enableGlobals();

    if (hal.eth.mfwd.ra8_eth_mfwd_init() != k_ra8_ok) {
        l3PanicHalt();
    }

    while (true) {
        if (l3RunCycle()) {
            l3Write("l3sw: forward PASS\r\n");
        } else {
            l3Write("l3sw: forward FAIL\r\n");
        }
        if (board.leds.toggle(k_ra8_board_led1) != k_ra8_ok) {
            break;
        }
        core.time.delayMs(k_l3_period_ms);
    }
    l3PanicHalt();
}
