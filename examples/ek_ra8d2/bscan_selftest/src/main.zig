const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_bs_uart_baud: u32 = 115200;
const k_bs_reserved_op: u8 = 0x02;
const k_bs_clear_none: u32 = 0x00;
const k_bs_bad_mask: u32 = 0x01;
const k_bs_checks_total: u32 = 17;

const s_msg_boot = "bscan-selftest: boot\r\n";
const s_msg_fail = "bscan-selftest: FAIL init\r\n";
const s_msg_chk = "bscan-selftest: FAIL check\r\n";
const s_msg_pre = "bscan: idcode=";
const s_msg_mid = " checks=";
const s_msg_ok = " PASS\r\n";

fn panicHalt(msg: []const u8) noreturn {
    _ = board.console.write(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn require(ok: bool) void {
    if (!ok) panicHalt(s_msg_chk);
}

fn printHex(value: u32) void {
    var buf: [8]u8 = undefined;
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        const nib: u8 = @truncate((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    _ = board.console.write(&buf);
}

fn printUint(value_in: u32) void {
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    var value = value_in;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < 10) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const idx = n - 1 - i;
        _ = board.console.write(buf[idx .. idx + 1]);
    }
}

fn runChecks(out_idcode: ?*u32) u32 {
    var id: u32 = 0;
    var st: hal.bscan.Status = .{ .initialized = false, .last_instruction = 0, .expected_idcode = 0 };

    const dst = out_idcode orelse panicHalt(s_msg_fail);
    require(hal.bscan.ra8_bscan_init() == core.err.ok);
    require(hal.bscan.ra8_bscan_get_idcode(null) == core.err.null_ptr);
    require(hal.bscan.ra8_bscan_get_idcode(&id) == core.err.ok);
    require(id == hal.bscan.jtidr_reset);
    require(hal.bscan.ra8_bscan_get_status(null) == core.err.null_ptr);
    require(hal.bscan.ra8_bscan_get_status(&st) == core.err.ok);
    require(st.initialized and st.expected_idcode == hal.bscan.jtidr_reset);
    require(st.last_instruction == hal.bscan.instr_bypass);
    require(hal.bscan.ra8_bscan_set_instruction(hal.bscan.instr_idcode) == core.err.ok);
    require(hal.bscan.ra8_bscan_get_status(&st) == core.err.ok);
    require(st.last_instruction == hal.bscan.instr_idcode);
    require(hal.bscan.ra8_bscan_set_instruction(k_bs_reserved_op) == core.err.invalid_arg);
    require(hal.bscan.ra8_bscan_clear_status(k_bs_bad_mask) == core.err.invalid_arg);
    require(hal.bscan.ra8_bscan_clear_status(k_bs_clear_none) == core.err.ok);
    require(hal.bscan.ra8_bscan_get_status(&st) == core.err.ok);
    require(st.last_instruction == hal.bscan.instr_bypass);

    dst.* = id;
    return k_bs_checks_total;
}

pub fn main() void {
    const bringup_cfg: board.bringup.Cfg = .{ .console_baud = k_bs_uart_baud };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt(s_msg_fail);
    hal.isr.enableGlobals();

    _ = board.console.write(s_msg_boot);
    var idcode: u32 = 0;
    const checks = runChecks(&idcode);

    _ = board.console.write(s_msg_pre);
    printHex(idcode);
    _ = board.console.write(s_msg_mid);
    printUint(checks);
    _ = board.console.write(s_msg_ok);

    while (true) {
        asm volatile ("wfi");
    }
}
