//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_hal` (zero `export fn` emissions).

const std = @import("std");
const hal_common = @import("hal_common.zig");
const err_api = @import("zig_api/error.zig");
pub const Err = u16;
pub const StatusCode = err_api.StatusCode;
pub const codes = err_api.codes;
pub const Error = err_api.Error;
pub const toError = err_api.toError;
pub const fromError = err_api.fromError;
pub const check = err_api.check;

pub const regs = @import("ra8_regs");
pub const mmio = @import("internal/mmio_bus.zig");
pub const periph_alias = @import("internal/periph_alias.zig");
pub const tz_sar = @import("direct/tz_sar.zig");
pub const pscu = tz_sar;
pub const cpscu = tz_sar;

pub const gpio = struct {
    const gp = @import("internal/gpio_pins.zig");
    const d_gpio = @import("direct/gpio.zig");
    const d_pins = @import("direct/gpio_pins.zig");
    const d_mpc = @import("direct/mpc.zig");

    pub const Pin = gp.Pin;
    pub const IrqCfg = d_gpio.IrqCfg;
    pub const Handler = d_gpio.Handler;
    pub const PinInterface = d_gpio.PinInterface;
    pub const PeripheralOpts = d_gpio.PeripheralOpts;
    pub const default_pin_interface = d_gpio.default_pin_interface;
    pub const encodePin = gp.encodePin;

    pub const outputInit = d_gpio.ra8_gpio_output_init;
    pub const inputInit = d_gpio.ra8_gpio_input_init;
    pub const write = d_pins.ra8_gpio_write;
    pub const read = d_pins.ra8_gpio_read;
    pub const toggle = d_pins.ra8_gpio_toggle;
    pub const release = hal_common.pinRelease;
    pub const portWriteMasked = d_pins.ra8_gpio_port_write_masked;
    pub const portRead = d_pins.ra8_gpio_port_read;
    pub const attachIrq = d_gpio.ra8_gpio_attach_irq;
    pub const detachIrq = d_gpio.ra8_gpio_detach_irq;
    pub const pinInterfaceDefault = d_gpio.ra8_pin_interface_default;

    pub const pfsRoutePeripheral = d_gpio.ra8_pfs_route_peripheral;
    pub const pfsRoutePeripheralEx = d_gpio.ra8_pfs_route_peripheral_ex;
    pub const pfsSetPeripheralEx = d_gpio.ra8_pfs_set_peripheral_ex;
    pub const pfsSetAnalog = d_gpio.ra8_pfs_set_analog;
    pub const pfsSetDriveStrength = d_pins.ra8_pfs_set_drive_strength;

    pub const mpcRoutePeripheral = d_mpc.ra8_mpc_route_peripheral;
    pub const mpcSetGpio = d_mpc.ra8_mpc_set_gpio;
    pub const mpcSetAnalog = d_mpc.ra8_mpc_set_analog;
    pub const mpcSetIrq = d_mpc.ra8_mpc_set_irq;
    pub const mpcSetPull = d_mpc.ra8_mpc_set_pull;
    pub const mpcSetOpenDrain = d_mpc.ra8_mpc_set_open_drain;
    pub const mpcReadPfs = d_mpc.ra8_mpc_read_pfs;
};

pub const dmac = struct {
    const impl = @import("internal/dma.zig");
    const dmac_int = @import("internal/dmac.zig");
    const d_dmac = @import("direct/dmac.zig");
    const dma_unit = @import("dma.zig");

    pub const Config = impl.Config;
    pub const Request = impl.Request;
    pub const CallbackFn = dmac_int.CallbackFn;
    pub const channel_count = dmac_int.channel_count;
    pub const dmac0_channel_count = dmac_int.dmac0_channel_count;
    pub const dmac1_channel_count = dmac_int.dmac1_channel_count;
    pub const channelAddr = dmac_int.channelAddr;
    pub const dmastAddr = dmac_int.dmastAddr;
    pub const delsrAddr = dmac_int.delsrAddr;
    pub const mstpIdForChannel = dmac_int.mstpIdForChannel;

    pub const start = d_dmac.ra8_dmac_any_start;
    pub const startTriggered = d_dmac.ra8_dmac_any_start_triggered;
    pub const stop = d_dmac.ra8_dmac_any_stop;
    pub const startRepeat = d_dmac.ra8_dmac_any_start_repeat;
    pub const startBlock = d_dmac.ra8_dmac_any_start_block;
    pub const setAddressMode = d_dmac.ra8_dmac_any_set_address_mode;
    pub const attachHalfCompleteHandler = d_dmac.ra8_dmac_any_attach_half_complete_handler;
    pub const attachCallback = d_dmac.ra8_dmac_any_attach_callback;
    pub const dispatch = d_dmac.ra8_dmac_any_dispatch;
    pub const dispatchHalf = d_dmac.ra8_dmac_any_dispatch_half;
    pub const softwareTrigger = d_dmac.ra8_dmac_any_software_trigger;
    pub const isActive = d_dmac.ra8_dmac_any_is_active;
    pub const waitIdle = d_dmac.ra8_dmac_any_wait_idle;

    pub const dmac1 = struct {
        pub const start = d_dmac.ra8_dmac1_start;
        pub const startTriggered = d_dmac.ra8_dmac1_start_triggered;
        pub const stop = d_dmac.ra8_dmac1_stop;
        pub const startRepeat = d_dmac.ra8_dmac1_start_repeat;
        pub const startBlock = d_dmac.ra8_dmac1_start_block;
        pub const setAddressMode = d_dmac.ra8_dmac1_set_address_mode;
        pub const attachHalfCompleteHandler = d_dmac.ra8_dmac1_attach_half_complete_handler;
        pub const attachCallback = d_dmac.ra8_dmac1_attach_callback;
        pub const dispatch = d_dmac.ra8_dmac1_dispatch;
        pub const dispatchHalf = d_dmac.ra8_dmac1_dispatch_half;
        pub const softwareTrigger = d_dmac.ra8_dmac1_software_trigger;
        pub const isActive = d_dmac.ra8_dmac1_is_active;
        pub const waitIdle = d_dmac.ra8_dmac1_wait_idle;
    };

    pub const dmaInit = dma_unit.ra8_dma_init;
    pub const dmaDeinit = dma_unit.ra8_dma_deinit;
    pub const dmaRequest = dma_unit.ra8_dma_request;
    pub const dmaRelease = dma_unit.ra8_dma_release;
    pub const dmaChannelIsBusy = dma_unit.ra8_dma_channel_is_busy;
    pub const dmaDispatchComplete = dma_unit.ra8_dma_dispatch_complete;
    pub const dmaFakePeekRequest = dma_unit.fakePeek;
    pub const modeDisablesDts = dmac_int.modeDisablesDts;
    pub const dmintExtraIrq = dmac_int.dmintExtraIrq;

    pub const dmac0 = struct {
        pub const start = d_dmac.ra8_dmac_start;
        pub const startTriggered = d_dmac.ra8_dmac_start_triggered;
        pub const stop = d_dmac.ra8_dmac_stop;
        pub const startRepeat = d_dmac.ra8_dmac_start_repeat;
        pub const startBlock = d_dmac.ra8_dmac_start_block;
        pub const setAddressMode = d_dmac.ra8_dmac_set_address_mode;
        pub const attachHalfCompleteHandler = d_dmac.ra8_dmac_attach_half_complete_handler;
        pub const attachCallback = d_dmac.ra8_dmac_attach_callback;
        pub const dispatch = d_dmac.ra8_dmac_dispatch;
        pub const dispatchHalf = d_dmac.ra8_dmac_dispatch_half;
        pub const softwareTrigger = d_dmac.ra8_dmac_software_trigger;
        pub const isActive = d_dmac.ra8_dmac_is_active;
        pub const waitIdle = d_dmac.ra8_dmac_wait_idle;
    };
};

pub const gpt = struct {
    const impl = @import("internal/gpt.zig");
    const d_gpt = @import("direct/gpt.zig");

    pub const Cfg = impl.Cfg;
    pub const PinCfg = impl.PinCfg;
    pub const PwmPinCfg = impl.PinCfg;
    pub const ThreePhaseCfg = impl.ThreePhaseCfg;
    pub const OpsCfg = impl.OpsCfg;
    pub const encodeOpscr = impl.encodeOpscr;
    pub const Mode = struct {
        pub const saw_pwm: u8 = 0;
        pub const saw_one_shot: u8 = 1;
    };
    pub const Prescaler = struct {
        pub const div_1: u8 = 0;
    };
    pub const Pin = struct {
        pub const a: u8 = 0;
    };
    pub const Ccr = struct {
        pub const a: u8 = 0;
    };
    pub const Polarity = struct {
        pub const active_high: u8 = 0;
        pub const active_low: u8 = 1;
    };
    pub const StopLevel = struct {
        pub const low: u8 = 0;
        pub const high: u8 = 1;
    };
    pub const Disable = struct {
        pub const none: u8 = 0;
    };
    pub const Status = struct {
        pub const ccra: u32 = 0x01;
        pub const overflow: u32 = 0x40;
    };
    pub const CapSrc = struct {
        pub const none: u32 = 0;
        pub const valid_mask: u32 = 0x01FF_FFFF;
    };
    pub fn sawCfg(mode: u8, period: u32) Cfg {
        return .{
            .mode = mode,
            .prescaler = 0,
            .period = period,
            .duty_a = 0,
            .duty_b = 0,
            .auto_start = false,
        };
    }

    pub const init = d_gpt.ra8_gpt_init;
    pub const deinit = d_gpt.ra8_gpt_deinit;
    pub const start = d_gpt.ra8_gpt_start;
    pub const stop = d_gpt.ra8_gpt_stop;
    pub const startFreeRun = d_gpt.ra8_gpt_start_free_run;
    pub const read = d_gpt.ra8_gpt_read;
    pub const setPeriod = d_gpt.ra8_gpt_set_period;
    pub const periodSet = d_gpt.ra8_gpt_period_set;
    pub const setDuty = d_gpt.ra8_gpt_set_duty;
    pub const dutyCycleSet = d_gpt.ra8_gpt_duty_cycle_set;
    pub const counterSet = d_gpt.ra8_gpt_counter_set;
    pub const getStatus = d_gpt.ra8_gpt_get_status;
    pub const clearStatus = d_gpt.ra8_gpt_clear_status;
    pub const attachHandler = d_gpt.ra8_gpt_attach_handler;
    pub const enterStop = d_gpt.ra8_gpt_enter_stop;
    pub const exitStop = d_gpt.ra8_gpt_exit_stop;
    pub const writeDma = d_gpt.ra8_gpt_write_dma;
    pub const readDma = d_gpt.ra8_gpt_read_dma;
    pub const captureConfigure = d_gpt.ra8_gpt_capture_configure;
    pub const captureRead = d_gpt.ra8_gpt_capture_read;
    pub const eventCountConfigure = d_gpt.ra8_gpt_event_count_configure;
    pub const pwmPinConfigure = d_gpt.ra8_gpt_pwm_pin_configure;
    pub const deadTimeSet = d_gpt.ra8_gpt_dead_time_set;
    pub const poegBind = d_gpt.ra8_gpt_poeg_bind;
    pub const threePhaseOpen = d_gpt.ra8_gpt_three_phase_open;
    pub const threePhaseSetDuty = d_gpt.ra8_gpt_three_phase_set_duty;
    pub const threePhaseClose = d_gpt.ra8_gpt_three_phase_close;
    pub const opsConfigure = d_gpt.ra8_gpt_ops_configure;
    pub const opsRead = d_gpt.ra8_gpt_ops_read;
    pub const odcEnableDll = d_gpt.ra8_gpt_odc_enable_dll;
    pub const odcDisableDll = d_gpt.ra8_gpt_odc_disable_dll;
    pub const odcSetDelay = d_gpt.ra8_gpt_odc_set_delay;
    pub const dispatchOvf = d_gpt.ra8_gpt_dispatch_ovf;
    pub const dispatchUnd = d_gpt.ra8_gpt_dispatch_und;
    pub const dispatchCcra = d_gpt.ra8_gpt_dispatch_ccra;
    pub const dispatchCcrb = d_gpt.ra8_gpt_dispatch_ccrb;
};

pub const i2c = struct {
    const cfg_unit = @import("i2c_config.zig");
    const xfer_unit = @import("i2c_xfer.zig");
    const tgt_unit = @import("i2c_target.zig");
    const clk_unit = @import("direct/i2c_clock.zig");
    const st_unit = @import("direct/i2c_status.zig");

    pub const Cfg = cfg_unit.Cfg;
    pub const PeripheralCfg = tgt_unit.Cfg;

    pub const init = cfg_unit.ra8_i2c_init;
    pub const deinit = cfg_unit.ra8_i2c_deinit;
    pub const setClock = clk_unit.ra8_i2c_set_clock;
    pub const getErrors = st_unit.ra8_i2c_get_errors;
    pub const clearErrors = st_unit.ra8_i2c_clear_errors;
    pub const write = xfer_unit.ra8_i2c_write;
    pub const read = xfer_unit.ra8_i2c_read;
    pub const transfer = xfer_unit.ra8_i2c_transfer;
    pub const scan = xfer_unit.ra8_i2c_scan;
    pub const peripheralInit = tgt_unit.ra8_i2c_peripheral_init;
    pub const peripheralDeinit = tgt_unit.ra8_i2c_peripheral_deinit;
    pub const peripheralPoll = tgt_unit.ra8_i2c_peripheral_poll;
    pub const peripheralReceive = tgt_unit.ra8_i2c_peripheral_receive;
    pub const peripheralTransmit = tgt_unit.ra8_i2c_peripheral_transmit;
    pub const peripheralAttachHandler = tgt_unit.ra8_i2c_peripheral_attach_handler;
    pub const peripheralDispatch = tgt_unit.ra8_i2c_peripheral_dispatch;
    pub const targetDrainRx = tgt_unit.targetDrainRx;
    pub const targetPeripheralPollDone = tgt_unit.peripheralPollDone;
    pub const targetPeripheralRxContinue = tgt_unit.peripheralRxContinue;
    pub const targetPeripheralTxContinue = tgt_unit.peripheralTxContinue;
    pub const targetPeripheralTxDone = tgt_unit.peripheralTxDone;
    pub fn clkInvalid(bus_hz: u32, pclk_hz: u32) bool {
        return bus_hz == 0 or pclk_hz == 0;
    }
};

pub const spi = struct {
    const impl = @import("internal/spi_b_setup.zig");
    const d_setup = @import("direct/spi_b_setup.zig");
    const d_clk = @import("direct/spi_b_clock.zig");
    const d_xfer = @import("direct/spi_b_xfer.zig");
    const d_dma = @import("direct/spi_b_dma.zig");
    const d_ev = @import("direct/spi_b_events.zig");
    const d_tgt = @import("direct/spi_b_target.zig");

    pub const Cfg = impl.Cfg;

    pub const init = d_setup.ra8_spi_init;
    pub const deinit = d_setup.ra8_spi_deinit;
    pub const controllerInit = d_setup.ra8_spi_controller_init;
    pub const setClock = d_clk.ra8_spi_set_clock;
    pub const getErrors = d_clk.ra8_spi_get_errors;
    pub const clearErrors = d_clk.ra8_spi_clear_errors;
    pub const xfer8 = d_xfer.ra8_spi_xfer8;
    pub const write = d_xfer.ra8_spi_write;
    pub const read = d_xfer.ra8_spi_read;
    pub const writeRead = d_xfer.ra8_spi_write_read;
    pub const writeDma = d_dma.ra8_spi_write_dma;
    pub const readDma = d_dma.ra8_spi_read_dma;
    pub const attachTransferHandler = d_ev.ra8_spi_attach_transfer_handler;
    pub const enterStop = d_ev.ra8_spi_enter_stop;
    pub const exitStop = d_ev.ra8_spi_exit_stop;
    pub const dispatchSpti = d_ev.ra8_spi_dispatch_spti;
    pub const dispatchSpri = d_ev.ra8_spi_dispatch_spri;
    pub const dispatchSpei = d_ev.ra8_spi_dispatch_spei;
    pub const targetInit = d_tgt.ra8_spi_b_target_init;
    pub const targetXfer = d_tgt.ra8_spi_b_target_xfer;
};

pub const sci = struct {
    const impl = @import("internal/sci_cfg.zig");
    const d_sci = @import("direct/sci.zig");
    const d_cfg = @import("direct/sci_cfg.zig");
    const d_ctl = @import("direct/sci_ctl.zig");
    const d_dma = @import("direct/sci_dma_isr.zig");

    pub const Cfg = impl.Cfg;

    pub const init = d_sci.ra8_sci_init;
    pub const deinit = d_sci.ra8_sci_deinit;
    pub const putcPolling = d_sci.ra8_sci_putc_polling;
    pub const getcPolling = d_sci.ra8_sci_getc_polling;
    pub const writePolling = d_sci.ra8_sci_write_polling;
    pub const flush = d_sci.ra8_sci_flush;
    pub const setBaud = d_sci.ra8_sci_set_baud;
    pub const baudCalculate = d_cfg.ra8_sci_baud_calculate;
    pub const write = d_sci.ra8_sci_write;
    pub const read = d_sci.ra8_sci_read;
    pub const abort = d_sci.ra8_sci_abort;
    pub const readStop = d_sci.ra8_sci_read_stop;
    pub const receiveSuspend = d_sci.ra8_sci_receive_suspend;
    pub const receiveResume = d_sci.ra8_sci_receive_resume;
    pub const attachRxHandler = d_ctl.ra8_sci_attach_rx_handler;
    pub const attachTxHandler = d_ctl.ra8_sci_attach_tx_handler;
    pub const getErrors = d_ctl.ra8_sci_get_errors;
    pub const clearErrors = d_ctl.ra8_sci_clear_errors;
    pub const enterStop = d_ctl.ra8_sci_enter_stop;
    pub const exitStop = d_ctl.ra8_sci_exit_stop;
    pub const writeDma = d_dma.ra8_sci_write_dma;
    pub const readDma = d_dma.ra8_sci_read_dma;
    pub const dispatchTxi = d_dma.ra8_sci_dispatch_txi;
    pub const dispatchRxi = d_dma.ra8_sci_dispatch_rxi;
    pub const dispatchEri = d_dma.ra8_sci_dispatch_eri;
    pub const lin = struct {
        const d_lin = @import("direct/sci_lin.zig");
        pub const Cfg = @import("internal/sci_lin.zig").Cfg;
        pub const init = d_lin.ra8_sci_lin_init;
        pub const deinit = d_lin.ra8_sci_lin_deinit;
        pub const sendBreak = d_lin.ra8_sci_lin_send_break;
        pub const sendHeader = d_lin.ra8_sci_lin_send_header;
        pub const sendResponse = d_lin.ra8_sci_lin_send_response;
        pub const recvHeader = d_lin.ra8_sci_lin_recv_header;
        pub const recvResponse = d_lin.ra8_sci_lin_recv_response;
        pub const checksum = d_lin.ra8_sci_lin_checksum;
        pub const checkHeader = d_lin.ra8_sci_lin_check_header;
        pub const checkResponse = d_lin.ra8_sci_lin_check_response;
        pub const breakDetected = d_lin.ra8_sci_lin_break_detected;
        pub const clearStatus = d_lin.ra8_sci_lin_clear_status;
        pub const pid = d_lin.ra8_sci_lin_pid;
        pub const readResponse = d_lin.ra8_sci_lin_read_response;
        pub const waitBreak = d_lin.ra8_sci_lin_wait_break;
    };
};

pub const sci_spi = struct {
    const d_ss = @import("direct/sci_spi.zig");
    const ss_impl = @import("internal/sci_spi.zig");

    pub const Mode = enum(u8) {
        cpol0_cpha0 = 0,
        cpol0_cpha1 = 1,
        cpol1_cpha0 = 2,
        cpol1_cpha1 = 3,
    };
    pub const Cfg = extern struct {
        baud_hz: u32 = 0,
        pclk_hz: u32 = 0,
        mode: Mode = .cpol0_cpha0,
        lsb_first: bool = false,
    };
    pub const RawCfg = ss_impl.Cfg;

    pub fn init(channel: u8, cfg: ?*const Cfg) Err {
        const c = cfg orelse return d_ss.ra8_sci_spi_init(channel, null);
        const raw: ss_impl.Cfg = .{
            .baud_hz = c.baud_hz,
            .pclk_hz = c.pclk_hz,
            .mode = @backingInt(c.mode),
            .lsb_first = c.lsb_first,
        };
        return d_ss.ra8_sci_spi_init(channel, &raw);
    }
    pub const initRaw = d_ss.ra8_sci_spi_init;
    pub const deinit = d_ss.ra8_sci_spi_deinit;
    pub const setClock = d_ss.ra8_sci_spi_set_clock;
    pub const xfer8 = d_ss.ra8_sci_spi_xfer8;
    pub const xfer = d_ss.ra8_sci_spi_xfer;
};

pub const pfs = struct {
    const d_gpio = @import("direct/gpio.zig");
    const d_pins = @import("direct/gpio_pins.zig");

    pub const PinInterface = d_gpio.PinInterface;
    pub const PeripheralOpts = d_gpio.PeripheralOpts;
    pub const routePeripheral = d_gpio.ra8_pfs_route_peripheral;
    pub const routePeripheralEx = d_gpio.ra8_pfs_route_peripheral_ex;
    pub const setPeripheralEx = d_gpio.ra8_pfs_set_peripheral_ex;
    pub const setAnalog = d_gpio.ra8_pfs_set_analog;
    pub const setDriveStrength = d_pins.ra8_pfs_set_drive_strength;
};

pub const icu = struct {
    const impl = @import("internal/icu.zig");
    const d_icu = @import("direct/icu.zig");

    pub const Cfg = impl.Cfg;
    pub const intselrAddr = d_icu.intselrAddr;
    pub const init = d_icu.ra8_icu_init;
    pub const configureIrqPin = d_icu.ra8_icu_configure_irq_pin;
    pub const readIrqcr = d_icu.ra8_icu_read_irqcr;
    pub const nmiEnable = d_icu.ra8_icu_nmi_enable;
    pub const nmiDisable = d_icu.ra8_icu_nmi_disable;
    pub const nmiClear = d_icu.ra8_icu_nmi_clear;
    pub const nmiStatus = d_icu.ra8_icu_nmi_status;
    pub const routeEventToCpu1 = d_icu.ra8_icu_route_event_to_cpu1;
    pub const routeEventToCpu0 = d_icu.ra8_icu_route_event_to_cpu0;
    pub const eventIsRoutedToCpu1 = d_icu.ra8_icu_event_is_routed_to_cpu1;
};

pub const sdhi = struct {
    const d_sdhi = @import("direct/sdhi.zig");

    pub const init = d_sdhi.ra8_sdhi_init;
    pub const deinit = d_sdhi.ra8_sdhi_deinit;
    pub const sendCommand = d_sdhi.ra8_sdhi_send_command;
    pub const setClock = d_sdhi.ra8_sdhi_set_clock;
    pub const setBusWidth = d_sdhi.ra8_sdhi_set_bus_width;
    pub const setBusWidth4Bit = d_sdhi.ra8_sdhi_set_bus_width_4bit;
    pub const setBusWidth8Bit = d_sdhi.ra8_sdhi_set_bus_width_8bit;
    pub const getStatus = d_sdhi.ra8_sdhi_get_status;
    pub const clearStatus = d_sdhi.ra8_sdhi_clear_status;
    pub const attachHandler = d_sdhi.ra8_sdhi_attach_handler;
    pub const dispatch = d_sdhi.ra8_sdhi_dispatch;
    pub const enterStop = d_sdhi.ra8_sdhi_enter_stop;
    pub const exitStop = d_sdhi.ra8_sdhi_exit_stop;
    pub const readBlock = d_sdhi.ra8_sdhi_read_block;
    pub const writeBlock = d_sdhi.ra8_sdhi_write_block;
    pub const attachDma = d_sdhi.ra8_sdhi_attach_dma;
};

pub const ssie = struct {
    const impl = @import("internal/ssie.zig");
    const stream_impl = @import("internal/ssie_stream.zig");
    const unit = @import("ssie.zig");
    const stream_unit = @import("ssie_stream.zig");

    pub const Cfg = impl.Cfg;
    pub const Status = impl.Status;
    pub const EventFn = impl.EventFn;
    pub const DmaCfg = stream_impl.DmaCfg;

    pub const init = unit.ra8_ssie_init;
    pub const deinit = unit.ra8_ssie_deinit;
    pub const start = unit.ra8_ssie_start;
    pub const stop = unit.ra8_ssie_stop;
    pub const startRecovery = unit.ra8_ssie_start_recovery;
    pub const mute = unit.ra8_ssie_mute;
    pub const setThresholds = unit.ra8_ssie_set_thresholds;
    pub const setFifoThreshold = unit.ra8_ssie_set_thresholds;
    pub const writeSample = unit.ra8_ssie_write_sample;
    pub const readSample = unit.ra8_ssie_read_sample;
    pub const writeBuffer = unit.ra8_ssie_write_buffer;
    pub const readBuffer = unit.ra8_ssie_read_buffer;
    pub const getStatus = unit.ra8_ssie_get_status;
    pub const clearStatus = unit.ra8_ssie_clear_status;
    pub const setIrqEnable = unit.ra8_ssie_set_irq_enable;
    pub const attachHandler = unit.ra8_ssie_attach_handler;
    pub const dispatch = unit.ra8_ssie_dispatch;
    pub const enterStop = unit.ra8_ssie_enter_stop;
    pub const exitStop = unit.ra8_ssie_exit_stop;
    pub const attachDma = stream_unit.ra8_ssie_attach_dma;
    pub const detachDma = stream_unit.ra8_ssie_detach_dma;
    pub const attachDmaPair = stream_unit.ra8_ssie_attach_dma_pair;
    pub const sendIso = stream_unit.ra8_ssie_send_iso;
    pub const recvIso = stream_unit.ra8_ssie_recv_iso;
};

pub const vin = struct {
    const impl = @import("internal/vin.zig");
    const unit = @import("vin.zig");

    pub const Config = impl.Config;
    pub const Preclip = impl.Preclip;
    pub const UdsScale = impl.UdsScale;
    pub const UdsCtrl = impl.UdsCtrl;
    pub const YcToRgb = impl.YcToRgb;
    pub const RgbToYcChan = impl.RgbToYcChan;
    pub const DataMode = impl.DataMode;
    pub const CsiInput = impl.CsiInput;
    pub const FieldDetect = impl.FieldDetect;
    pub const ModuleStatus = impl.ModuleStatus;
    pub const EventFn = impl.EventFn;
    pub const FrameFn = impl.FrameFn;

    pub const init = unit.ra8_vin_init;
    pub const deinit = unit.ra8_vin_deinit;
    pub const reset = unit.ra8_vin_reset;
    pub const captureArm = unit.ra8_vin_capture_arm;
    pub const captureDisarm = unit.ra8_vin_capture_disarm;
    pub const captureStart = unit.ra8_vin_capture_start;
    pub const captureStop = unit.ra8_vin_capture_stop;
    pub const setWindow = unit.ra8_vin_set_window;
    pub const setPreclip = unit.ra8_vin_set_preclip;
    pub const setUdsScale = unit.ra8_vin_set_uds_scale;
    pub const setUdsPassband = unit.ra8_vin_set_uds_passband;
    pub const setUdsClip = unit.ra8_vin_set_uds_clip;
    pub const setUdsCtrl = unit.ra8_vin_set_uds_ctrl;
    pub const enableScaling = unit.ra8_vin_enable_scaling;
    pub const lutProgram = unit.ra8_vin_lut_program;
    pub const setYcToRgb = unit.ra8_vin_set_yc_to_rgb;
    pub const setRgbToYc = unit.ra8_vin_set_rgb_to_yc;
    pub const setDithering = unit.ra8_vin_set_dithering;
    pub const setYuv444Mode = unit.ra8_vin_set_yuv444_mode;
    pub const setInterlaceMode = unit.ra8_vin_set_interlace_mode;
    pub const setDataMode = unit.ra8_vin_set_data_mode;
    pub const setCsiInput = unit.ra8_vin_set_csi_input;
    pub const setFieldDetect = unit.ra8_vin_set_field_detect;
    pub const setFramebuffers = unit.ra8_vin_set_framebuffers;
    pub const setUvOffset = unit.ra8_vin_set_uv_offset;
    pub const getStatus = unit.ra8_vin_get_status;
    pub const clearStatus = unit.ra8_vin_clear_status;
    pub const getModuleStatus = unit.ra8_vin_get_module_status;
    pub const getLineCount = unit.ra8_vin_get_line_count;
    pub const getActiveBuffer = unit.ra8_vin_get_active_buffer;
    pub const setInterruptEnable = unit.ra8_vin_set_interrupt_enable;
    pub const setScanlineCompare = unit.ra8_vin_set_scanline_compare;
    pub const attachHandler = unit.ra8_vin_attach_handler;
    pub const attachFrameHandler = unit.ra8_vin_attach_frame_handler;
    pub const dispatch = unit.ra8_vin_dispatch;
    pub const enterStop = unit.ra8_vin_enter_stop;
    pub const exitStop = unit.ra8_vin_exit_stop;
};

pub const adc = struct {
    const impl = @import("internal/adc.zig");
    const d_adc = @import("direct/adc.zig");
    const d_diag = @import("direct/adc_selfdiag.zig");
    const d_exit = @import("direct/exit_stop.zig");

    pub const AdcCfg = impl.AdcCfg;
    pub const Cfg = impl.AdcCfg;
    pub const ScanGroupCfg = impl.ScanGroupCfg;
    pub const CompleteFn = impl.CompleteFn;
    pub const PgaGain = impl.PgaGain;

    pub const init = d_adc.ra8_adc_init;
    pub const initConfigured = d_adc.ra8_adc_init_configured;
    pub const deinit = d_adc.ra8_adc_deinit;
    pub const readChannel = d_adc.ra8_adc_read_channel;
    pub const setResolution = d_adc.ra8_adc_set_resolution;
    pub const getStatus = d_adc.ra8_adc_get_status;
    pub const clearStatus = d_adc.ra8_adc_clear_status;
    pub const attachHandler = d_adc.ra8_adc_attach_handler;
    pub const enterStop = d_adc.ra8_adc_enter_stop;
    pub const exitStop = d_exit.ra8_adc_exit_stop;
    pub const dispatchCnvEnd = d_adc.ra8_adc_dispatch_cnv_end;
    pub const configureScanGroup = d_adc.ra8_adc_configure_scan_group;
    pub const startGroup = d_adc.ra8_adc_start_group;
    pub const stopGroup = d_adc.ra8_adc_stop_group;
    pub const readGroupResults = d_adc.ra8_adc_read_group_results;
    pub const setContinuousScan = d_adc.ra8_adc_set_continuous_scan;
    pub const setCompareWindow = d_adc.ra8_adc_set_compare_window;
    pub const setOversampling = d_adc.ra8_adc_set_oversampling;
    pub const selfDiagnose = d_diag.ra8_adc_self_diagnose;
    pub const readInternalChannel = d_diag.ra8_adc_read_internal_channel;
};

pub const wdt = struct {
    const d_ctrl = @import("direct/wdt_ctrl.zig");
    pub const OfsDecoded = @import("internal/wdt_ofs.zig").Decoded;
    const d_ofs = @import("direct/wdt_ofs.zig");
    const d_subs = @import("direct/wdt_subs.zig");
    const d_timing = @import("direct/wdt_timing.zig");

    pub const Cfg = d_ctrl.Cfg;

    pub const init = d_ctrl.ra8_wdt_init;
    pub const initFor = d_ctrl.ra8_wdt_init_for;
    pub const deinit = d_subs.ra8_wdt_deinit;
    pub const refreshDeferred = d_ctrl.ra8_wdt_refresh_deferred;
    pub const refreshFor = d_ctrl.ra8_wdt_refresh_for;
    pub const getStatus = d_ctrl.ra8_wdt_get_status;
    pub const getStatusFor = d_ctrl.ra8_wdt_get_status_for;
    pub const clearStatus = d_ctrl.ra8_wdt_clear_status;
    pub const clearStatusFor = d_ctrl.ra8_wdt_clear_status_for;
    pub const clearStatusBlocking = d_ctrl.ra8_wdt_clear_status_blocking;
    pub const clearStatusBlockingFor = d_ctrl.ra8_wdt_clear_status_blocking_for;
    pub const getCounter = d_ctrl.ra8_wdt_get_counter;
    pub const getCounterFor = d_ctrl.ra8_wdt_get_counter_for;
    pub const ofsReaderSet = d_ofs.ra8_wdt_ofs_reader_set;
    pub const ofsGet = d_ofs.ra8_wdt_ofs_get;
    pub const attachHandler = d_subs.ra8_wdt_attach_handler;
    pub const subscribe = d_subs.ra8_wdt_subscribe;
    pub const unsubscribe = d_subs.ra8_wdt_unsubscribe;
    pub const subscriberCount = d_subs.ra8_wdt_subscriber_count;
    pub const dispatch = d_subs.ra8_wdt_dispatch;
    pub const installNmi = d_subs.ra8_wdt_install_nmi;
    pub const uninstallNmi = d_subs.ra8_wdt_uninstall_nmi;
    pub const enterStop = d_subs.ra8_wdt_enter_stop;
    pub const exitStop = d_subs.ra8_wdt_exit_stop;
    pub const timeoutCyclesGet = d_timing.ra8_wdt_timeout_cycles_get;
    pub const pclkbDivisor = d_timing.ra8_wdt_pclkb_divisor;
    pub const totalPclkbCycles = d_timing.ra8_wdt_total_pclkb_cycles;
};

pub const iwdt = struct {
    const impl = @import("internal/iwdt.zig");
    const d_iwdt = @import("direct/iwdt.zig");

    pub const EventFn = impl.EventFn;
    pub const init = d_iwdt.ra8_iwdt_init;
    pub const refreshDeferred = d_iwdt.ra8_iwdt_refresh_deferred;
    pub const getStatus = d_iwdt.ra8_iwdt_get_status;
    pub const clearStatus = d_iwdt.ra8_iwdt_clear_status;
    pub const getCounter = d_iwdt.ra8_iwdt_get_counter;
    pub const attachHandler = d_iwdt.ra8_iwdt_attach_handler;
    pub const dispatch = d_iwdt.ra8_iwdt_dispatch;
};

pub const dual_core = struct {
    const unit = @import("dual_core.zig");

    pub const release = unit.ra8_cpu1_release;
    pub const halt = unit.ra8_cpu1_halt;
    pub const isRunning = unit.ra8_cpu1_is_running;
    pub const actcsrTestKey = unit.actcsrTestKey;
};

const eth_api = @import("zig_api/eth.zig");

pub const eth = struct {
    pub const PhyLink = @import("internal/ether_phy.zig").Link;
    pub const coma = eth_api.coma;
    pub const gptp = eth_api.gptp;
    pub const mfwd = eth_api.mfwd;
    const impl = @import("internal/eth.zig");
    const rmac_impl = @import("internal/rmac.zig");
    const etha_impl = @import("internal/etha_life.zig");
    pub const Cfg = impl.Cfg;
    pub const Link = impl.Link;
    pub const Stats = impl.Stats;
    pub const RmacConfig = rmac_impl.Config;
    pub const EthaConfig = etha_impl.Config;
    pub const EventFn = *const fn (ctx: ?*anyopaque, event: u32) void;
    pub const exitStop = @import("direct/exit_stop.zig").ra8_eth_exit_stop;
    pub const testInjectRx = @import("eth_core.zig").testInjectRx;
};

pub const glcdc = struct {
    const impl = @import("internal/glcdc.zig");
    const layer_impl = @import("internal/glcdc_layer.zig");
    const d_glcdc = @import("direct/glcdc.zig");
    const d_gamma = @import("direct/glcdc_gamma.zig");
    const d_layer = @import("direct/glcdc_layer.zig");
    const d_exit = @import("direct/exit_stop.zig");

    pub const Timing = impl.Timing;
    pub const Config = impl.Config;
    pub const EventFn = impl.EventFn;
    pub const Layer2Cfg = layer_impl.Layer2Cfg;

    pub const init = d_glcdc.ra8_glcdc_init;
    pub const start = d_glcdc.ra8_glcdc_start;
    pub const deinit = d_glcdc.ra8_glcdc_deinit;
    pub const setDithering = d_glcdc.ra8_glcdc_set_dithering;
    pub const setBrightness = d_glcdc.ra8_glcdc_set_brightness;
    pub const setContrast = d_glcdc.ra8_glcdc_set_contrast;
    pub const getStatus = d_glcdc.ra8_glcdc_get_status;
    pub const clearStatus = d_glcdc.ra8_glcdc_clear_status;
    pub const attachHandler = d_glcdc.ra8_glcdc_attach_handler;
    pub const dispatch = d_glcdc.ra8_glcdc_dispatch;
    pub const enterStop = d_glcdc.ra8_glcdc_enter_stop;
    pub const exitStop = d_exit.ra8_glcdc_exit_stop;
    pub const setGamma = d_gamma.ra8_glcdc_set_gamma;
    pub const gammaEnable = d_gamma.ra8_glcdc_gamma_enable;
    pub const setLayer2 = d_layer.ra8_glcdc_set_layer2;
    pub const setBlend = d_layer.ra8_glcdc_set_blend;
    pub const setBackgroundColor = d_layer.ra8_glcdc_set_background_color;
    pub const layer1Show = d_layer.ra8_glcdc_layer1_show;
    pub const layer2ChromaKeyEnable = d_layer.ra8_glcdc_layer2_chroma_key_enable;
    pub const layer2Show = d_layer.ra8_glcdc_layer2_show;
    pub const setClutDoubleBuffered = d_layer.ra8_glcdc_set_clut_double_buffered;
};

pub const pdm = struct {
    const impl = @import("internal/pdm.zig");
    const unit = @import("pdm.zig");
    pub const Config = impl.Config;
    pub const DataFn = impl.DataFn;
    pub const StreamFn = *const fn (ctx: ?*anyopaque, samples: [*]const i32, count: u32) void;
    pub const init = unit.ra8_pdm_init;
    pub const deinit = unit.ra8_pdm_deinit;
    pub const configure = unit.ra8_pdm_configure;
    pub const start = unit.ra8_pdm_start;
    pub const readEnable = unit.ra8_pdm_read_enable;
    pub const read = unit.ra8_pdm_read;
    pub const streamEnable = unit.ra8_pdm_stream_enable;
    pub const streamDisable = unit.ra8_pdm_stream_disable;
    pub const stop = unit.ra8_pdm_stop;
};

pub const sau = struct {
    const impl = @import("internal/sau.zig");
    const d_sau = @import("direct/sau.zig");
    pub const Region = impl.Region;
    pub const Cfg = impl.Cfg;
    pub const configure = d_sau.ra8_sau_configure;
    pub const setRegion = d_sau.ra8_sau_set_region;
    pub const enable = d_sau.ra8_sau_enable;
    pub const disable = d_sau.ra8_sau_disable;
    pub const isEnabled = d_sau.ra8_sau_is_enabled;
    pub const regionCount = d_sau.ra8_sau_region_count;
    pub const bootMap = d_sau.ra8_sau_boot_map;
    pub const applyBootMap = d_sau.ra8_sau_apply_boot_map;
};

pub const FakeMmioHooks = hal_common.FakeMmioHooks;
pub const setFakeMmioHooks = hal_common.setFakeMmioHooks;
pub const waitEval = hal_common.waitEval;

pub const audio = @import("zig_api/audio.zig");
pub const camera = @import("zig_api/camera.zig");
pub const fpu = struct {
    pub const dpMadd = @import("fpu_probe.zig").ra8_fpu_dp_madd;
};
pub const hw = struct {
    pub const dsb = hal_common.dsb;
    pub const isb = hal_common.isb;
    pub const scbSetVtor = hal_common.scbSetVtor;
};
pub const layer3_switch = @import("zig_api/layer3_switch.zig");
pub const smbus = @import("zig_api/smbus.zig");

pub const bkup = @import("zig_api/bkup.zig");
pub const bscan = @import("zig_api/bscan.zig");
pub const cac = @import("zig_api/cac.zig");
pub const cnecc = @import("zig_api/cnecc.zig");
pub const dotf = @import("zig_api/dotf.zig");
pub const drw = @import("zig_api/drw.zig");
pub const dtc = @import("zig_api/dtc.zig");
pub const eth_gwca = @import("zig_api/eth_gwca.zig");
pub const etha = @import("zig_api/etha.zig");
pub const flash = @import("zig_api/flash.zig");
pub const lvd = @import("zig_api/lvd.zig");
pub const sys = @import("zig_api/sys.zig");
pub const usb = @import("zig_api/usb.zig");
pub const i3c = @import("zig_api/i3c.zig");
pub const ipc = @import("zig_api/ipc.zig");
pub const lpm = @import("zig_api/lpm.zig");
pub const mipi = @import("zig_api/mipi.zig");
pub const rsip = @import("zig_api/rsip.zig");

pub const acmphs = @import("zig_api/acmphs.zig");
pub const acmplp = regs.acmplp;
pub const adc_b = adc;
pub const agt = @import("zig_api/agt.zig");
pub const canfd = @import("zig_api/canfd.zig");
pub const ceu = @import("zig_api/ceu.zig");
pub const cgc = @import("zig_api/cgc.zig");
pub const crc = @import("zig_api/crc.zig");
pub const dac_b = @import("zig_api/dac_b.zig");
pub const dac12 = regs.dac12;
pub const dlm = @import("zig_api/dlm.zig");
pub const doc = @import("zig_api/doc.zig");
pub const elc = @import("zig_api/elc.zig");
pub const ether = @import("zig_api/ether.zig");
pub const i3c_i2c = @import("zig_api/i3c_i2c.zig");
pub const mipi_csi = @import("zig_api/mipi_csi.zig");
pub const mipi_dsi = @import("zig_api/mipi_dsi.zig");
pub const mipi_phy = @import("zig_api/mipi_phy.zig");
pub const mpu = @import("zig_api/mpu.zig");
pub const mrms = @import("zig_api/mrms.zig");
pub const mstp = @import("zig_api/mstp.zig");
pub const npu = @import("zig_api/npu.zig");
pub const ospi = @import("zig_api/ospi.zig");
pub const pdg = @import("zig_api/pdg.zig");
pub const poeg = @import("zig_api/poeg.zig");
pub const port = gpio;
pub const reset = @import("zig_api/reset.zig");
pub const rmac = @import("zig_api/rmac.zig");
pub const rtc = @import("zig_api/rtc.zig");
pub const sdramc = @import("zig_api/sdramc.zig");
pub const sram = @import("zig_api/sram.zig");
pub const system = @import("zig_api/system.zig");
pub const pwr = system.pwr;
pub const cache = system.cache;
pub const prcr = system.prcr;
pub const tsn = @import("zig_api/tsn.zig");
pub const ulpt = @import("zig_api/ulpt.zig");
pub const vreg = @import("zig_api/vreg.zig");

pub const isr = struct {
    const unit = @import("isr.zig");
    pub const Handler = @import("internal/isr.zig").Handler;
    pub const init = unit.ra8_isr_init;
    const globals_unit = @import("isr_globals.zig");
    pub const enableGlobals = globals_unit.ra8_isr_globals_enable;
    pub const disableGlobals = globals_unit.ra8_isr_globals_disable;
    pub const register = unit.ra8_isr_register;
    pub const unregister = unit.ra8_isr_unregister;
    pub const setPriority = unit.ra8_isr_set_priority;
    pub const setDtc = unit.ra8_isr_set_dtc;
    pub const dispatch = unit.ra8_isr_dispatch;
    pub const lookupSlot = unit.ra8_isr_lookup_slot;
};

pub const rmpu = @import("internal/rmpu.zig");
pub const bus = @import("internal/bus.zig");
pub const cache_m33 = @import("internal/cache_m33.zig");
pub const tcm = @import("internal/tcm.zig");
pub const cpu_ocd = @import("internal/cpu_ocd.zig");
pub const periph_dma = struct {
    const impl = @import("internal/periph_dma.zig");
    const d_dmac = @import("direct/dmac.zig");

    pub const ok = impl.ok;
    pub const invalid_arg = impl.invalid_arg;
    pub const invalid_state = impl.invalid_state;
    pub const Peripheral = impl.Peripheral;
    pub const TransferSize = impl.TransferSize;
    pub const Direction = impl.Direction;
    pub const Endpoint = impl.Endpoint;
    pub const endpointFor = impl.endpointFor;
    pub const TransferPlan = impl.TransferPlan;
    pub const buildPlan = impl.buildPlan;
    pub const toDmacConfig = impl.toDmacConfig;
    pub const startTransfer = impl.startTransfer;

    /// Default MMIO + DMAC0/DMAC1 hardware binder for `startTransfer`.
    pub const DefaultHw = struct {
        pub fn writePeriph32(_: DefaultHw, addr: usize, val: u32) void {
            mmio.AbsMmio.write32(.{}, addr, val);
        }

        pub fn configureAndStartDmac(_: DefaultHw, plan: TransferPlan) u16 {
            const cfg = impl.toDmacConfig(plan);
            return d_dmac.ra8_dmac_any_start_triggered(plan.dmac_channel, &cfg, plan.elc_event);
        }
    };

    pub fn defaultHw() DefaultHw {
        return .{};
    }

    pub fn startTransferHw(plan: TransferPlan) u16 {
        return impl.startTransfer(defaultHw(), plan);
    }
};
pub const faci = @import("internal/faci.zig");
pub const sci_classic = @import("internal/sci_classic.zig");
pub const adc12 = @import("internal/adc12.zig");
pub const etherc0 = @import("internal/etherc0.zig");
pub const tfu = @import("internal/tfu.zig");
pub const fcache = @import("internal/fcache.zig");
pub const soc = struct {
    pub const faci = @import("direct/faci.zig");
    pub const sci_classic = @import("direct/sci_classic.zig");
    pub const adc12 = @import("direct/adc12.zig");
    pub const etherc0 = @import("direct/etherc0.zig");
    pub const tfu = @import("direct/tfu.zig");
    pub const fcache = @import("direct/fcache.zig");
    pub const bus = @import("direct/bus.zig");
    pub const cpu_ocd = @import("direct/cpu_ocd.zig");
};

test "ra8_hal exposes typed convenience facades and default MMIO binders" {
    const Self = @This();
    inline for (.{
        "gpio", "i2c",   "spi",  "sci",  "gpt",       "dmac",
        "icu",  "sdhi",  "ssie", "vin",  "adc",       "wdt",
        "iwdt", "glcdc", "drw",  "bkup", "dual_core", "flash",
    }) |ns| {
        try std.testing.expect(@hasDecl(Self, ns));
    }

    try std.testing.expectEqual(@as(?usize, 0x4000_A400), dmac.channelAddr(8));
    try std.testing.expectEqual(@as(?usize, 0x4000_A880), dmac.dmastAddr(8));
    try std.testing.expectEqual(@as(?usize, 0x4000_C2A0), dmac.delsrAddr(8));
    try std.testing.expectEqual(@as(?usize, 0x4000_6058), icu.intselrAddr(0x0C1));
    try std.testing.expect(@hasDecl(gpio, "portWriteMasked"));
    try std.testing.expect(@hasDecl(gpio, "pfsSetAnalog"));
    try std.testing.expect(@hasDecl(gpio, "pfsSetPeripheralEx"));
    try std.testing.expect(@hasDecl(gpt, "opsConfigure"));
    try std.testing.expect(@hasDecl(gpt, "odcEnableDll"));
    try std.testing.expect(@hasDecl(gpt, "odcSetDelay"));

    try std.testing.expect(@hasDecl(i2c, "init") and @hasDecl(i2c, "transfer"));
    try std.testing.expect(@hasDecl(spi, "init") and @hasDecl(spi, "writeRead"));
    try std.testing.expect(@hasDecl(sci, "init") and @hasDecl(sci, "writePolling"));
    try std.testing.expect(@hasDecl(sdhi, "init") and @hasDecl(sdhi, "readBlock"));
    try std.testing.expect(@hasDecl(ssie, "init") and @hasDecl(ssie, "writeBuffer"));
    try std.testing.expect(@hasDecl(vin, "init") and @hasDecl(vin, "captureStart"));
    try std.testing.expect(@hasDecl(adc, "init") and @hasDecl(adc, "readChannel"));
    try std.testing.expect(@hasDecl(wdt, "init") and @hasDecl(wdt, "refreshDeferred"));
    try std.testing.expect(@hasDecl(iwdt, "init") and @hasDecl(iwdt, "refreshDeferred"));
    try std.testing.expect(@hasDecl(glcdc, "init") and @hasDecl(glcdc, "layer1Show"));
    try std.testing.expect(@hasDecl(drw, "init") and @hasDecl(drw, "fillRect"));
    try std.testing.expect(@hasDecl(bkup, "init") and @hasDecl(bkup, "writeWord"));
    try std.testing.expect(@hasDecl(dual_core, "release") and @hasDecl(dual_core, "halt"));
    try std.testing.expect(@hasDecl(flash, "init") and @hasDecl(flash, "writeBlock"));

    try std.testing.expect(@hasDecl(periph_dma, "DefaultHw") and @hasDecl(periph_dma, "startTransferHw"));
    try std.testing.expect(@hasDecl(cache_m33, "DefaultHw") and @hasDecl(cache_m33, "enableAllHw"));
    try std.testing.expect(@hasDecl(tcm, "DefaultHw") and @hasDecl(tcm, "setWaitStatesHw"));
    try std.testing.expect(@hasDecl(rmpu, "DefaultHw") and @hasDecl(rmpu, "configureRegionHw"));

    try std.testing.expect(@hasDecl(dmac, "startTriggered"));
    try std.testing.expect(@hasDecl(dmac, "stop"));
    try std.testing.expect(@hasDecl(icu, "routeEventToCpu1"));
    try std.testing.expect(@hasDecl(gpio, "portWriteMasked"));
    try std.testing.expect(@hasDecl(pfs, "setAnalog"));
    try std.testing.expect(@hasDecl(pfs, "setPeripheralEx"));
    try std.testing.expect(@hasDecl(gpt, "opsConfigure"));
    try std.testing.expect(@hasDecl(gpt, "odcSetDelay"));

    // Force semantic analysis of every facade decl and run direct unit tests
    std.testing.refAllDecls(gpio);
    std.testing.refAllDecls(pfs);
    std.testing.refAllDecls(i2c);
    std.testing.refAllDecls(spi);
    std.testing.refAllDecls(sci);
    std.testing.refAllDecls(sci_spi);
    std.testing.refAllDecls(gpt);
    std.testing.refAllDecls(dmac);
    std.testing.refAllDecls(icu);
    std.testing.refAllDecls(sdhi);
    std.testing.refAllDecls(ssie);
    std.testing.refAllDecls(vin);
    std.testing.refAllDecls(adc);
    std.testing.refAllDecls(wdt);
    std.testing.refAllDecls(iwdt);
    std.testing.refAllDecls(glcdc);
    std.testing.refAllDecls(drw);
    std.testing.refAllDecls(bkup);
    std.testing.refAllDecls(dual_core);
    std.testing.refAllDecls(flash);
    std.testing.refAllDecls(periph_dma);
    std.testing.refAllDecls(cache_m33);
    std.testing.refAllDecls(tcm);
    std.testing.refAllDecls(rmpu);
    std.testing.refAllDecls(@import("direct/dmac.zig"));
    std.testing.refAllDecls(@import("direct/icu.zig"));
    std.testing.refAllDecls(@import("direct/gpio_pins.zig"));
    std.testing.refAllDecls(@import("direct/gpio.zig"));
    std.testing.refAllDecls(@import("direct/gpt.zig"));
}

test "ra8_hal covers every on-chip ra8_regs domain and unifies Error" {
    @setEvalBranchQuota(100_000);
    const Self = @This();

    inline for (@typeInfo(regs).@"struct".decl_names) |domain| {
        const is_meta_or_ext =
            std.mem.eql(u8, domain, "common") or
            std.mem.eql(u8, domain, "device_map");
        if (!is_meta_or_ext) {
            try std.testing.expect(@hasDecl(Self, domain));
        }
    }

    try toError(codes.ok);
    try std.testing.expectError(error.NullPtr, toError(codes.null_ptr));
    try std.testing.expectError(error.InvalidArg, toError(codes.invalid_arg));
    try std.testing.expectEqual(codes.hw_timeout, fromError(error.HwTimeout));

    std.testing.refAllDecls(err_api);
    std.testing.refAllDecls(acmphs);
    std.testing.refAllDecls(acmplp);
    std.testing.refAllDecls(cpscu);
    std.testing.refAllDecls(dac12);
    std.testing.refAllDecls(pscu);
    std.testing.refAllDecls(tz_sar);
    std.testing.refAllDecls(agt);
    std.testing.refAllDecls(bus);
    std.testing.refAllDecls(canfd);
    std.testing.refAllDecls(ceu);
    std.testing.refAllDecls(cgc);
    std.testing.refAllDecls(cpu_ocd);
    std.testing.refAllDecls(crc);
    std.testing.refAllDecls(dac_b);
    std.testing.refAllDecls(dlm);
    std.testing.refAllDecls(doc);
    std.testing.refAllDecls(elc);
    std.testing.refAllDecls(ether);
    std.testing.refAllDecls(etherc0);
    std.testing.refAllDecls(faci);
    std.testing.refAllDecls(fcache);
    std.testing.refAllDecls(i3c_i2c);
    std.testing.refAllDecls(mipi_csi);
    std.testing.refAllDecls(mipi_dsi);
    std.testing.refAllDecls(mipi_phy);
    std.testing.refAllDecls(mpu);
    std.testing.refAllDecls(mrms);
    std.testing.refAllDecls(mstp);
    std.testing.refAllDecls(npu);
    std.testing.refAllDecls(ospi);
    std.testing.refAllDecls(pdg);
    std.testing.refAllDecls(pdm);
    std.testing.refAllDecls(poeg);
    std.testing.refAllDecls(reset);
    std.testing.refAllDecls(rmac);
    std.testing.refAllDecls(rtc);
    std.testing.refAllDecls(sau);
    std.testing.refAllDecls(sci_classic);
    std.testing.refAllDecls(adc12);
    std.testing.refAllDecls(sdramc);
    std.testing.refAllDecls(sram);
    std.testing.refAllDecls(system);
    std.testing.refAllDecls(tfu);
    std.testing.refAllDecls(tsn);
    std.testing.refAllDecls(ulpt);
    std.testing.refAllDecls(vreg);
}
