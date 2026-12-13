# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Host-test wiring for the architecture seams in libs/if: the OSAL contract
# (fw_os) and the intent ports the chip HAL hides behind (fw_if_clock,
# fw_if_timer, RA8FW-299). Each of these needs per-target include paths rather than
# sources, and the rule is the same in every case: a *port's* own vectors get
# only ${FW_ROOT}/libs/if/inc, so they cannot reach a ra8_cgc_* / ra8_gpt_* /
# tx_* header, while an *adapter's* vectors are allowed the chip headers,
# because bridging to them is the adapter's whole job.
#
# Split out of unit_tests.cmake, which the auto-glob and the per-test source
# lists had grown past the file-size gate. The targets themselves still come
# from the ra8_add_test() auto-glob there; this file only decorates them.
#
# Included from tests/CMakeLists.txt, after unit_tests.cmake so the targets
# exist.

# The OSAL conformance test drives the fw_os contract through its first real
# binding. The binding is a host-only, single-threaded implementation kept in
# tests/support so no firmware object library picks it up.
# libs/ra8_wdt_supervisor speaks `fw_os` rather than tx_* since RA8FW-299, so its
# host tests link the same binding test_fw_os uses. test_..._rtos_err also
# arms one-shot failures through fw_os_host_test_fail_next, which replaced the
# supervisor's own ThreadX shim.
foreach(_ra8_wdt_sup_t test_ra8_wdt_supervisor test_ra8_wdt_supervisor_cov
                       test_ra8_wdt_supervisor_extended test_ra8_wdt_supervisor_rtos_err)
  if(TARGET ${_ra8_wdt_sup_t})
    target_link_libraries(${_ra8_wdt_sup_t} PRIVATE ra8_zig::ra8_support_fw_os)
  endif()
  ra8_test_add_include_dirs(${_ra8_wdt_sup_t} ${FW_ROOT}/libs/if/inc ${FW_ROOT}/tests/support/inc)
endforeach()

if(TARGET test_fw_os)
  target_link_libraries(test_fw_os PRIVATE ra8_zig::ra8_support_fw_os)
endif()
ra8_test_add_include_dirs(test_fw_os ${FW_ROOT}/libs/if/inc)

# The RA8 chip adapter for that same port. Unlike the port's own vectors this
# one is *allowed* the chip headers -- bridging to them is its whole job -- and
# it relies on the fake MMIO mock, because ra8_mstp polls a hardware bit for
# read-back and there is no real peripheral block on a host. ra8_core_hal
# already compiles that mock into every host test, so only its header
# directory is added here; adding the source again defines it twice.
ra8_test_add_include_dirs(
  test_fw_if_clock_ra8 ${FW_ROOT}/libs/if/inc ${FW_ROOT}/libs/if_ra8_cgc/inc
  ${FW_ROOT}/tests/mocks/inc
)

# The RA8 GPT adapter behind the timer port. Allowed the chip headers like the
# clock adapter, and it reads register state back through the fake memory map
# the GPT driver tests use, plus the fake MMIO mock (from ra8_core_hal, as
# above) for the module-stop poll.
ra8_test_add_include_dirs(
  test_fw_if_timer_ra8 ${FW_ROOT}/libs/if/inc ${FW_ROOT}/libs/if_ra8_gpt/inc
  ${FW_ROOT}/tests/mocks/inc
)

# The PWM twin of that adapter, in the same library. Same includes and mock;
# it binds the timer adapter too, to prove one GPT channel has one owner.
ra8_test_add_include_dirs(
  test_fw_if_pwm_ra8 ${FW_ROOT}/libs/if/inc ${FW_ROOT}/libs/if_ra8_gpt/inc
  ${FW_ROOT}/tests/mocks/inc
)

# The board's own answer to that same port: which chip instance each board-level
# module index lands on. It reaches the adapter and therefore ra8_mstp, so it
# wants the same fake MMIO mock for the module-stop read-back, which
# ra8_core_hal already supplies; only the mock's header directory is added.
ra8_test_add_include_dirs(
  test_ra8_board_ek_ra8d2_clock_profile ${FW_ROOT}/libs/if/inc ${FW_ROOT}/libs/if_ra8_cgc/inc
  ${FW_ROOT}/libs/ra8_board_ek_ra8d2/inc ${FW_ROOT}/tests/mocks/inc
)

# The board's split of its GPT channels between those two ports. It reaches
# both GPT adapters and the pin router, so it wants the GPT adapter include
# path on top of the clock profile's, and the same fake MMIO mock.
ra8_test_add_include_dirs(
  test_ra8_board_ek_ra8d2_gpt_profile ${FW_ROOT}/libs/if/inc ${FW_ROOT}/libs/if_ra8_gpt/inc
  ${FW_ROOT}/libs/ra8_board_ek_ra8d2/inc ${FW_ROOT}/tests/mocks/inc
)

# The ThreadX binding of the same seam cannot run on a host -- it needs a
# scheduler -- but its three mapping functions are pure and live in the port
# header on purpose, so the host build proves them without ThreadX. Only the
# port include directory is added: these vectors must not reach a tx_* header.
ra8_test_add_include_dirs(
  test_fw_os_threadx ${FW_ROOT}/libs/if/inc ${FW_ROOT}/port/threadx/inc
)

