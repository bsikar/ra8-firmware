//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Texas Instruments TLV320ADC5120 dual-channel 120 dB audio ADC I2C driver
//! (default 7-bit address `0x4E` on `I2C_SENS`, broadcast address `0x4C`).
//!
//! Hardware channel assignment on `ereader`:
//! - Channel 1: On-board IP57 analog differential MEMS microphone (`IM73A135V01`).
//! - Channel 2: 3.5 mm CTIA TRRS headset microphone (`SJ-43516-SMT-TR`) with
//!   MICBIAS and inline headset/button detection via `HP_JACK_DET_35_N` and
//!   `AUDIO_ADC_INT_N`.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_i2c_addr: u7 = 0x4E;
pub const broadcast_i2c_addr: u7 = 0x4C;
pub const max_pga_gain_db: u8 = 42;
pub const nominal_digital_vol: u8 = 0xC9; // 0.0 dB per TLV320ADC5120 datasheet.

pub const reg = struct {
    pub const page_cfg: u8 = 0x00;
    pub const sw_reset: u8 = 0x01;
    pub const sleep_cfg: u8 = 0x02;
    pub const asi_cfg0: u8 = 0x07;
    pub const mst_cfg0: u8 = 0x13;
    pub const mst_cfg1: u8 = 0x14;
    pub const gpio_cfg0: u8 = 0x21;
    pub const int_cfg: u8 = 0x28;
    pub const int_mask0: u8 = 0x32;
    pub const int_ltch0: u8 = 0x36;
    pub const bias_cfg: u8 = 0x3B;
    pub const ch1_cfg0: u8 = 0x3C;
    pub const ch1_cfg1: u8 = 0x3D;
    pub const ch1_cfg2: u8 = 0x3E;
    pub const ch2_cfg0: u8 = 0x41;
    pub const ch2_cfg1: u8 = 0x42;
    pub const ch2_cfg2: u8 = 0x43;
    pub const dsp_cfg0: u8 = 0x6B;
    pub const in_ch_en: u8 = 0x73;
    pub const asi_out_ch_en: u8 = 0x74;
    pub const pwr_cfg: u8 = 0x75;
    pub const dev_sts0: u8 = 0x76;
    pub const dev_sts1: u8 = 0x77;

    pub const sleep_enz_bit: u8 = 0x01;
    pub const sleep_areg_int_bit: u8 = 0x80;

    pub const pwr_micbias_pdz_bit: u8 = 0x80;
    pub const pwr_adc_pdz_bit: u8 = 0x40;
    pub const pwr_pll_pdz_bit: u8 = 0x20;

    pub const in_ch1_en_bit: u8 = 0x80;
    pub const in_ch2_en_bit: u8 = 0x40;

    pub const dev_sts1_active_mask: u8 = 0xE0;
    pub const dev_sts1_active_val: u8 = 0xC0;

    pub const int_asi_clk_err_bit: u8 = 0x80;
    pub const int_pll_lock_bit: u8 = 0x40;
    pub const int_headset_mic_bit: u8 = 0x04;
    pub const int_inline_btn_bit: u8 = 0x02;
};

pub const Error = bus.I2cError || bus.GpioError || error{
    NotInitialized,
    GainOutOfRange,
    WakeTimeout,
};

pub const Channel = enum(u1) {
    mems_ch1 = 0,
    headset_ch2 = 1,
};

pub const InputSource = enum(u8) {
    none,
    mems_mic,
    headset_mic,
    dual,
};

pub const SampleRate = enum(u4) {
    hz_8k = 0,
    hz_16k = 1,
    hz_44k1 = 2,
    hz_48k = 3,
    hz_96k = 4,
    hz_192k = 5,
    hz_384k = 6,
    hz_768k = 7,

    pub fn hz(self: SampleRate) u32 {
        return switch (self) {
            .hz_8k => 8_000,
            .hz_16k => 16_000,
            .hz_44k1 => 44_100,
            .hz_48k => 48_000,
            .hz_96k => 96_000,
            .hz_192k => 192_000,
            .hz_384k => 384_000,
            .hz_768k => 768_000,
        };
    }

    fn mstCfg1Value(self: SampleRate) u8 {
        return switch (self) {
            .hz_8k => 0x00,
            .hz_16k => 0x10,
            .hz_44k1 => 0x30,
            .hz_48k => 0x38,
            .hz_96k => 0x48,
            .hz_192k => 0x58,
            .hz_384k => 0x68,
            .hz_768k => 0x78,
        };
    }
};

pub const WordLength = enum(u2) {
    bits_16 = 0,
    bits_20 = 1,
    bits_24 = 2,
    bits_32 = 3,
};

pub const MicBiasLevel = enum(u3) {
    off = 0,
    vref_2v75 = 1,
    vref_1_096x = 2,
    avdd = 6,
};

pub const HpfCutoff = enum(u2) {
    bypass = 0,
    ultra_low_0_00025fs = 1,
    low_0_002fs = 2,
    high_0_008fs = 3,
};

pub const HeadsetStatus = struct {
    jack_inserted: bool,
    mic_present: bool,
    button_pressed: bool,
    interrupt_active: bool,
    asi_clock_error: bool,
};

pub const Pins = struct {
    /// Active-low 3.5 mm TRRS jack detect (`HP_JACK_DET_35_N`).
    jack_det_35_n: ?bus.GpioPin = null,
    /// Active-low TLV320ADC5120 GPIO1 interrupt (`AUDIO_ADC_INT_N`).
    adc_int_n: ?bus.GpioPin = null,
};

pub const Config = struct {
    i2c_addr: u7 = default_i2c_addr,
    sample_rate: SampleRate = .hz_48k,
    word_length: WordLength = .bits_24,
    mic_bias: MicBiasLevel = .vref_2v75,
    hpf: HpfCutoff = .low_0_002fs,
    reset_settle_ms: u32 = 10,
    wake_timeout_ms: u32 = 50,
};

pub const Tlv320adc5120 = struct {
    i2c: bus.I2cBus,
    clock: bus.Clock,
    pins: Pins,
    cfg: Config,
    initialized: bool = false,
    sleeping: bool = false,
    source: InputSource = .none,
    sample_rate: SampleRate = .hz_48k,
    mic_bias: MicBiasLevel = .off,
    hpf: HpfCutoff = .low_0_002fs,
    ch1_gain_db: u8 = 0,
    ch2_gain_db: u8 = 0,
    ch1_muted: bool = true,
    ch2_muted: bool = true,

    pub fn init(i2c: bus.I2cBus, clock: bus.Clock, pins: Pins, cfg: Config) Error!Tlv320adc5120 {
        var self = Tlv320adc5120{
            .i2c = i2c,
            .clock = clock,
            .pins = pins,
            .cfg = cfg,
        };

        try self.i2c.writeReg(self.cfg.i2c_addr, reg.page_cfg, 0x00);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.sw_reset, 0x01);
        self.clock.delayMs(self.cfg.reset_settle_ms);

        try self.wakeInternal();

        // I2S format (bits 7:6 = 0b01) + word length (bits 5:4).
        const asi0: u8 = 0x40 | (@as(u8, @backingInt(cfg.word_length)) << 4);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.asi_cfg0, asi0);

        // Configure GPIO1 as active-low open-drain interrupt output (`AUDIO_ADC_INT_N`).
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.gpio_cfg0, 0xB2);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.int_cfg, 0x05);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.int_mask0, 0x00);

        // Ch1: differential AC-coupled (onboard MEMS IM73A135V01), 20 kOhm Z_in.
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.ch1_cfg0, 0x20);
        // Ch2: single-ended AC-coupled (3.5 mm CTIA TRRS sleeve mic), 10 kOhm Z_in.
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.ch2_cfg0, 0x60);

        // Start safely muted on both channels.
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.ch1_cfg2, 0x00);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.ch2_cfg2, 0x00);
        self.ch1_muted = true;
        self.ch2_muted = true;

        self.initialized = true;
        try self.setSampleRate(cfg.sample_rate);
        try self.setHpf(cfg.hpf);
        try self.setGainDb(.mems_ch1, 18);
        try self.setGainDb(.headset_ch2, 12);
        try self.setMicBias(.off);
        try self.selectInput(.none);
        return self;
    }

    pub fn selectInput(self: *Tlv320adc5120, source: InputSource) Error!void {
        if (!self.initialized) return error.NotInitialized;
        if (self.sleeping and source != .none) try self.wake();

        const ch_mask: u8 = switch (source) {
            .none => 0x00,
            .mems_mic => reg.in_ch1_en_bit,
            .headset_mic => reg.in_ch2_en_bit,
            .dual => reg.in_ch1_en_bit | reg.in_ch2_en_bit,
        };
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.in_ch_en, ch_mask);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.asi_out_ch_en, ch_mask);

        var pwr: u8 = 0x00;
        if (source != .none) {
            pwr |= reg.pwr_adc_pdz_bit | reg.pwr_pll_pdz_bit;
        }
        const need_bias = (source == .headset_mic or source == .dual) and self.cfg.mic_bias != .off;
        if (need_bias) {
            try self.writeBiasLevel(self.cfg.mic_bias);
            pwr |= reg.pwr_micbias_pdz_bit;
        } else if (self.mic_bias != .off and source != .none) {
            pwr |= reg.pwr_micbias_pdz_bit;
        } else if (source == .none) {
            self.mic_bias = .off;
        }

        try self.i2c.writeReg(self.cfg.i2c_addr, reg.pwr_cfg, pwr);
        self.source = source;
    }

    pub fn setMicBias(self: *Tlv320adc5120, level: MicBiasLevel) Error!void {
        if (!self.initialized) return error.NotInitialized;
        try self.writeBiasLevel(level);
        const mask = reg.pwr_micbias_pdz_bit;
        const bits: u8 = if (level == .off) 0x00 else reg.pwr_micbias_pdz_bit;
        _ = try self.i2c.modifyReg(self.cfg.i2c_addr, reg.pwr_cfg, mask, bits);
    }

    pub fn detectHeadset(self: *const Tlv320adc5120) Error!HeadsetStatus {
        if (!self.initialized) return error.NotInitialized;
        const jack_inserted = if (self.pins.jack_det_35_n) |pin| !(try pin.readBool()) else false;
        const int_active = if (self.pins.adc_int_n) |pin| !(try pin.readBool()) else false;
        const latched = try self.i2c.readReg(self.cfg.i2c_addr, reg.int_ltch0);
        return .{
            .jack_inserted = jack_inserted,
            .mic_present = jack_inserted and ((latched & reg.int_headset_mic_bit) != 0),
            .button_pressed = jack_inserted and ((latched & reg.int_inline_btn_bit) != 0),
            .interrupt_active = int_active,
            .asi_clock_error = (latched & reg.int_asi_clk_err_bit) != 0,
        };
    }

    pub fn setSampleRate(self: *Tlv320adc5120, rate: SampleRate) Error!void {
        if (!self.initialized) return error.NotInitialized;
        const mst0: u8 = if (rate == .hz_44k1) 0x01 else 0x00;
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.mst_cfg0, mst0);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.mst_cfg1, rate.mstCfg1Value());
        self.sample_rate = rate;
    }

    pub fn setGainDb(self: *Tlv320adc5120, ch: Channel, gain_db: u8) Error!void {
        if (!self.initialized) return error.NotInitialized;
        if (gain_db > max_pga_gain_db) return error.GainOutOfRange;
        // TLV320ADC5120 encodes 0..42 dB in bits 7:2 (1 dB/step).
        const encoded: u8 = gain_db << 2;
        switch (ch) {
            .mems_ch1 => {
                try self.i2c.writeReg(self.cfg.i2c_addr, reg.ch1_cfg1, encoded);
                self.ch1_gain_db = gain_db;
            },
            .headset_ch2 => {
                try self.i2c.writeReg(self.cfg.i2c_addr, reg.ch2_cfg1, encoded);
                self.ch2_gain_db = gain_db;
            },
        }
    }

    pub fn setHpf(self: *Tlv320adc5120, cutoff: HpfCutoff) Error!void {
        if (!self.initialized) return error.NotInitialized;
        _ = try self.i2c.modifyReg(self.cfg.i2c_addr, reg.dsp_cfg0, 0x03, @backingInt(cutoff));
        self.hpf = cutoff;
    }

    pub fn setChannelMute(self: *Tlv320adc5120, ch: Channel, muted: bool) Error!void {
        if (!self.initialized) return error.NotInitialized;
        const val: u8 = if (muted) 0x00 else nominal_digital_vol;
        switch (ch) {
            .mems_ch1 => {
                try self.i2c.writeReg(self.cfg.i2c_addr, reg.ch1_cfg2, val);
                self.ch1_muted = muted;
            },
            .headset_ch2 => {
                try self.i2c.writeReg(self.cfg.i2c_addr, reg.ch2_cfg2, val);
                self.ch2_muted = muted;
            },
        }
    }

    pub fn setAllMuted(self: *Tlv320adc5120, muted: bool) Error!void {
        try self.setChannelMute(.mems_ch1, muted);
        try self.setChannelMute(.headset_ch2, muted);
    }

    pub fn sleep(self: *Tlv320adc5120) Error!void {
        if (!self.initialized) return error.NotInitialized;
        try self.setAllMuted(true);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.pwr_cfg, 0x00);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.in_ch_en, 0x00);
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.sleep_cfg, reg.sleep_areg_int_bit);
        self.source = .none;
        self.mic_bias = .off;
        self.sleeping = true;
    }

    pub fn wake(self: *Tlv320adc5120) Error!void {
        if (!self.initialized) return error.NotInitialized;
        try self.wakeInternal();
    }

    fn writeBiasLevel(self: *Tlv320adc5120, level: MicBiasLevel) Error!void {
        const val: u8 = (@as(u8, @backingInt(level)) << 4) | 0x01;
        try self.i2c.writeReg(self.cfg.i2c_addr, reg.bias_cfg, val);
        self.mic_bias = level;
    }

    fn wakeInternal(self: *Tlv320adc5120) Error!void {
        try self.i2c.writeReg(
            self.cfg.i2c_addr,
            reg.sleep_cfg,
            reg.sleep_areg_int_bit | reg.sleep_enz_bit,
        );
        const start = self.clock.nowMs();
        while (true) {
            const st = try self.i2c.readReg(self.cfg.i2c_addr, reg.dev_sts1);
            if ((st & reg.dev_sts1_active_mask) == reg.dev_sts1_active_val) {
                self.sleeping = false;
                return;
            }
            if (self.clock.elapsedMs(start) >= self.cfg.wake_timeout_ms) {
                return error.WakeTimeout;
            }
            self.clock.delayMs(1);
        }
    }
};

fn simulateAdcWake(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
    if (r == reg.sleep_cfg) {
        if ((val & reg.sleep_enz_bit) != 0) {
            dev.regs[reg.dev_sts1] = reg.dev_sts1_active_val;
        } else {
            dev.regs[reg.dev_sts1] = 0x00;
        }
    }
}

test "TLV320ADC5120 init wakes ADC, configures MEMS/TRRS channels, and starts muted" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.on_write = simulateAdcWake;

    const adc = try Tlv320adc5120.init(i2c.i2cBus(), clk.clock(), .{}, .{});
    try std.testing.expect(adc.initialized);
    try std.testing.expect(!adc.sleeping);
    try std.testing.expect(adc.ch1_muted);
    try std.testing.expect(adc.ch2_muted);
    try std.testing.expectEqual(@as(u8, 0x20), dev.regs[reg.ch1_cfg0]);
    try std.testing.expectEqual(@as(u8, 0x60), dev.regs[reg.ch2_cfg0]);
    try std.testing.expectEqual(@as(u8, 0x00), dev.regs[reg.pwr_cfg]);
}

test "TLV320ADC5120 wake timeout and gain bounds validation" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{ .auto_step_on_now_ms = 5 };
    const dev = i2c.addDevice(default_i2c_addr).?;
    // Do not set dev_sts1 active bit -> WakeTimeout.
    try std.testing.expectError(
        error.WakeTimeout,
        Tlv320adc5120.init(i2c.i2cBus(), clk.clock(), .{}, .{ .wake_timeout_ms = 15 }),
    );

    dev.on_write = simulateAdcWake;
    var adc = try Tlv320adc5120.init(i2c.i2cBus(), clk.clock(), .{}, .{});
    try adc.setGainDb(.mems_ch1, 0);
    try std.testing.expectEqual(@as(u8, 0), dev.regs[reg.ch1_cfg1]);
    try adc.setGainDb(.headset_ch2, max_pga_gain_db);
    try std.testing.expectEqual(@as(u8, max_pga_gain_db << 2), dev.regs[reg.ch2_cfg1]);
    try std.testing.expectError(error.GainOutOfRange, adc.setGainDb(.mems_ch1, max_pga_gain_db + 1));
}

test "TLV320ADC5120 routing, MICBIAS, headset detect, HPF, sample rate, mute, sleep" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.on_write = simulateAdcWake;

    var jack_det = mock.MockGpioPin{ .level = true }; // active-low: true = unplugged
    var adc_int = mock.MockGpioPin{ .level = true };

    var adc = try Tlv320adc5120.init(
        i2c.i2cBus(),
        clk.clock(),
        .{ .jack_det_35_n = jack_det.pin(), .adc_int_n = adc_int.pin() },
        .{},
    );

    // Select onboard MEMS mic -> Ch1 enabled, MICBIAS stays off.
    try adc.selectInput(.mems_mic);
    try std.testing.expectEqual(@as(u8, reg.in_ch1_en_bit), dev.regs[reg.in_ch_en]);
    try std.testing.expectEqual(@as(u8, reg.pwr_adc_pdz_bit | reg.pwr_pll_pdz_bit), dev.regs[reg.pwr_cfg]);

    // Select headset TRRS mic -> Ch2 enabled + MICBIAS auto-enabled.
    try adc.selectInput(.headset_mic);
    try std.testing.expectEqual(@as(u8, reg.in_ch2_en_bit), dev.regs[reg.in_ch_en]);
    try std.testing.expect((dev.regs[reg.pwr_cfg] & reg.pwr_micbias_pdz_bit) != 0);

    // Detect unplugged vs plugged CTIA headset with inline mic + button press.
    const unplugged = try adc.detectHeadset();
    try std.testing.expect(!unplugged.jack_inserted);
    try std.testing.expect(!unplugged.mic_present);

    jack_det.level = false; // inserted
    adc_int.level = false; // IRQ active
    dev.regs[reg.int_ltch0] = reg.int_headset_mic_bit | reg.int_inline_btn_bit;
    const plugged = try adc.detectHeadset();
    try std.testing.expect(plugged.jack_inserted);
    try std.testing.expect(plugged.mic_present);
    try std.testing.expect(plugged.button_pressed);
    try std.testing.expect(plugged.interrupt_active);

    // Sample rate, HPF, mute/unmute, sleep/wake round-trip.
    try adc.setSampleRate(.hz_192k);
    try std.testing.expectEqual(@as(u32, 192_000), adc.sample_rate.hz());
    try std.testing.expectEqual(@as(u8, 0x58), dev.regs[reg.mst_cfg1]);

    try adc.setHpf(.high_0_008fs);
    try std.testing.expectEqual(@as(u8, 0x03), dev.regs[reg.dsp_cfg0] & 0x03);

    try adc.setAllMuted(false);
    try std.testing.expectEqual(nominal_digital_vol, dev.regs[reg.ch1_cfg2]);
    try std.testing.expectEqual(nominal_digital_vol, dev.regs[reg.ch2_cfg2]);

    try adc.sleep();
    try std.testing.expect(adc.sleeping);
    try std.testing.expect(adc.ch1_muted);
    try std.testing.expectEqual(@as(u8, 0x00), dev.regs[reg.pwr_cfg]);

    // Selecting dual input wakes ADC automatically.
    try adc.selectInput(.dual);
    try std.testing.expect(!adc.sleeping);
    try std.testing.expectEqual(@as(u8, reg.in_ch1_en_bit | reg.in_ch2_en_bit), dev.regs[reg.in_ch_en]);
}

test "TLV320ADC5120 propagates GPIO and I2C faults cleanly" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.on_write = simulateAdcWake;

    var jack_det = mock.MockGpioPin{ .fail_read_after = 0 };
    var adc = try Tlv320adc5120.init(
        i2c.i2cBus(),
        clk.clock(),
        .{ .jack_det_35_n = jack_det.pin() },
        .{},
    );
    try std.testing.expectError(error.IoError, adc.detectHeadset());

    i2c.fail_after_ops = i2c.op_count;
    i2c.fail_err = error.Timeout;
    try std.testing.expectError(error.Timeout, adc.setSampleRate(.hz_44k1));
}

test "TLV320ADC5120 uninitialized guards, MICBIAS transitions, all rates, and ASI clock error" {
    var i2c = mock.MockI2cBus{};
    var clk = mock.MockClock{};
    const dev = i2c.addDevice(default_i2c_addr).?;
    dev.on_write = simulateAdcWake;

    var uninit = Tlv320adc5120{ .i2c = i2c.i2cBus(), .clock = clk.clock(), .pins = .{}, .cfg = .{} };
    try std.testing.expectError(error.NotInitialized, uninit.selectInput(.mems_mic));
    try std.testing.expectError(error.NotInitialized, uninit.setGainDb(.mems_ch1, 6));
    try std.testing.expectError(error.NotInitialized, uninit.setHpf(.bypass));
    try std.testing.expectError(error.NotInitialized, uninit.detectHeadset());
    try std.testing.expectError(error.NotInitialized, uninit.sleep());

    var jack_det = mock.MockGpioPin{ .level = true }; // unplugged
    var adc = try Tlv320adc5120.init(
        i2c.i2cBus(),
        clk.clock(),
        .{ .jack_det_35_n = jack_det.pin() },
        .{ .word_length = .bits_32 },
    );

    const rates = [_]SampleRate{ .hz_8k, .hz_16k, .hz_44k1, .hz_48k, .hz_96k, .hz_192k, .hz_384k, .hz_768k };
    for (rates) |r| {
        try adc.setSampleRate(r);
        try std.testing.expect(r.hz() >= 8_000);
    }

    try adc.selectInput(.mems_mic);
    try adc.setMicBias(.avdd);
    try std.testing.expect((dev.regs[reg.pwr_cfg] & reg.pwr_micbias_pdz_bit) != 0);
    try std.testing.expect((dev.regs[reg.pwr_cfg] & reg.pwr_adc_pdz_bit) != 0);
    try adc.setMicBias(.off);
    try std.testing.expect((dev.regs[reg.pwr_cfg] & reg.pwr_micbias_pdz_bit) == 0);
    try std.testing.expect((dev.regs[reg.pwr_cfg] & reg.pwr_adc_pdz_bit) != 0);

    // Stale latched headset bits are masked when jack is unplugged, while ASI error reports.
    dev.regs[reg.int_ltch0] = reg.int_headset_mic_bit | reg.int_inline_btn_bit | reg.int_asi_clk_err_bit;
    const st = try adc.detectHeadset();
    try std.testing.expect(!st.jack_inserted);
    try std.testing.expect(!st.mic_present);
    try std.testing.expect(!st.button_pressed);
    try std.testing.expect(st.asi_clock_error);
}
