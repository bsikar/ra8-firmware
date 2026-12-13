# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# ra8_wifi ESP32-C6 backend host test: the facade + the c6 backend + the real
# ra8_c6link stack + the vendored protobuf codec, driven end to end against the
# co-processor model tests/mocks/src/ra8_c6_model.c.
#
# This cannot come from the ra8_add_test() auto-glob for the same reason the
# c6link tests cannot (tests_c6link.cmake): the backend rides ra8_c6link, which
# encodes/decodes the vendored esp-hosted `Rpc` protobuf, so it needs the
# generated codec + the protobuf-c runtime + the esp-hosted include path, none
# of which ra8_core_hal carries. The backend itself is Zig now
# (src/ra8_wifi_c6link_abi.zig, with the transport-free half in
# src/internal/c6link.zig); what it links against here is unchanged, because
# the Zig membrane calls exactly the ra8_c6link entry points the C called.
#
# ra8_core_hal is linked in for ra8_err / ra8_log / ra8_check. Neither the
# facade nor the ESP32-C6 backend is among its objects any more: both are Zig,
# in the archive ra8_zig::ra8_wifi linked below, so this target compiles no
# ra8_wifi translation unit of its own. The real ra8_c6link stack it drives the
# backend through is still C and still listed here.
#
# Included from tests/CMakeLists.txt. Depends on variables defined in
# tests_c6link.cmake (RA8_C6LINK_SOURCES / include dirs), so it
# is included after it in the driver.

set(RA8_WIFI_INCLUDE_DIRS ${RA8_C6LINK_INCLUDE_DIRS} ${FW_ROOT}/libs/ra8_wifi/inc
                          ${FW_ROOT}/libs/ra8_wifi/src
)

# test_ra8_wifi_c6link: the whole facade through the real c6 backend and the real
# ra8_c6link, answered by tests/mocks/src/ra8_c6_model.c. The model decodes what the
# host transmits with the same generated codec the ESP32-C6 runs and synthesises
# the answers and the station events a join produces, so association is exercised
# for real, with no hardware.
add_executable(
  test_ra8_wifi_c6link
  ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_wifi_c6link.c ${RA8_C6LINK_TEST_MODEL}
  ${RA8_C6LINK_SOURCES} $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_ra8_wifi_c6link PROPERTIES LINKER_LANGUAGE CXX)
# The facade and the c6 backend are both in the Zig archive now, and this
# target takes ra8_core_hal as bare objects, which carry no link dependencies,
# so name the archive here.
target_link_libraries(test_ra8_wifi_c6link PRIVATE ra8_zig::ra8_wifi)
target_compile_options(test_ra8_wifi_c6link PRIVATE -Wall -Wextra)
target_include_directories(test_ra8_wifi_c6link PRIVATE ${RA8_WIFI_INCLUDE_DIRS})
add_test(NAME test_ra8_wifi_c6link COMMAND test_ra8_wifi_c6link)

# test_app_wifi_hal_join: the wifi_hal_join EXAMPLE's core wiring on the host.
# Compiles the SAME core (wifi_hal_core.c) the ARM example runs, driven against a
# mock ra8_wifi backend + a canned IP provider, so it proves the example reaches
# a bound IP and selects its PASS line. It needs neither ra8_c6link nor the codec
# -- only the facade in ra8_core_hal -- but is registered by hand (not the
# auto-glob) because it must also compile the example core and add the example's
# include directory. Same "example core on the host" shape as
# test_cache_store_demo.
set(RA8_WIFI_APP_DIR ${FW_ROOT}/examples/ek_ra8d2/hw_validated/c6/wifi_hal_join)
_ra8_test_zig_object(${RA8_WIFI_APP_DIR}/src/wifi_hal_core.zig _wifi_hal_core_obj)
add_executable(
  test_app_wifi_hal_join ${CMAKE_CURRENT_SOURCE_DIR}/mocks/src/test_app_wifi_hal_join.c
                         ${_wifi_hal_core_obj} $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_app_wifi_hal_join PROPERTIES LINKER_LANGUAGE CXX)
# Same reason as above: the facade now arrives as ra8_zig::ra8_wifi.
target_link_libraries(test_app_wifi_hal_join PRIVATE ra8_zig::ra8_wifi)
target_compile_options(test_app_wifi_hal_join PRIVATE -Wall -Wextra)
target_include_directories(
  test_app_wifi_hal_join PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS} ${FW_ROOT}/libs/ra8_core/inc
                                 ${FW_ROOT}/libs/ra8_wifi/inc ${RA8_WIFI_APP_DIR}/inc
)
add_test(NAME test_app_wifi_hal_join COMMAND test_app_wifi_hal_join)
