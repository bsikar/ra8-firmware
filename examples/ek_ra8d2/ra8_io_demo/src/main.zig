const rt = @import("example_helpers").ra8_io_roundtrip;
const io = @import("ra8_io");
const fs = @import("fw_fs");
const core = @import("fw_core");
const board = @import("ra8_board");

const ok: u32 = 0;
const ra8_fs_type_fat12: u8 = 12;
const ra8_io_block_size_bytes: usize = 512;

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
const Ra8IoBlockdev = io.Blockdev;
const Ra8IoBlockdevRamState = io.BlockdevRamState;
const Ra8FsBackend = fs.Backend;
const Ra8IoStream = io.Stream;

const ra8_log_init = core.log.init;
const ra8_board_uart_console_flush = board.console.flush;

const tag = "ra8_io_demo";
const params = rt.RoundtripParams{
    .vfs_prefix = "ram",
    .fat_type = ra8_fs_type_fat12,
    .volume_label = "RAIO",
    .log_tag = tag,
    .root_file = "HELLO.TXT",
    .root_path = "ram:/HELLO.TXT",
    .root_bytes = demo_payload,
    .subdir_path = "ram:/SUB",
    .subdir_file = "ram:/SUB/NOTE.TXT",
    .subdir_bytes = demo_note_len,
};

var disk: [demo_disk_blocks * ra8_io_block_size_bytes]u8 = @splat(0);
var bd_state = Ra8IoBlockdev{};
var bstate = Ra8IoBlockdevRamState{};
var be = Ra8FsBackend{};
var uart = Ra8IoStream{};

fn demoPrint(msg: [:0]const u8) void {
    _ = io.stream.puts(&uart, msg);
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = demo_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (board.bringup.run(@ptrCast(@alignCast(&cfg)), @ptrCast(@alignCast(&out))) != ok or board.console_stream.open(&uart) != ok) {
        while (true) {}
    }
}

fn demoRun(out_mount: *?*fs.Mount) u32 {
    var e = rt.check(io.blockdev_ram.init(&bd_state, &bstate, &disk, demo_disk_blocks, false), tag, "blockdev init");
    if (e != ok) return e;
    e = rt.check(rt.roundtripMount(&bd_state, &params, &be, out_mount), tag, "mount");
    if (e != ok) return e;
    return rt.roundtripRootFile(out_mount.*, &params);
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = io.log.attach(&uart);
    demoPrint("ra8_io_demo: boot\r\n");

    var mnt: ?*fs.Mount = null;
    if (demoRun(&mnt) == ok) {
        demoPrint("ra8_io_demo: wrote/read 128 bytes ram:/HELLO.TXT PASS\r\n");
        if (rt.roundtripSubdirFile(&params) == ok) {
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
