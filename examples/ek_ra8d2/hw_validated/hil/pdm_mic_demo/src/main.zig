//! PDM MEMS microphone capture + plausibility demo (SPH0690 / ch 2).

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_pdm_mic1: u8 = 0;

const k_pdm_demo_baud: u32 = 115200;
const k_pdm_demo_decimal: i64 = 10;
const k_pdm_demo_settle_ms: u32 = 300;
const k_pdm_demo_window: usize = 256;
const k_pdm_demo_discard: u32 = 1024;
const k_pdm_demo_report_win: u32 = 8;
const k_pdm_demo_poll_max: u32 = 500000;
const k_pdm_demo_min_span: i32 = 8;
const k_pdm_demo_rms_floor: i32 = 16;
const k_pdm_demo_magic: u32 = 0x50444D31;
const k_int32_max: i32 = 0x7FFFFFFF;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

const PdmChannelCfg = extern struct {
    raw: [41]u16 = @splat(0),
};

const BoardPdmMicConfig = extern struct {
    pdm: PdmChannelCfg = .{},
    sample_rate_hz: u32 = 0,
    channel: u8 = 0,
    valid_bits: u8 = 0,
};

const AudioSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const AudioSourcePdmState = extern struct {
    raw: [11]u32 = @splat(0),
};

const AudioSourcePdmCfg = extern struct {
    pdm: PdmChannelCfg = .{},
    sample_rate_hz: u32 = 0,
    samples_per_frame: u32 = 0,
    settle_ms: u32 = 0,
    discard_samples: u32 = 0,
    poll_attempts: u32 = 0,
    channel: u8 = 0,
    valid_bits: u8 = 0,
    irq_priority: u8 = 0,
};

const AudioBuffer = extern struct {
    data: ?*anyopaque = null,
    capacity: u32 = 0,
};

const AudioFrame = extern struct {
    data: ?*const anyopaque = null,
    bytes: u32 = 0,
    sample_count: u32 = 0,
    sample_rate_hz: u32 = 0,
    timestamp_ms: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: u8 = 0,
};

const PdmMetrics = struct {
    min: i32 = 0,
    max: i32 = 0,
    mean: i32 = 0,
    peak: i32 = 0,
    rms: i32 = 0,
    n: u32 = 0,
};

const PdmMicResult = extern struct {
    magic: u32 = 0,
    rms: i32 = 0,
    peak: i32 = 0,
    mean: i32 = 0,
    span: i32 = 0,
    vary: i32 = 0,
    samples: u32 = 0,
    active: u32 = 0,
    windows: u32 = 0,
    timestamp_ms: u32 = 0,
};

comptime {
    if (@sizeOf(PdmChannelCfg) != 82) @compileError("PdmChannelCfg size mismatch");
    if (@sizeOf(BoardPdmMicConfig) != 92) @compileError("BoardPdmMicConfig size mismatch");
    if (@offsetOf(BoardPdmMicConfig, "sample_rate_hz") != 84) @compileError("BoardPdmMicConfig offset mismatch");
    if (@sizeOf(AudioSource) != 8) @compileError("AudioSource size mismatch");
    if (@sizeOf(AudioSourcePdmState) != 44) @compileError("AudioSourcePdmState size mismatch");
    if (@sizeOf(AudioSourcePdmCfg) != 108) @compileError("AudioSourcePdmCfg size mismatch");
    if (@sizeOf(AudioFrame) != 24) @compileError("AudioFrame size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_pdm_mic_route() u16 {
    const Abi = struct {
        extern fn ra8_board_pdm_mic_route() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_pdm_mic_route());
}
inline fn ra8_board_pdm_mic_get_config(mic: u8, out_cfg: *BoardPdmMicConfig) u16 {
    const Abi = struct {
        extern fn ra8_board_pdm_mic_get_config(mic: u8, out_cfg: *BoardPdmMicConfig) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_pdm_mic_get_config(mic, out_cfg));
}
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
extern fn fw_audio_source_pdm_init(src: *AudioSource, state: *AudioSourcePdmState, cfg: *const AudioSourcePdmCfg) callconv(.c) u16;
extern fn fw_audio_source_capture(src: *AudioSource, buf: *const AudioBuffer, out_frame: *AudioFrame) callconv(.c) u16;

export var g_pdm_mic_result: PdmMicResult = .{};
var s_pdm_demo_buf: [k_pdm_demo_window]i32 = undefined;
var s_pdm_demo_source: AudioSource = .{};
var s_pdm_demo_source_state: AudioSourcePdmState = .{};

const k_banner_init = "pdm: init ch=2 clk=4mhz fs=16khz\r\n";
const k_banner_fail = "pdm: init FAIL\r\n";
const k_banner_nodat = "pdm: no data (FIFO empty) -- clock/mic?\r\n";
const k_banner_pass = "pdm: verdict=PASS active=Y\r\n";
const k_banner_inactive = "pdm: verdict=FAIL active=N\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn tx(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn i32ToDec(value: i32, out: *[12]u8) usize {
    var tmp: [12]u8 = @splat(0);
    var n: usize = 0;
    const neg = value < 0;
    var v: i64 = value;
    if (neg) v = -v;
    if (v == 0) {
        tmp[n] = '0';
        n += 1;
    } else {
        while (v > 0 and n < 12) {
            tmp[n] = @as(u8, @intCast('0' + @rem(v, k_pdm_demo_decimal)));
            n += 1;
            v = @divTrunc(v, k_pdm_demo_decimal);
        }
    }
    if (neg and n < 12) {
        tmp[n] = '-';
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = tmp[n - 1 - i];
    return n;
}

fn isqrt64(value_in: u64) u32 {
    var value = value_in;
    var rem: u64 = 0;
    var root: u64 = 0;
    var i: u32 = 0;
    while (i < 32) : (i += 1) {
        root <<= 1;
        rem = (rem << 2) | (value >> 62);
        value <<= 2;
        root += 1;
        if (root <= rem) {
            rem -= root;
            root += 1;
        } else {
            root -= 1;
        }
    }
    return @as(u32, @intCast(root >> 1));
}

fn emitKv(label: []const u8, value: i32) void {
    var buf: [12]u8 = @splat(0);
    tx(label);
    const n = i32ToDec(value, &buf);
    tx(buf[0..n]);
}

fn analyzeWindow(buf: [*]const i32, n: u32) PdmMetrics {
    if (n == 0) return .{};
    var sum: i64 = 0;
    var lo: i32 = buf[0];
    var hi: i32 = buf[0];
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const s = buf[i];
        sum += s;
        if (s < lo) lo = s;
        if (s > hi) hi = s;
    }
    const mean: i32 = @as(i32, @intCast(@divTrunc(sum, @as(i64, n))));
    var sumsq: u64 = 0;
    var peak: i32 = 0;
    i = 0;
    while (i < n) : (i += 1) {
        const d = buf[i] - mean;
        const mag = if (d < 0) -d else d;
        if (mag > peak) peak = mag;
        sumsq += @as(u64, @intCast(@as(i64, d) * @as(i64, d)));
    }
    return .{
        .min = lo,
        .max = hi,
        .mean = mean,
        .peak = peak,
        .rms = @as(i32, @intCast(isqrt64(sumsq / @as(u64, n)))),
        .n = n,
    };
}

fn isActive(m: *const PdmMetrics) bool {
    const span = m.max - m.min;
    return span >= k_pdm_demo_min_span and m.rms >= k_pdm_demo_rms_floor;
}

fn publishMetrics(m: *const PdmMetrics, vary: i32, active: bool) void {
    emitKv("pdm: rms=", m.rms);
    emitKv(" peak=", m.peak);
    emitKv(" mean=", m.mean);
    emitKv(" span=", m.max - m.min);
    emitKv(" vary=", vary);
    tx(" active=");
    tx(if (active) "Y\r\n" else "N\r\n");

    const res: *volatile PdmMicResult = &g_pdm_mic_result;
    res.rms = m.rms;
    res.peak = m.peak;
    res.mean = m.mean;
    res.span = m.max - m.min;
    res.vary = vary;
    res.samples = m.n;
    res.active = if (active) 1 else 0;
    res.windows = res.windows + 1;
    res.magic = k_pdm_demo_magic;
}

fn runWindow(vary: i32, out_m: *PdmMetrics) bool {
    const buffer = AudioBuffer{ .data = @ptrCast(&s_pdm_demo_buf), .capacity = @sizeOf(@TypeOf(s_pdm_demo_buf)) };
    var frame = AudioFrame{};
    if (fw_audio_source_capture(&s_pdm_demo_source, &buffer, &frame) != k_ra8_ok) {
        tx(k_banner_nodat);
        return false;
    }
    out_m.* = analyzeWindow(&s_pdm_demo_buf, frame.sample_count);
    const active = isActive(out_m);
    publishMetrics(out_m, vary, active);
    const ts_ptr: *volatile u32 = &g_pdm_mic_result.timestamp_ms;
    ts_ptr.* = frame.timestamp_ms;
    return true;
}

pub fn main() void {
    const cfg = BringupCfg{};
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_board_pdm_mic_route() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_pdm_demo_baud) != k_ra8_ok) panicHalt();
    _ = ra8_board_led_init(k_ra8_board_led1);

    tx(k_banner_init);
    var board_cfg = BoardPdmMicConfig{};
    if (ra8_board_pdm_mic_get_config(k_ra8_board_pdm_mic1, &board_cfg) != k_ra8_ok) {
        tx(k_banner_fail);
        panicHalt();
    }
    const source_cfg = AudioSourcePdmCfg{
        .pdm = board_cfg.pdm,
        .sample_rate_hz = board_cfg.sample_rate_hz,
        .samples_per_frame = k_pdm_demo_window,
        .settle_ms = k_pdm_demo_settle_ms,
        .discard_samples = k_pdm_demo_discard,
        .poll_attempts = k_pdm_demo_poll_max,
        .channel = board_cfg.channel,
        .valid_bits = board_cfg.valid_bits,
    };
    if (fw_audio_source_pdm_init(&s_pdm_demo_source, &s_pdm_demo_source_state, &source_cfg) != k_ra8_ok) {
        tx(k_banner_fail);
        panicHalt();
    }

    var m = PdmMetrics{};
    var rms_lo: i32 = k_int32_max;
    var rms_hi: i32 = 0;
    var active_windows: u32 = 0;
    var w: u32 = 0;
    while (w < k_pdm_demo_report_win) : (w += 1) {
        const vary = if (rms_hi > rms_lo) rms_hi - rms_lo else 0;
        if (!runWindow(vary, &m)) panicHalt();
        if (m.rms < rms_lo) rms_lo = m.rms;
        if (m.rms > rms_hi) rms_hi = m.rms;
        const active_ptr: *const volatile u32 = &g_pdm_mic_result.active;
        if (active_ptr.* != 0) active_windows += 1;
    }
    if (active_windows == 0) {
        tx(k_banner_inactive);
        panicHalt();
    }
    tx(k_banner_pass);
    while (true) {
        asm volatile ("wfi");
    }
}
