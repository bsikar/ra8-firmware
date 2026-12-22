const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 0x103;
const k_ra8_err_null_ptr: u16 = 0x504;

const k_ra8_bscan_jtidr_reset: u32 = 0x085DA447;
const k_ra8_bscan_instr_idcode: u8 = 0x3;
const k_ra8_bscan_instr_bypass: u8 = 0xF;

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

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8BscanStatus = extern struct {
    initialized: bool = false,
    last_instruction: u8 = 0,
    expected_idcode: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_bscan_init() callconv(.c) u16;
extern fn ra8_bscan_get_idcode(out: ?*u32) callconv(.c) u16;
extern fn ra8_bscan_get_status(out: ?*Ra8BscanStatus) callconv(.c) u16;
extern fn ra8_bscan_set_instruction(instr: u8) callconv(.c) u16;
extern fn ra8_bscan_clear_status(mask: u32) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;

fn panicHalt(msg: []const u8) noreturn {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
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
    _ = ra8_board_uart_console_write(&buf, buf.len);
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
        _ = ra8_board_uart_console_write(@ptrCast(&buf[n - 1 - i]), 1);
    }
}

fn runChecks(out_idcode: ?*u32) u32 {
    var id: u32 = 0;
    var st: Ra8BscanStatus = .{};

    require(out_idcode != null);
    require(ra8_bscan_init() == k_ra8_ok);
    require(ra8_bscan_get_idcode(null) == k_ra8_err_null_ptr);
    require(ra8_bscan_get_idcode(&id) == k_ra8_ok);
    require(id == k_ra8_bscan_jtidr_reset);
    require(ra8_bscan_get_status(null) == k_ra8_err_null_ptr);
    require(ra8_bscan_get_status(&st) == k_ra8_ok);
    require(st.initialized and st.expected_idcode == k_ra8_bscan_jtidr_reset);
    require(st.last_instruction == k_ra8_bscan_instr_bypass);
    require(ra8_bscan_set_instruction(k_ra8_bscan_instr_idcode) == k_ra8_ok);
    require(ra8_bscan_get_status(&st) == k_ra8_ok);
    require(st.last_instruction == k_ra8_bscan_instr_idcode);
    require(ra8_bscan_set_instruction(k_bs_reserved_op) == k_ra8_err_invalid_arg);
    require(ra8_bscan_clear_status(k_bs_bad_mask) == k_ra8_err_invalid_arg);
    require(ra8_bscan_clear_status(k_bs_clear_none) == k_ra8_ok);
    require(ra8_bscan_get_status(&st) == k_ra8_ok);
    require(st.last_instruction == k_ra8_bscan_instr_bypass);

    out_idcode.?.* = id;
    return k_bs_checks_total;
}

pub fn main() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{ .console_baud = k_bs_uart_baud };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt(s_msg_fail);
    ra8_isr_globals_enable();

    _ = ra8_board_uart_console_write(s_msg_boot.ptr, s_msg_boot.len);
    var idcode: u32 = 0;
    const checks = runChecks(&idcode);

    _ = ra8_board_uart_console_write(s_msg_pre.ptr, s_msg_pre.len);
    printHex(idcode);
    _ = ra8_board_uart_console_write(s_msg_mid.ptr, s_msg_mid.len);
    printUint(checks);
    _ = ra8_board_uart_console_write(s_msg_ok.ptr, s_msg_ok.len);

    while (true) {
        asm volatile ("wfi");
    }
}
