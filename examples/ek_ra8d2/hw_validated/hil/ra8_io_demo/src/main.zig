const rt = @import("example_helpers").ra8_io_roundtrip;
const io = @import("ra8_io");
const core = @import("fw_core");
const board = @import("ra8_board");

const k_ra8_ok: u32 = 0;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_io_block_size_bytes: usize = 512;

const k_demo_uart_baud: u32 = 115200;
const k_demo_disk_blocks: u32 = 512;
const k_demo_payload: u32 = 128;
const k_demo_note_len: u32 = 64;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8IoBlockdev = extern struct { bytes: [8]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoBlockdevRamState = extern struct { bytes: [12]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8FsBackend = extern struct { bytes: [20]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoStream = extern struct { bytes: [8]u8 = @splat(0), _align: [0]u32 = .{} };

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u32 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_console_stream(out: *Ra8IoStream) u32 {
    return board.console_stream.open(@ptrCast(@alignCast(out)));
}
const ra8_board_uart_console_flush = board.console.flush;
inline fn ra8_io_log_attach(s: *Ra8IoStream) u32 {
    return io.abi.ra8_io_log_attach(@ptrCast(@alignCast(s)));
}
inline fn ra8_io_stream_puts(s: *Ra8IoStream, msg: [*:0]const u8) u32 {
    return io.abi.ra8_io_stream_puts(@ptrCast(@alignCast(s)), msg);
}
inline fn ra8_io_blockdev_ram_init(bd: *Ra8IoBlockdev, state: *Ra8IoBlockdevRamState, buf: [*]u8, blocks: u32, ro: bool) u32 {
    return io.abi.ra8_io_blockdev_ram_init(@ptrCast(@alignCast(bd)), @ptrCast(@alignCast(state)), buf, blocks, ro);
}

const s_tag: [*:0]const u8 = "ra8_io_demo";
const s_params = rt.RoundtripParams{
    .vfs_prefix = "ram",
    .fat_type = k_ra8_fs_type_fat12,
    .volume_label = "RAIO",
    .log_tag = s_tag,
    .root_file = "HELLO.TXT",
    .root_path = "ram:/HELLO.TXT",
    .root_bytes = k_demo_payload,
    .subdir_path = "ram:/SUB",
    .subdir_file = "ram:/SUB/NOTE.TXT",
    .subdir_bytes = k_demo_note_len,
};

var s_disk: [k_demo_disk_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_bd = Ra8IoBlockdev{};
var s_bstate = Ra8IoBlockdevRamState{};
var s_be = Ra8FsBackend{};
var s_uart = Ra8IoStream{};

fn demoPrint(msg: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, msg);
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_demo_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok or ra8_board_console_stream(&s_uart) != k_ra8_ok) {
        while (true) {}
    }
}

fn demoRun(out_mount: *?*anyopaque) u32 {
    var e = rt.check(ra8_io_blockdev_ram_init(&s_bd, &s_bstate, &s_disk, k_demo_disk_blocks, false), s_tag, "blockdev init");
    if (e != k_ra8_ok) return e;
    e = rt.check(rt.roundtripMount(&s_bd, &s_params, &s_be, out_mount), s_tag, "mount");
    if (e != k_ra8_ok) return e;
    return rt.roundtripRootFile(out_mount.*, &s_params);
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = ra8_io_log_attach(&s_uart);
    demoPrint("ra8_io_demo: boot\r\n");

    var mnt: ?*anyopaque = null;
    if (demoRun(&mnt) == k_ra8_ok) {
        demoPrint("ra8_io_demo: wrote/read 128 bytes ram:/HELLO.TXT PASS\r\n");
        if (rt.roundtripSubdirFile(&s_params) == k_ra8_ok) {
            demoPrint("ra8_io_demo: mkdir+nested ram:/SUB/NOTE.TXT PASS\r\n");
        } else {
            demoPrint("ra8_io_demo: mkdir FAIL\r\n");
        }
    } else {
        demoPrint("ra8_io_demo: FAIL\r\n");
    }
    _ = ra8_board_uart_console_flush();
    while (true) {}
}
