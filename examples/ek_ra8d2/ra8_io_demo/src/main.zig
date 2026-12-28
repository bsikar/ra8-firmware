const rt = @import("example_helpers").ra8_io_roundtrip;
const io = @import("ra8_io");
const core = @import("fw_core");
const board = @import("ra8_board");

const k_ra8_ok: u32 = 0;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_io_block_size_bytes: usize = 512;

const demo_uart_baud: u32 = 115200;
const demo_disk_blocks: u32 = 512;
const demo_payload: u32 = 128;
const demo_note_len: u32 = 64;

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
inline fn ra8_io_stream_puts(s: *Ra8IoStream, msg: [:0]const u8) u32 {
    return io.abi.ra8_io_stream_puts(@ptrCast(@alignCast(s)), msg.ptr);
}
inline fn ra8_io_blockdev_ram_init(bd: *Ra8IoBlockdev, state: *Ra8IoBlockdevRamState, buf: [*]u8, blocks: u32, ro: bool) u32 {
    return io.abi.ra8_io_blockdev_ram_init(@ptrCast(@alignCast(bd)), @ptrCast(@alignCast(state)), buf, blocks, ro);
}

const tag = "ra8_io_demo";
const params = rt.RoundtripParams{
    .vfs_prefix = "ram",
    .fat_type = k_ra8_fs_type_fat12,
    .volume_label = "RAIO",
    .log_tag = tag,
    .root_file = "HELLO.TXT",
    .root_path = "ram:/HELLO.TXT",
    .root_bytes = demo_payload,
    .subdir_path = "ram:/SUB",
    .subdir_file = "ram:/SUB/NOTE.TXT",
    .subdir_bytes = demo_note_len,
};

var disk: [demo_disk_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var bd_state = Ra8IoBlockdev{};
var bstate = Ra8IoBlockdevRamState{};
var be = Ra8FsBackend{};
var uart = Ra8IoStream{};

fn demoPrint(msg: [:0]const u8) void {
    _ = ra8_io_stream_puts(&uart, msg);
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = demo_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok or ra8_board_console_stream(&uart) != k_ra8_ok) {
        while (true) {}
    }
}

fn demoRun(out_mount: *?*anyopaque) u32 {
    var e = rt.check(ra8_io_blockdev_ram_init(&bd_state, &bstate, &disk, demo_disk_blocks, false), tag, "blockdev init");
    if (e != k_ra8_ok) return e;
    e = rt.check(rt.roundtripMount(&bd_state, &params, &be, out_mount), tag, "mount");
    if (e != k_ra8_ok) return e;
    return rt.roundtripRootFile(out_mount.*, &params);
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = ra8_io_log_attach(&uart);
    demoPrint("ra8_io_demo: boot\r\n");

    var mnt: ?*anyopaque = null;
    if (demoRun(&mnt) == k_ra8_ok) {
        demoPrint("ra8_io_demo: wrote/read 128 bytes ram:/HELLO.TXT PASS\r\n");
        if (rt.roundtripSubdirFile(&params) == k_ra8_ok) {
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
