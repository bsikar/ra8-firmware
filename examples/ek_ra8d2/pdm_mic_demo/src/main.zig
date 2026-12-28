//! PDM MEMS microphone capture + plausibility demo (SPH0690 / ch 2).

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const fw_audio = @import("fw_audio");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_pdm_mic1: u8 = 0;

const pdm_demo_baud: u32 = 115200;
const pdm_demo_decimal: i64 = 10;
const pdm_demo_settle_ms: u32 = 300;
const pdm_demo_window: usize = 256;
const pdm_demo_discard: u32 = 1024;
const pdm_demo_report_win: u32 = 8;
const pdm_demo_poll_max: u32 = 500000;
const pdm_demo_min_span: i32 = 8;
const pdm_demo_rms_floor: i32 = 16;
const pdm_demo_magic: u32 = 0x50444D31;
const int32_max: i32 = 0x7FFFFFFF;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

const PdmChannelCfg = board.pdm.ChannelCfg;

const BoardPdmMicConfig = board.pdm.MicConfig;

const zero_pdm_channel_cfg: PdmChannelCfg = .{
    .sinc_order = 0,
    .clock_div = 0,
    .sinc_dec = 0,
    .sinc_range = 0,
    .data_shift = 0,
    .edge = 0,
    .hpf_shift = 0,
    .cf_shift = 0,
    .lpf_shift = 0,
    .rx_threshold = 0,
    .hpf_s0 = 0,
    .hpf_k1 = 0,
    .hpf_h = @splat(0),
    .comp_h = @splat(0),
    .lpf_h0 = 0,
    .lpf_h1 = @splat(0),
};

const AudioSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const AudioSourcePdmState = extern struct {
    raw: [11]u32 = @splat(0),
};

const AudioSourcePdmCfg = extern struct {
    pdm: PdmChannelCfg = zero_pdm_channel_cfg,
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

inline fn fw_audio_source_capture(source: *AudioSource, buffer: *const AudioBuffer, out_frame: *AudioFrame) u16 {
    return fw_audio.sourceCapture(@ptrCast(source), @ptrCast(buffer), @ptrCast(out_frame));
}

export var g_pdm_mic_result: PdmMicResult = .{};
var pdm_demo_buf: [pdm_demo_window]i32 = undefined;
var pdm_demo_source: AudioSource = .{};
var pdm_demo_source_state: AudioSourcePdmState = .{};

const banner_init = "pdm: init ch=2 clk=4mhz fs=16khz\r\n";
const banner_fail = "pdm: init FAIL\r\n";
const banner_nodat = "pdm: no data (FIFO empty) -- clock/mic?\r\n";
const banner_pass = "pdm: verdict=PASS active=Y\r\n";
const banner_inactive = "pdm: verdict=FAIL active=N\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn tx(msg: []const u8) void {
    _ = board.console.write(msg);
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
            tmp[n] = @as(u8, @intCast('0' + @rem(v, pdm_demo_decimal)));
            n += 1;
            v = @divTrunc(v, pdm_demo_decimal);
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
    return span >= pdm_demo_min_span and m.rms >= pdm_demo_rms_floor;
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
    res.magic = pdm_demo_magic;
}

fn runWindow(vary: i32, out_m: *PdmMetrics) bool {
    const buffer = AudioBuffer{ .data = @ptrCast(&pdm_demo_buf), .capacity = @sizeOf(@TypeOf(pdm_demo_buf)) };
    var frame = AudioFrame{};
    if (fw_audio_source_capture(&pdm_demo_source, &buffer, &frame) != k_ra8_ok) {
        tx(banner_nodat);
        return false;
    }
    out_m.* = analyzeWindow(&pdm_demo_buf, frame.sample_count);
    const active = isActive(out_m);
    publishMetrics(out_m, vary, active);
    const ts_ptr: *volatile u32 = &g_pdm_mic_result.timestamp_ms;
    ts_ptr.* = frame.timestamp_ms;
    return true;
}

pub fn main() void {
    const cfg = BringupCfg{};
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
    if (board.pdm.micRoute() != k_ra8_ok) panicHalt();
    if (board.console.init(pdm_demo_baud) != k_ra8_ok) panicHalt();
    _ = board.leds.init(k_ra8_board_led1);

    tx(banner_init);
    var board_cfg: BoardPdmMicConfig = .{ .pdm = zero_pdm_channel_cfg, .sample_rate_hz = 0, .channel = 0, .valid_bits = 0 };
    if (board.pdm.micGetConfig(k_ra8_board_pdm_mic1, &board_cfg) != k_ra8_ok) {
        tx(banner_fail);
        panicHalt();
    }
    const source_cfg = AudioSourcePdmCfg{
        .pdm = board_cfg.pdm,
        .sample_rate_hz = board_cfg.sample_rate_hz,
        .samples_per_frame = pdm_demo_window,
        .settle_ms = pdm_demo_settle_ms,
        .discard_samples = pdm_demo_discard,
        .poll_attempts = pdm_demo_poll_max,
        .channel = board_cfg.channel,
        .valid_bits = board_cfg.valid_bits,
    };
    if (hal.abi.fw_audio_source_pdm_init(&pdm_demo_source, &pdm_demo_source_state, &source_cfg) != k_ra8_ok) {
        tx(banner_fail);
        panicHalt();
    }

    var m = PdmMetrics{};
    var rms_lo: i32 = int32_max;
    var rms_hi: i32 = 0;
    var active_windows: u32 = 0;
    var w: u32 = 0;
    while (w < pdm_demo_report_win) : (w += 1) {
        const vary = if (rms_hi > rms_lo) rms_hi - rms_lo else 0;
        if (!runWindow(vary, &m)) panicHalt();
        if (m.rms < rms_lo) rms_lo = m.rms;
        if (m.rms > rms_hi) rms_hi = m.rms;
        const active_ptr: *const volatile u32 = &g_pdm_mic_result.active;
        if (active_ptr.* != 0) active_windows += 1;
    }
    if (active_windows == 0) {
        tx(banner_inactive);
        panicHalt();
    }
    _ = hal.abi.ra8_pdm_stop(board_cfg.channel);
    tx(banner_pass);
    while (true) {
        asm volatile ("wfi");
    }
}
