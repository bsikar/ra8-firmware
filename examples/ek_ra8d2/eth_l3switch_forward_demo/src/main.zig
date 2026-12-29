// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! L3 Ethernet switch / frame-forwarding config demo (ra8_eth_mfwd + ra8_layer3_switch).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const l3_baud: u32 = 115200;
const l3_period_ms: u32 = 1000;
const l3_route_ip: u32 = 0xC0A80100;
const l3_route_mask: u32 = 0xFFFFFF00;

const l3_mtu_bytes: u16 = 1500;

const l3_radix: u32 = 10;
const l3_dec_u32_max: usize = 10;
const l3_mask_entries: usize = 3;
const l3_fwd_mask_all: u8 = 0x7F;
const l3_src_port: u8 = 0;
const l3_rx_queue: u8 = 0;
const l3_egress_port: u8 = 1;
const l3_port_count: u8 = 2;
const l3_promisc_off: u8 = 0;

const ra8_ok: u16 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_bringup_led1: u32 = 1;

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

fn ra8_layer3_switch_open(cfg: *const Layer3Cfg) u16 {
    return hal.abi.ra8_layer3_switch_open(cfg);
}
fn ra8_layer3_switch_status_get(out_open: *u8, out_promisc: *u8) u16 {
    return hal.abi.ra8_layer3_switch_status_get(out_open, out_promisc);
}
fn ra8_layer3_switch_route_add(route: *const Layer3Route) u16 {
    return hal.abi.ra8_layer3_switch_route_add(route);
}
fn ra8_layer3_switch_close() u16 {
    return hal.abi.ra8_layer3_switch_close();
}

fn l3PanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn l3Write(data: []const u8) void {
    if (data.len == 0) return;
    _ = board.console.write(data);
}

fn l3U32ToDec(buf: *[l3_dec_u32_max]u8, val: u32) usize {
    if (val == 0) {
        buf[0] = '0';
        return 1;
    }
    var tmp: [l3_dec_u32_max]u8 = @splat(0);
    var n: usize = 0;
    var v = val;
    while (v != 0) : (n += 1) {
        tmp[n] = '0' + @as(u8, @intCast(v % l3_radix));
        v /= l3_radix;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    return n;
}

fn l3WriteU32(val: u32) void {
    var buf: [l3_dec_u32_max]u8 = @splat(0);
    const n = l3U32ToDec(&buf, val);
    l3Write(buf[0..n]);
}

fn l3ProgramForwarding() bool {
    var ok = true;
    const masks = [l3_mask_entries]u8{
        l3_fwd_mask_all,
        l3_fwd_mask_all,
        l3_fwd_mask_all,
    };
    if (hal.eth.mfwd.ra8_eth_mfwd_set_forwarding_masks(&masks) != ra8_ok) ok = false;
    if (hal.eth.mfwd.ra8_eth_mfwd_route_queue(l3_src_port, l3_rx_queue) != ra8_ok) ok = false;
    var sts: u32 = 0;
    if (hal.eth.mfwd.ra8_eth_mfwd_get_status(&sts) != ra8_ok) ok = false;
    l3Write("l3sw: fwd_sts=0x");
    l3WriteU32(sts);
    l3Write("\r\n");
    return ok;
}

fn l3RunFacade() bool {
    var ok = true;
    const cfg = Layer3Cfg{
        .port_count = l3_port_count,
        .mtu_bytes = l3_mtu_bytes,
        .promiscuous = l3_promisc_off,
    };
    if (ra8_layer3_switch_open(&cfg) != ra8_ok) ok = false;
    var is_open: u8 = 0;
    var promisc: u8 = 0;
    if (ra8_layer3_switch_status_get(&is_open, &promisc) != ra8_ok) ok = false;
    l3Write("l3sw: l3_open=");
    l3WriteU32(is_open);
    l3Write(" promisc=");
    l3WriteU32(promisc);
    l3Write("\r\n");

    const route = Layer3Route{
        .dst_ip = l3_route_ip,
        .mask = l3_route_mask,
        .egress_port = l3_egress_port,
    };
    const route_err = ra8_layer3_switch_route_add(&route);
    l3Write("l3sw: route_add=");
    l3WriteU32(route_err);
    l3Write(" (placeholder)\r\n");

    if (ra8_layer3_switch_close() != ra8_ok) ok = false;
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
        .console_baud = l3_baud,
        .leds_mask = ra8_board_bringup_led1,
    };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ra8_ok) {
        l3PanicHalt();
    }
}

pub fn main() void {
    l3SetupOrHalt();
    hal.isr.enableGlobals();

    if (hal.eth.mfwd.ra8_eth_mfwd_init() != ra8_ok) {
        l3PanicHalt();
    }

    while (true) {
        if (l3RunCycle()) {
            l3Write("l3sw: forward PASS\r\n");
        } else {
            l3Write("l3sw: forward FAIL\r\n");
        }
        if (board.leds.toggle(ra8_board_led1) != ra8_ok) {
            break;
        }
        core.time.delayMs(l3_period_ms);
    }
    l3PanicHalt();
}
