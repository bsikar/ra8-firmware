/**
 * @file ra8_ceu.h
 * @brief Capture Engine Unit (CEU) camera-capture driver
 * @ingroup grp_hal_camera
 *
 * @par Tag
 * [Ring 3 / HAL] {World: NS}
 *
 * @details
 * Full-coverage HAL driver for the RA8D2 Capture Engine Unit. The
 * CEU is the parallel camera-input path that DMAs frames from an
 * external CMOS sensor (the EK-RA8D2's on-board OV5640) into
 * SRAM/SDRAM. This driver implements every operating mode and
 * register field documented in HUM Ch 60 (p 3626-3682):
 *
 *  - **Image-capture mode** (CAMCR.JPG = 00) -- YCbCr 4:2:2 input,
 *    optional hardware conversion to YCbCr 4:2:0, optional bilinear
 *    scale-down, optional input-low-pass pre-filter.
 *  - **Data-synchronous-fetch mode** (CAMCR.JPG = 01) -- raw
 *    sensor pixels at HD/VD timing, no Y/C separation.
 *  - **Data-enable-fetch mode** (CAMCR.JPG = 10) -- gated capture
 *    of byte-stream data (e.g. JPEG payloads); CFWCR firewall is
 *    armed automatically here.
 *  - **Single-shot vs continuous capture** (CAPCR.CTNCP).
 *  - **Bundle write mode** (CDOCR.CBE) with 4-address ping-pong
 *    across CDAYR / CDAYR2 / CDBYR / CDBYR2.
 *  - **Interlace** capture with both-field or one-field clipping
 *    (CAIFR.IFS / CIM, CAMCR.FLDPOL/FLDSEL, CDBYR/CDBCR programming).
 *  - **Plane B** shadow programming for in-flight reconfiguration
 *    across a VD edge plus the forced-swap (CRCMPR.RA) escape hatch.
 *  - **Byte swap** at 8/16/32-bit granularity (CDOCR.COBS / COWS /
 *    COLS).
 *  - **TrustZone-style firewall** (CFWCR) capping the legal write
 *    window during data-enable fetch.
 *  - **Frame-drop** counter (CAPCR.FDRP) and **burst-mode** size
 *    (CAPCR.MTCM, 32/64/128/256-byte transfers).
 *  - **Edge select** for the data lines, HD, VD, FLD inputs
 *    (CAMCR.DSEL / HDSEL / VDSEL / FLDSEL).
 *  - **Every IRQ source** documented in CETCR -- frame end, field
 *    end, illegal register write, HD, VD, four bundle-end events,
 *    CRAM overflow, HD/VD mismatch, VD error, firewall fault, HD
 *    missing, VD missing -- with a registered callback dispatch.
 *  - **Lifecycle**: init / deinit / reset / enter_stop / exit_stop
 *    plus a dedicated software-reset path bounded by a CSTSR.CPTON
 *    spin with `k_ra8_err_hw_timeout` on overrun.
 *  - **Status**: CSTSR snapshot (CPTON, CPFLD field, CRST plane),
 *    CDSSR byte-count read after data-enable capture.
 *
 * ## Driver state machine
 *
 * @par State Machine:
 * @dot
 * digraph ra8_ceu_states {
 *   bgcolor="transparent";
 *   rankdir=LR;
 *   node [shape=box, style="rounded,filled", fontname="Helvetica", fontsize=10,
 *         fillcolor="#e8eef7", color="#5a7ca6"];
 *   edge [fontname="Helvetica", fontsize=9, color="#5a7ca6"];
 *
 *   __start [shape=circle, width=0.18, label="", fillcolor="#5a7ca6", color="#5a7ca6"];
 *
 *   Closed [label="Closed"];
 *   Idle [label="Idle"];
 *   Capturing [label="Capturing"];
 *   Stopped [label="Stopped"];
 *
 *   __start -> Closed;
 *   Closed -> Idle [label="ra8_ceu_init()"];
 *   Idle -> Capturing [label="ra8_ceu_capture_start()"];
 *   Capturing -> Idle [label="CETCR.CPE (single-shot)"];
 *   Capturing -> Capturing [label="CETCR.CPE (continuous,\nCTNCP=1)"];
 *   Capturing -> Idle [label="ra8_ceu_capture_stop() /\nreset()"];
 *   Idle -> Stopped [label="ra8_ceu_enter_stop()"];
 *   Stopped -> Idle [label="ra8_ceu_exit_stop()"];
 *   Idle -> Closed [label="ra8_ceu_deinit()"];
 * }
 * @enddot
 *
 * | From      | Trigger                | To        |
 * |-----------|------------------------|-----------|
 * | Closed    | `ra8_ceu_init`          | Idle      |
 * | Idle      | `ra8_ceu_capture_start` | Capturing |
 * | Capturing | CPE (single-shot)      | Idle      |
 * | Capturing | `ra8_ceu_capture_stop`  | Idle      |
 * | Capturing | `ra8_ceu_reset`         | Idle      |
 * | Idle      | `ra8_ceu_enter_stop`    | Stopped   |
 * | Stopped   | `ra8_ceu_exit_stop`     | Idle      |
 * | Idle      | `ra8_ceu_deinit`        | Closed    |
 *
 * The driver does not maintain explicit state -- the state is
 * derived from CSTSR.CPTON, CAPSR.CE / CPKIL and the CEIER mask.
 * Every public API checks the live register state before issuing a
 * mode change so the table above is observable, not enforced via a
 * private state variable.
 *
 * @par Umbrella header
 * This file is a thin umbrella. The driver declarations live in the
 * concern-split sub-headers below and are pulled in verbatim; every
 * consumer that `#include "ra8_ceu.h"` continues to see the full API:
 *  - @ref ra8_ceu_types.h -- configuration descriptors, enums,
 *    register-bundle structs, status snapshot, event-callback typedef.
 *  - @ref ra8_ceu_api.h -- lifecycle, status/IRQ, power, capture,
 *    live-reconfig setters, and DMA-coupling function prototypes.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>

#include "ra8_ceu_api.h"
#include "ra8_ceu_regs.h"
#include "ra8_ceu_types.h"
#include "ra8_err.h"


#if __has_include("ra8_camera.h")
#include "ra8_camera.h"
/** @brief Backend configuration, including native CEU register descriptor. */
typedef struct {
  ra8_ceu_config_t         ceu;              /**< HAL descriptor programmed at bind. */
  ra8_camera_source_info_t output;           /**< Frame metadata exposed to callers. */
  uint32_t                 poll_interval_ms; /**< Delay between completion polls.    */
  uint32_t                 poll_attempts;    /**< Maximum completion polls.          */
} ra8_camera_source_ceu_cfg_t;

/**
 * @brief Caller-owned CEU source state.
 *
 * @details Treat fields as private after init. `last_events` retains the most
 *          recent CEU event snapshot even when the backend clears the hardware
 *          latch, allowing diagnostics without bypassing the camera source.
 */
typedef struct {
  ra8_camera_source_info_t info;             /**< Validated output metadata.       */
  ra8_ceu_capture_format_t capture_format;   /**< Fixed-frame or data-enable mode. */
  uint32_t                 poll_interval_ms; /**< Completion polling interval.     */
  uint32_t                 poll_attempts;    /**< Maximum completion polls.        */
  uint32_t                 last_events;      /**< Latest raw CEU event snapshot.   */
  bool                     initialized;      /**< Backend binding completed.       */
} ra8_camera_source_ceu_state_t;

/**
 * @brief Initialize the CEU and bind it as a generic camera source.
 *
 * @details Validates fixed-frame versus data-enable metadata, initializes the
 *          CEU HAL, then binds the facade handle to caller-owned backend state.
 * @param[out] source Generic source handle to bind.
 * @param[out] state Caller-owned backend state.
 * @param[in] cfg CEU and output metadata configuration.
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok CEU initialized and source bound.
 * @retval k_ra8_err_null_ptr An argument was `nullptr`.
 * @retval k_ra8_err_invalid_arg Metadata or poll bounds are invalid.
 * @retval other Forwarded from `ra8_ceu_init`.
 * @pre @p source and @p state remain alive for every later source operation.
 * @pre @p cfg describes storage bounds matching its CEU capture format.
 * @post On success @p source dispatches through the CEU backend.
 * @post On success @p state owns all mutable backend state; no heap is used.
 * @note Not thread-safe with respect to the same source, state, or CEU.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_camera_source_ceu_init(ra8_camera_source_t*               source,
                                                   ra8_camera_source_ceu_state_t*     state,
                                                   const ra8_camera_source_ceu_cfg_t* cfg);

/**
 * @brief Read the most recent CEU event snapshot retained by the backend.
 *
 * @details Returns caller-owned diagnostic state only; it does not touch CEU
 *          registers or clear hardware event latches.
 * @param[in] state Initialized caller-owned backend state.
 * @param[out] out_events Receives raw `ra8_ceu_event_t` bits.
 * @return Error code.
 * @retval k_ra8_ok A snapshot was returned.
 * @retval k_ra8_err_null_ptr An argument was `nullptr`.
 * @retval k_ra8_err_not_initialized The backend is not bound.
 * @pre No capture is concurrently mutating @p state.
 * @pre @p out_events points to writable storage.
 * @post Hardware registers are not accessed or modified.
 * @post On success @p out_events equals the last observed raw CEU event bits.
 * @note Thread-safe only while the caller prevents concurrent capture updates.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t
ra8_camera_source_ceu_get_last_events(const ra8_camera_source_ceu_state_t* state,
                                      uint32_t*                            out_events);

/**
 * @brief Poll bounded CEU status until completion, a fatal fault, or expiry.
 *
 * @details Accumulates diagnostics in @p state while waiting. Sync-timing
 *          events can precede a valid capture-end and therefore do not
 *          terminate the poll; illegal writes, CRAM overflow, invalid vertical
 *          blanking and firewall faults terminate immediately. A data-enable
 *          transfer whose CDSSR is zero reports the configured capacity so a
 *          format-aware caller can locate its own end marker within it.
 * @param[in,out] state Initialized caller-owned CEU backend state.
 * @param[out] out_bytes Captured byte count on completion.
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok A complete frame was observed.
 * @retval k_ra8_err_hw_error A fatal CEU event was observed.
 * @retval k_ra8_err_hw_timeout The bounded poll expired.
 * @retval k_ra8_err_not_initialized @p state was `nullptr`.
 * @retval other Propagated CEU status or software-reset error.
 * @pre A capture is armed and @p state is initialized.
 * @pre @p out_bytes points to writable storage.
 * @post @p state retains every observed raw event bit.
 * @post On error or timeout an in-flight capture is software-reset.
 * @note Blocking and not thread-safe with respect to the CEU.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t priv_cam_ceu_wait_for_frame(ra8_camera_source_ceu_state_t* state,
                                                    uint32_t*                      out_bytes);

/**
 * @brief Capture one CEU frame into caller-owned storage.
 *
 * @details The source vtable's capture row, reachable without the facade's own
 *          handle and buffer guards: performs cache maintenance, arms the CEU,
 *          waits, and publishes a frame view of the bytes the peripheral wrote.
 * @param[in,out] state Bound CEU backend state.
 * @param[in] buffer Caller-owned aligned capture storage.
 * @param[out] out_frame Completed immutable frame view.
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok One complete frame was captured.
 * @retval k_ra8_err_not_initialized @p state is absent or not initialized.
 * @retval k_ra8_err_invalid_size Capture storage or byte count is invalid.
 * @retval k_ra8_err_invalid_arg Capture storage is not eight-byte aligned.
 * @retval k_ra8_err_null_ptr @p buffer, @p out_frame or the storage was null.
 * @retval other Propagated cache or CEU error.
 * @pre No other operation uses the CEU or the supplied buffer.
 * @post On success @p out_frame views coherent bytes in @p buffer.
 * @post On failure no frame view is published.
 * @note Not thread-safe with respect to the CEU, @p state, or @p buffer.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t priv_cam_ceu_capture(ra8_camera_source_ceu_state_t* state,
                                             const ra8_camera_buffer_t*     buffer,
                                             ra8_camera_frame_t*            out_frame);
#if __has_include("ra8_ov5640.h")
#include "ra8_ov5640.h"
/**
 * @brief Probe the sensor, program one output mode, and bind the CEU capture source.
 *
 * @details Runs probe -> configure -> CEU bind in that order and stops at the
 *          first failure: a probe or configure fault leaves the CEU
 *          unclaimed. The probe verifies the OV5640 chip ID, so callers no
 *          longer re-check it.
 * @param[out] source Generic source handle to bind.
 * @param[out] state Caller-owned CEU backend state.
 * @param[in,out] sensor Sensor instance already bound to its transport
 *                       (`ra8_ov5640_bind_i2c` or `ra8_ov5640_init`).
 * @param[in] mode Validated sensor output mode to program.
 * @param[in] cfg CEU and output metadata configuration paired with @p mode.
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok Sensor configured and CEU source bound.
 * @retval k_ra8_err_null_ptr An argument was `nullptr`.
 * @retval other Forwarded from `ra8_ov5640_probe`, `ra8_ov5640_configure`, or
 *               `ra8_camera_source_ceu_init`.
 * @pre @p source and @p state remain alive for every later source operation.
 * @pre @p sensor answers SCCB through its bound transport.
 * @post On success @p source dispatches through the CEU backend.
 * @post The board-side parallel-pin routing (e.g.
 *       ::ra8_board_camera_route_parallel_pins) runs after this call and
 *       before the first capture.
 * @note Not thread-safe with respect to the same source, state, or sensor.
 * @note An application calling this must link `ra8_ov5640`.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_camera_ov5640_open(ra8_camera_source_t*               source,
                                               ra8_camera_source_ceu_state_t*     state,
                                               ra8_ov5640_t*                      sensor,
                                               ra8_ov5640_mode_t                  mode,
                                               const ra8_camera_source_ceu_cfg_t* cfg);
#endif /* __has_include("ra8_ov5640.h") */
#endif /* __has_include("ra8_camera.h") */

#ifdef __cplusplus
}
#endif
