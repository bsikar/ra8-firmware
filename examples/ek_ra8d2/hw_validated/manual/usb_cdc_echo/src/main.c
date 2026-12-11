/**
 * @file examples/ek_ra8d2/hw_validated/manual/usb_cdc_echo/src/main.c
 * @brief Bare-metal native USB CDC ACM echo for EK-RA8D2 (USB-FS)
 *
 * @par Tag
 * [Ring 6 / APP] {World: S}
 *
 * @details
 * Brings the chip up via ``ra8_board_bringup()`` (XTAL -> PLL1 -> CPUCLK0 =
 * 1 GHz, PCLKA = 125 MHz, LED1 armed), enables the 48 MHz USB-FS clock via
 * ``ra8_cgc_usbfs_clock_enable()``, routes the four USB-FS pins through
 * ``ra8_board_usb_port_init()``, and brings up the first-party bare-metal
 * ``ra8_usb_cdc`` device class layer (no RTOS, no USBX).
 *
 * Because the native ``ra8_usb`` driver and ``ra8_usb_cdc`` class layer do
 * not carry a USB chapter-9 responder of their own, this application runs a
 * polled chapter-9 loop (pure SETUP router + descriptor tables in
 * ``usb_cdc_echo_ch9.h``) that answers standard GET_DESCRIPTOR / SET_ADDRESS /
 * SET_CONFIGURATION requests on EP0 and forwards CDC ACM class requests
 * (SET_LINE_CODING, GET_LINE_CODING, SET_CONTROL_LINE_STATE) to
 * ``ra8_usb_cdc_handle_setup``. For the ThreadX + Eclipse USBX counterpart,
 * see ``examples/ek_ra8d2/hw_validated/manual/threadx_usbx_cdc_demo``.
 *
 * Once configured, incoming bulk-OUT packets on PIPE2 are drained with
 * ``ra8_usb_cdc_recv`` and echoed back on PIPE1 with ``ra8_usb_cdc_send``.
 * LED1 toggles per byte echoed.
 *
 * ## Pinout (USB-FS, EK-RA8D2 board layer)
 *
 * | Net           | Pin    | PFS PSEL                 |
 * |---------------|--------|--------------------------|
 * | USB_FS_VBUS   | P4_07  | k_ra8_psel_usb_fs (0x13) |
 * | USB_FS_VBUSEN | P5_00  | GPIO output LOW (device) |
 * | USB_FS_DP     | P8_14  | k_ra8_psel_usb_fs (0x13) |
 * | USB_FS_DM     | P8_15  | k_ra8_psel_usb_fs (0x13) |
 *
 * ## Verification
 *
 * - **ra8_emulator (EIL):** ``scripts/emu/smoke.sh usb_cdc_echo`` drives
 *   chapter-9 enumeration over USBFS and verifies ``CONFIGURED`` plus the
 *   product string ``EK-RA8D2 CDC Echo!``.
 * - **Hardware (manual):** after flashing, J11 enumerates as a USB CDC ACM
 *   serial port (``/dev/ttyACM0`` on Linux, ``/dev/cu.usbmodem*`` on macOS).
 *   Open it with picocom or screen and type; every byte echoes back and LED1
 *   toggles per byte.
 *
 * @author Brighton Sikarskie
 * @date 2026-12-11
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stdint.h>

#include "ra8_board_ek_ra8d2.h"
#include "ra8_boot_entry.h"
#include "ra8_cgc.h"
#include "ra8_err.h"
#include "ra8_isr.h"
#include "ra8_log.h"
#include "ra8_usb.h"
#include "ra8_usb_cdc.h"
#include "ra8_usb_regs.h"
#include "usb_cdc_echo_ch9.h"

/* -------------------------------------------------------------------------- */
/* Tunables + INTSTS0 masks */
/* -------------------------------------------------------------------------- */

/**
 * @enum demo_cfg_t
 * @brief Compile-time settings for the polled CDC echo loop.
 */
typedef enum : uint32_t {
  k_demo_echo_buf_bytes = k_ra8_cdc_bulk_max_packet_fs, /**< One FS bulk packet (64 B).  */
  k_demo_poll_budget    = 200000U,                      /**< Bounded enumeration budget. */
} demo_cfg_t;

/**
 * @enum demo_intsts0_t
 * @brief INTSTS0 event bits serviced by the polled loop (HUM Ch 36.2.16).
 */
typedef enum : uint16_t {
  k_demo_int_brdy = (1U << (uint16_t)k_ra8_int0_bit_brdy), /**< Buffer ready.  */
  k_demo_int_ctrt = (1U << (uint16_t)k_ra8_int0_bit_ctrt), /**< Control stage. */
  k_demo_int_dvst = (1U << (uint16_t)k_ra8_int0_bit_dvst), /**< Device state.  */
} demo_intsts0_t;

/**
 * @var s_configured
 * @brief Latched true once the host drives the device to CONFIGURED.
 * @note Written only by the poll loop.
 * @warning Do not mutate outside ::demo_handle_dvst and ::demo_dispatch_setup.
 * @since 0.1.0
 */
static volatile bool s_configured = false;

/**
 * @var g_cdc_echo_packets
 * @brief Diagnostic counter -- bulk-OUT packets echoed back on bulk-IN.
 * @note Read externally over SWD.
 * @since 0.1.0
 */
volatile uint32_t g_cdc_echo_packets = 0U;

/**
 * @var g_cdc_echo_bytes
 * @brief Diagnostic counter -- total payload bytes echoed back to the host.
 * @note Read externally over SWD.
 * @since 0.1.0
 */
volatile uint32_t g_cdc_echo_bytes = 0U;

/* -------------------------------------------------------------------------- */
/* Polled chapter-9 SETUP handling */
/* -------------------------------------------------------------------------- */

/**
 * @brief Stage a standard GET_DESCRIPTOR response on EP0.
 *
 * @param[in] action A GET_DESCRIPTOR ::cdc_ch9_action_t.
 * @param[in] setup  Originating SETUP packet (supplies ``wLength``).
 *
 * @return ``ra8_err_t`` from ``ra8_usb_dcp_in_data``.
 * @retval k_ra8_ok              Descriptor bytes staged on DCP IN.
 * @retval k_ra8_err_null_ptr    @p setup is ``NULL``.
 * @retval k_ra8_err_not_supported @p action names no descriptor.
 *
 * @pre ``ra8_usb_cdc_init`` succeeded.
 * @pre @p setup is non-NULL.
 * @post On success, DCP holds up to ``wLength`` descriptor bytes.
 *
 * @note Not thread-safe.
 * @since 0.1.0
 */
[[nodiscard]] static ra8_err_t demo_stage_descriptor(cdc_ch9_action_t       action,
                                                     const ra8_usb_setup_t* setup)
{
  if (setup == nullptr) {
    return k_ra8_err_null_ptr;
  }
  const uint8_t* desc = nullptr;
  uint16_t       full = 0U;
  if (!cdc_ch9_descriptor(action, &desc, &full)) {
    return k_ra8_err_not_supported;
  }
  const uint16_t want = cdc_ch9_clamp_len(full, setup->w_length);
  return ra8_usb_dcp_in_data(k_ra8_usb_speed_fs, desc, want);
}

/**
 * @brief Dispatch a CDC ACM class-specific SETUP packet to ``ra8_usb_cdc``.
 *
 * @details For GET_LINE_CODING, encodes the current 7-byte coding from
 * ``ra8_usb_cdc_get_line_coding`` onto DCP IN before calling
 * ``ra8_usb_cdc_handle_setup`` to complete the status stage. SET_LINE_CODING
 * and SET_CONTROL_LINE_STATE flow straight into ``ra8_usb_cdc_handle_setup``.
 *
 * @param[in] setup Decoded class SETUP packet (non-NULL).
 *
 * @return ``ra8_err_t`` from the CDC class handler.
 * @retval k_ra8_ok               Request accepted and answered.
 * @retval k_ra8_err_null_ptr     @p setup is ``NULL``.
 * @retval k_ra8_err_not_supported Unsupported CDC request.
 *
 * @pre ``ra8_usb_cdc_init`` succeeded.
 * @pre @p setup is non-NULL.
 * @post CDC line coding or DTR/RTS state updated on SET requests.
 *
 * @note Not thread-safe.
 * @since 0.1.0
 */
[[nodiscard]] static ra8_err_t demo_handle_cdc_class_setup(const ra8_usb_setup_t* setup)
{
  if (setup == nullptr) {
    return k_ra8_err_null_ptr;
  }
  if (setup->b_request == (uint8_t)k_ra8_cdc_req_get_line_coding) {
    ra8_usb_cdc_line_coding_t coding = {};
    const ra8_err_t           lc_err = ra8_usb_cdc_get_line_coding(&coding);
    if (lc_err != k_ra8_ok) {
      return lc_err;
    }
    uint8_t wire[k_cdc_ch9_line_coding_bytes] = {};
    if (!cdc_ch9_encode_line_coding(&coding, wire, (uint16_t)sizeof(wire))) {
      return k_ra8_err_invalid_arg;
    }
    const uint16_t  want   = cdc_ch9_clamp_len((uint16_t)sizeof(wire), setup->w_length);
    const ra8_err_t in_err = ra8_usb_dcp_in_data(k_ra8_usb_speed_fs, wire, want);
    if (in_err != k_ra8_ok) {
      return in_err;
    }
  }
  return ra8_usb_cdc_handle_setup(setup);
}

/**
 * @brief Dispatch one decoded SETUP packet from the DCP.
 *
 * @details Routes via ::cdc_ch9_route_setup: descriptor actions stage bytes,
 * SET_ADDRESS latches the USB address, SET_CONFIGURATION ACKs and re-arms the
 * bulk-OUT pipe, and CDC class requests delegate to ``ra8_usb_cdc``. Any
 * failure or unsupported request STALLs EP0.
 *
 * @param[in] setup Decoded SETUP packet (non-NULL).
 *
 * @pre @p setup is non-NULL.
 * @pre ``ra8_usb_cdc_init`` succeeded.
 * @post EP0 has been advanced (data staged, ACKed, or stalled).
 *
 * @note Not thread-safe; single poll-loop caller.
 * @since 0.1.0
 */
static void demo_dispatch_setup(const ra8_usb_setup_t* setup)
{
  const cdc_ch9_action_t action = cdc_ch9_route_setup(setup);
  ra8_err_t              err    = k_ra8_ok;
  switch (action) {
    case k_cdc_ch9_action_get_device_desc:
    case k_cdc_ch9_action_get_config_desc:
    case k_cdc_ch9_action_get_string_langid:
    case k_cdc_ch9_action_get_string_mfg:
    case k_cdc_ch9_action_get_string_prod:
    case k_cdc_ch9_action_get_string_serial:
      err = demo_stage_descriptor(action, setup);
      break;
    case k_cdc_ch9_action_set_address:
      err = ra8_usb_set_address(k_ra8_usb_speed_fs, (uint8_t)setup->w_value);
      if (err == k_ra8_ok) {
        err = ra8_usb_control_response(k_ra8_usb_speed_fs, true);
      }
      break;
    case k_cdc_ch9_action_set_configuration:
      err = ra8_usb_control_response(k_ra8_usb_speed_fs, true);
      if (err == k_ra8_ok) {
        (void)ra8_usb_rearm_out_pipe(k_ra8_usb_speed_fs, (uint8_t)k_ra8_cdc_pipe_bulk_out);
      }
      break;
    case k_cdc_ch9_action_cdc_class:
      err = demo_handle_cdc_class_setup(setup);
      break;
    case k_cdc_ch9_action_stall:
    default:
      err = k_ra8_err_not_supported;
      break;
  }
  if (err != k_ra8_ok) {
    (void)ra8_usb_control_response(k_ra8_usb_speed_fs, false);
  }
}

/* -------------------------------------------------------------------------- */
/* Device-state and bulk-echo handlers */
/* -------------------------------------------------------------------------- */

/**
 * @brief React to a USB device-state transition (INTSTS0.DVST).
 *
 * @details Re-arms the DCP on bus reset (Default state). When the controller
 * reaches Configured, re-arms the bulk-OUT pipe so incoming serial bytes land
 * in PIPE2 and logs once.
 *
 * @pre ``ra8_usb_cdc_init`` succeeded.
 * @post ``s_configured`` mirrors the controller state.
 * @post On Default, DCP was re-armed; on Configured, PIPE2 is at PID=BUF.
 *
 * @note Not thread-safe.
 * @since 0.1.0
 */
static void demo_handle_dvst(void)
{
  ra8_usb_dev_state_t state   = k_ra8_usb_dev_state_powered;
  const ra8_err_t     dev_err = ra8_usb_get_device_state(k_ra8_usb_speed_fs, &state);
  if (dev_err != k_ra8_ok) {
    return;
  }
  if (state == k_ra8_usb_dev_state_default) {
    s_configured = false;
    (void)ra8_usb_device_busreset_rearm(k_ra8_usb_speed_fs);
  } else if ((state == k_ra8_usb_dev_state_configured) && !s_configured) {
    s_configured = true;
    (void)ra8_usb_rearm_out_pipe(k_ra8_usb_speed_fs, (uint8_t)k_ra8_cdc_pipe_bulk_out);
    ra8_log_info("USBCDC", "usb_cdc_echo configured");
  } else {
    /* Address / Powered / Suspended: nothing to do here. */
  }
}

/**
 * @brief Drain one CDC bulk-OUT packet and echo it back on bulk-IN.
 *
 * @details Calls ``ra8_usb_cdc_recv`` (which drains PIPE2 and automatically
 * re-arms PID=BUF) and transmits the same bytes back via ``ra8_usb_cdc_send``
 * on PIPE1. Toggles LED1 once per byte echoed.
 *
 * @pre ``ra8_usb_cdc_init`` succeeded.
 * @post On data, bytes are queued on bulk-IN, diagnostic counters advance,
 *       and LED1 has toggled once per echoed byte.
 *
 * @note Not thread-safe.
 * @since 0.1.0
 */
static void demo_echo_bulk(void)
{
  uint8_t         buf[k_demo_echo_buf_bytes] = {};
  uint16_t        len                        = (uint16_t)sizeof(buf);
  const ra8_err_t rx_err                     = ra8_usb_cdc_recv(buf, &len);
  if ((rx_err != k_ra8_ok) || (len == 0U)) {
    return;
  }
  const ra8_err_t tx_err = ra8_usb_cdc_send(buf, len);
  if (tx_err != k_ra8_ok) {
    return;
  }
  g_cdc_echo_packets += 1U;
  g_cdc_echo_bytes += (uint32_t)len;
  for (uint16_t i = 0U; i < len; i++) {
    (void)ra8_board_led_toggle(k_ra8_board_led1);
  }
}

/**
 * @brief Run one poll-loop iteration: service CTRT, DVST, and BRDY events.
 *
 * @pre ``ra8_usb_cdc_init`` and ``ra8_usb_cdc_attach(true)`` succeeded.
 * @post Any pending control, state-change, or bulk-OUT event was serviced.
 *
 * @note Not thread-safe; single poll-loop caller.
 * @since 0.1.0
 */
static void demo_poll_once(void)
{
  uint16_t        sts     = 0U;
  const ra8_err_t sts_err = ra8_usb_get_status(k_ra8_usb_speed_fs, &sts);
  if (sts_err != k_ra8_ok) {
    return;
  }
  if ((sts & (uint16_t)k_demo_int_ctrt) != 0U) {
    (void)ra8_usb_clear_status(k_ra8_usb_speed_fs, (uint16_t)k_demo_int_ctrt);
    ra8_usb_setup_t setup  = {};
    const ra8_err_t rd_err = ra8_usb_read_setup_if_valid(k_ra8_usb_speed_fs, &setup);
    if (rd_err == k_ra8_ok) {
      demo_dispatch_setup(&setup);
    } else {
      (void)ra8_usb_control_response(k_ra8_usb_speed_fs, true);
    }
  }
  if ((sts & (uint16_t)k_demo_int_dvst) != 0U) {
    (void)ra8_usb_clear_status(k_ra8_usb_speed_fs, (uint16_t)k_demo_int_dvst);
    demo_handle_dvst();
  }
  if ((sts & (uint16_t)k_demo_int_brdy) != 0U) {
    (void)ra8_usb_clear_status(k_ra8_usb_speed_fs, (uint16_t)k_demo_int_brdy);
    demo_echo_bulk();
  }
}

/* -------------------------------------------------------------------------- */
/* Startup helpers */
/* -------------------------------------------------------------------------- */

/**
 * @brief Halt forever in WFI -- panic stop on init failure.
 *
 * @pre Called only after a fatal error in boot.
 * @post CPU is parked.
 *
 * @note Not reachable post-boot.
 * @since 0.1.0
 */
static void demo_panic_halt(void)
{
  while (1) {
    __asm__ volatile("wfi");
  }
}

/**
 * @brief Route the four USB-FS pins to the USBFS controller (device role).
 *
 * @return ``ra8_err_t`` from ``ra8_board_usb_port_init``.
 * @retval k_ra8_ok All four pins configured for USB-FS device mode.
 *
 * @pre IOPORT module is reachable.
 * @pre Single-threaded init context.
 * @post VBUS, D+, D- are in USBFS peripheral mode; VBUSEN is GPIO output LOW.
 *
 * @note Not thread-safe.
 * @since 0.1.0
 */
[[nodiscard]] static ra8_err_t demo_pins_init(void)
{
  return ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device);
}

/**
 * @brief Application entry: bring up clocks, USB-FS pins, ``ra8_usb_cdc``, and poll.
 *
 * @pre Reset_Handler has copied .data and zeroed .bss.
 * @pre SystemInit has set VTOR, FPU, and priority grouping.
 * @post On clean bring-up the CPU remains in the polled USB echo loop.
 * @post On any HAL init failure the CPU halts in WFI.
 *
 * @note Single entry point; not re-entrant.
 * @since 0.1.0
 */
void main(void)
{
  const ra8_board_bringup_cfg_t bringup_cfg = {
    .leds_mask = (uint32_t)k_ra8_board_bringup_led1,
  };
  ra8_board_bringup_out_t bringup_out = {};
  if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
    demo_panic_halt();
  }
  if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) {
    demo_panic_halt();
  }
  if (demo_pins_init() != k_ra8_ok) {
    demo_panic_halt();
  }
  ra8_log_init();
  ra8_log_info("USBCDC", "usb_cdc_echo boot, CGC PLL2 enable OK");

  ra8_isr_globals_enable();

  if (ra8_usb_cdc_init(k_ra8_usb_speed_fs) != k_ra8_ok) {
    demo_panic_halt();
  }
  if (ra8_usb_cdc_attach(true) != k_ra8_ok) {
    demo_panic_halt();
  }

  for (uint32_t guard = 0U; guard < (uint32_t)k_demo_poll_budget; guard++) {
    demo_poll_once();
  }

  while (1) {
    demo_poll_once();
  }
}
