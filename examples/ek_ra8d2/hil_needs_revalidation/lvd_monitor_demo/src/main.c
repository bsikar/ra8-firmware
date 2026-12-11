/**
 * @file examples/ek_ra8d2/hil_needs_revalidation/lvd_monitor_demo/src/main.c
 * @brief Safe LVD / PVD VCC-monitor demo for the EK-RA8D2
 *
 * @par Tag
 * [Ring 6 / APP] {World: S}
 *
 * @details
 * The Programmable Voltage Detection (PVD, a.k.a. LVD) block continuously
 * compares VCC against a programmable threshold Vdetm and exposes the
 * result through PVD1SR.MON (current level) and PVD1SR.DET (a latched
 * crossing). This demo configures voltage monitor 1 (PVD1) in the
 * *safest possible* mode -- ``k_ra8_lvd_response_none``: flags only, with
 * **no** reset, NMI, or maskable interrupt wired up -- so observing a
 * brown-out can never reset or brick the board. The threshold is set low
 * (2.80 V) so a healthy 3.3 V rail reads MON = above, DET = 0.
 *
 * Bring-up: CGC + SysTick + console + LEDs. PVD1 is configured once (the PVD
 * control registers sit behind ``PRCR.PRC3``, so the demo unlocks that
 * protection group around ``ra8_lvd_channel_init`` and re-locks it after).
 * Once a second the loop reads PVD1SR and reports
 * ``"lvd: pvd1 thr=2.80V mon=above det=0 ok=Y\r\n"`` on the J-Link OB CDC
 * channel.
 *
 * LED1 toggles on every healthy read; LED2 toggles when VCC is reported
 * below threshold or a crossing is latched. The ``g_lvd_*`` globals
 * mirror the result for headless probing (HIL / board emulator).
 *
 * Bare EK-RA8D2 only -- no shields or external transceivers.
 *
 * @note **Headless-emulator status.** ``tools/ra8_emulator`` models the PVD
 * status (``board_periph_lvd.c``): ``PVD1SR.MON`` reads "above threshold" with
 * ``DET`` clear -- the steady state of a healthy 3.3 V rail -- so the banner
 * reports ``mon=above ok=Y`` and the ``ra8_emulator_smoke.sh`` gate keys on it.
 * Confirmed on a real EK-RA8D2 (2026-06-28): the analog comparator (not a
 * synthesised status bit) drives ``MON`` above the threshold and the HIL gate
 * is green. See ``README.md`` for details.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stdint.h>

#include "ra8_attributes.h"
#include "ra8_board_ek_ra8d2.h"
#include "ra8_boot_entry.h"
#include "ra8_cgc.h"
#include "ra8_check.h"
#include "ra8_err.h"
#include "ra8_isr.h"
#include "ra8_lvd.h"
#include "ra8_mstp.h"
#include "ra8_system_regs.h"
#include "ra8_time.h"

/** @brief Diagnostic / log tag. */
static const char* s_tag = "lvd_demo";

/** @brief Compile-time settings. */
typedef enum : uint32_t {
  k_lvd_demo_baud      = 115200U, /**< Console baud rate.               */
  k_lvd_demo_period_ms = 1000U,   /**< Delay between monitor reads.     */
  k_lvd_demo_stab_ms   = 1U,      /**< t_d(E-A) settle before 1st read. */
} lvd_demo_config_t;

/* PRCR write values to (un)lock the PVD protection group. Not a Doxygen block:
 * it documents constants that live in ra8_lvd's headers, not the declaration
 * that follows it.
 *
 * The PVD control registers (PVD1CMPCR / PVD1CR0 / PVD1CR1 / PVD1SR /
 * PVD1FCR) are write-protected by PRCR.PRC3. Each PVD register page carries
 * the note "Set the PRCR.PRC3 bit to 1 (write enabled) before rewriting this
 * register" (HUM Ch 8.2.2 p 303, Ch 8.2.4 p 305, Ch 8.2.6 p 307, Ch 8.2.7
 * p 307). PRCR is R_SYSTEM + 0x3FA; bits 15:8 are the mandatory 0xA5 key and
 * k_ra8_prcr_grp3_pvd (0x0008) is the PRC3 group bit, so
 * k_ra8_prcr_unlock_pvd (0xA508) enables writes and k_ra8_prcr_lock_all (the
 * key alone) relocks. */

/** @brief Output line tags (2.80 V == k_ra8_lvd_pvdlvl_2_80v). */
static const uint8_t s_lvd_demo_ok_msg[]  = "lvd: pvd1 thr=2.80V mon=above det=0 ok=Y\r\n";
static const uint8_t s_lvd_demo_bad_msg[] = "lvd: pvd1 thr=2.80V mon=below ok=N\r\n";

/**
 * @var g_lvd_ok
 * @brief 1 when the last read showed VCC above Vdetm with no latched crossing.
 * @note Read externally only (HIL / board emulator).
 * @since 0.1.0
 */
volatile uint32_t g_lvd_ok = 0U;

/**
 * @var g_lvd_mon_above
 * @brief Last PVD1SR.MON value (1 = VCC above the 2.80 V threshold).
 * @note Read externally only.
 * @since 0.1.0
 */
volatile uint32_t g_lvd_mon_above = 0U;

/**
 * @var g_lvd_det
 * @brief Last PVD1SR.DET value (1 = a Vdetm crossing was latched).
 * @note Read externally only.
 * @since 0.1.0
 */
volatile uint32_t g_lvd_det = 0U;

/**
 * @var g_lvd_cfg_err
 * @brief Non-zero if ``ra8_lvd_channel_init`` rejected the configuration.
 * @note Read externally only.
 * @since 0.1.0
 */
volatile uint32_t g_lvd_cfg_err = 0U;

/**
 * @var g_lvd_heartbeat
 * @brief Bumps once per main-loop pass -- liveness for headless probes.
 * @note Read externally only.
 * @since 0.1.0
 */
volatile uint32_t g_lvd_heartbeat = 0U;

/**
 * @brief Park the processor after a fatal initialization failure.
 *
 * @details Executes wait-for-interrupt indefinitely so callers cannot continue
 * with partially initialized clocks, timing, console, or board peripherals.
 *
 * @pre The caller has determined that normal execution cannot continue safely.
 * @pre No recovery action remains pending in the foreground context.
 * @post This function does not return.
 * @post The processor remains in a low-activity wait loop.
 * @note This terminal path intentionally preserves the original failure state.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_lvd_demo_panic_halt(void)
{
  while (1) {
    __asm__ volatile("wfi");
  }
}

/**
 * @brief Bring CGC, SysTick, console, LEDs, and MSTP support up.
 *
 * @details Initializes each prerequisite in dependency order and transfers to
 * ::internal_lvd_demo_panic_halt immediately if any required operation fails.
 *
 * @pre The function runs during single-threaded startup before application use.
 * @pre Board registers are accessible through the EK-RA8D2 platform mapping.
 * @post On return, timing, console, both LEDs, and MSTP support are initialized.
 * @post Any initialization failure prevents a return to the caller.
 * @note The helper centralizes the fatal-on-error startup policy for this demo.
 * @since 0.1.0
 */
RA8_INTERNAL static void internal_lvd_demo_setup_or_halt(void)
{
  const ra8_board_bringup_cfg_t bringup_cfg = {
    .console_baud = (uint32_t)k_lvd_demo_baud,
    .leds_mask    = (uint32_t)k_ra8_board_bringup_led1 | (uint32_t)k_ra8_board_bringup_led2,
  };
  ra8_board_bringup_out_t bringup_out = {};
  if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
    internal_lvd_demo_panic_halt();
  }
}

/**
 * @brief Configure PVD1 as a flags-only 2.80 V monitor (no reset / NMI).
 *
 * @details
 * Unlocks ``PRCR.PRC3`` (the PVD protection group), runs the HUM Table 8.4
 * setup through ``ra8_lvd_channel_init`` with ``response = none`` so neither
 * a reset nor an interrupt is ever armed, then re-locks PRCR. The digital
 * filter is left off to avoid a LOCO dependency. ``g_lvd_cfg_err`` latches
 * a non-zero code if the descriptor is rejected.
 *
 * @par MC/DC:
 * Single decision ``err != k_ra8_ok`` -- 2 vectors (accept on silicon /
 * emulator where args are valid; reject is covered by the host test's
 * bad-arg path). No compound condition.
 *
 * @return ``ra8_err_t`` -- ``k_ra8_ok`` or the init error code.
 * @retval k_ra8_ok PVD1 accepted the requested flags-only configuration.
 * @pre CGC is up; IRQs masked (single-threaded init).
 * @pre MSTP support has been initialized for peripheral access.
 * @post PRCR is re-locked on every return path.
 * @post ``g_lvd_cfg_err`` records zero or the returned error code.
 * @note No reset, NMI, or maskable interrupt response is armed here.
 * @since 0.1.0
 */
[[nodiscard]] RA8_INTERNAL static ra8_err_t internal_lvd_demo_configure(void)
{
  const ra8_lvd_cfg_t cfg = {
    .threshold    = k_ra8_lvd_pvdlvl_2_80v,
    .edge         = k_ra8_lvd_edge_both,
    .irq_type     = k_ra8_lvd_irq_maskable,
    .response     = k_ra8_lvd_response_none, /* SAFE: flags only, no reset/NMI. */
    .negate       = k_ra8_lvd_negate_after_voltage,
    .hysteresis   = k_ra8_lvd_hysteresis_lvd,
    .filter_div   = k_ra8_lvd_loco_div_8,
    .filter_en    = false,
    .irq_enable   = false,
    .clear_status = true,
  };

  /* HUM Ch 8.2.4 "PVDmCR0" p 305: "Set the PRCR.PRC3 bit to 1 (write
   * enabled) before rewriting this register." PRCR = R_SYSTEM + 0x3FA,
   * key 0xA5 in [15:8], PRC3 = bit 3. */
  *ra8_sys_prcr()     = (uint16_t)k_ra8_prcr_unlock_pvd;
  const ra8_err_t err = ra8_lvd_channel_init(k_ra8_lvd_ch1, &cfg);
  ra8_sys_prcr_lock_all();

  g_lvd_cfg_err = (err == k_ra8_ok) ? 0U : (uint32_t)err;
  return err;
}

/**
 * @brief Clear any startup crossing latched in PVD1SR.DET after settle.
 *
 * @details
 * Unlocks ``PRCR.PRC3``, writes 0 to ``PVD1SR.DET`` via
 * ``ra8_lvd_clear_status`` (preserving ``PVD1SR.MON``), re-locks PRCR, and
 * issues a barrier so the two-system-clock clear settle completes before the
 * monitor loop reads ``PVD1SR`` (HUM Ch 8.2.7 "PVDmSR" p 307 Note 1).
 *
 * @return ``ra8_err_t`` from ``ra8_lvd_clear_status``.
 * @retval k_ra8_ok ``PVD1SR.DET`` clear sequence completed.
 * @pre ::internal_lvd_demo_configure succeeded and ``k_lvd_demo_stab_ms`` elapsed.
 * @pre ``PVD1CR0.RIE`` is 0 (response is ``k_ra8_lvd_response_none``).
 * @post ``PRCR`` is re-locked on every return path.
 * @post ``PVD1SR.DET`` is cleared so steady-state reads observe live rail state.
 * @note Single-threaded init helper; not thread-safe.
 * @since 0.1.0
 */
[[nodiscard]] RA8_INTERNAL static ra8_err_t internal_lvd_demo_clear_startup_det(void)
{
  /* HUM Ch 8.2.7 "PVDmSR" p 307: "Set the PRCR.PRC3 bit to 1 (write enabled)
   * before rewriting this register." */
  *ra8_sys_prcr()     = (uint16_t)k_ra8_prcr_unlock_pvd;
  const ra8_err_t err = ra8_lvd_clear_status(k_ra8_lvd_ch1);
  ra8_sys_prcr_lock_all();
  /* HUM Ch 8.2.7 "PVDmSR" p 307 Note 1: wait >= 2 system clock cycles after
   * clearing DET before reading it back. */
  __asm__ volatile("dsb 0xF" ::: "memory");
  return err;
}

/**
 * @brief Read PVD1SR once and fold it into the "healthy rail" verdict.
 *
 * @details
 * A read is "ok" only when VCC is above the threshold (``st.above``) and
 * no crossing is currently latched (``!st.crossed``).
 *
 * @param[out] out_ok 1 when the rail is healthy, else 0.
 *
 * @par MC/DC:
 * Decision ``ok = st.above && !st.crossed`` (2 conditions). The host test
 * supplies N+1 = 3 vectors: (above=1,crossed=0)->1 control,
 * (above=0,crossed=0)->0 varies ``above``, (above=1,crossed=1)->0 varies
 * ``crossed``.
 *
 * @return ``ra8_err_t`` from ``ra8_lvd_get_status``.
 * @retval k_ra8_err_null_ptr ``out_ok`` was NULL.
 * @pre PVD1 has been configured by ::internal_lvd_demo_configure.
 * @pre @p out_ok addresses writable storage for one verdict byte.
 * @post ``*out_ok`` is 0 or 1; ``g_lvd_mon_above`` / ``g_lvd_det`` updated.
 * @post On a status-read error, no healthy verdict is reported by the caller.
 * @note The verdict requires both an above-threshold level and no latched edge.
 * @since 0.1.0
 */
[[nodiscard]] RA8_INTERNAL static ra8_err_t internal_lvd_demo_sample(uint8_t* out_ok)
{
  RA8_CHECK_NULL_PTR(out_ok, s_tag, "out_ok must not be nullptr");

  ra8_lvd_status_t st  = {.crossed = false, .above = false};
  const ra8_err_t  err = ra8_lvd_get_status(k_ra8_lvd_ch1, &st);
  if (err != k_ra8_ok) {
    return err;
  }
  g_lvd_mon_above = st.above ? 1U : 0U;
  g_lvd_det       = st.crossed ? 1U : 0U;
  *out_ok         = (st.above && !st.crossed) ? 1U : 0U;
  return k_ra8_ok;
}

void main(void)
{
  internal_lvd_demo_setup_or_halt();
  /* Clear PRIMASK so SysTick can dispatch: ra8_delay_ms() uses the
   * SysTick tick path only when IRQs are globally enabled, otherwise it
   * busy-waits on DWT_CYCCNT. No NVIC sources are armed (response=none). */
  ra8_isr_globals_enable();
  if (internal_lvd_demo_configure() != k_ra8_ok) {
    internal_lvd_demo_panic_halt();
  }
  ra8_delay_ms((uint32_t)k_lvd_demo_stab_ms);
  if (internal_lvd_demo_clear_startup_det() != k_ra8_ok) {
    internal_lvd_demo_panic_halt();
  }

  while (1) {
    uint8_t         ok   = 0U;
    const ra8_err_t err  = internal_lvd_demo_sample(&ok);
    const uint8_t   good = (err == k_ra8_ok && ok != 0U) ? 1U : 0U;
    g_lvd_ok             = (uint32_t)good;
    if (good != 0U) {
      (void)ra8_board_uart_console_write(s_lvd_demo_ok_msg,
                                         (size_t)(sizeof(s_lvd_demo_ok_msg) - 1U));
      (void)ra8_board_led_toggle(k_ra8_board_led1);
    } else {
      (void)ra8_board_uart_console_write(s_lvd_demo_bad_msg,
                                         (size_t)(sizeof(s_lvd_demo_bad_msg) - 1U));
      (void)ra8_board_led_toggle(k_ra8_board_led2);
    }
    ++g_lvd_heartbeat;
    ra8_delay_ms(k_lvd_demo_period_ms);
  }
  internal_lvd_demo_panic_halt();
}
