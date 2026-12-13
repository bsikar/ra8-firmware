# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# cmake/usbx_port_zig.cmake
#
# Shared CMake helper that builds `port/usbx` Zig objects for the active ARM
# toolchain (used by both `port/usbx/CMakeLists.txt` and `tz_nsc_cgc_usb_ns`).

if(DEFINED _RA8_USBX_PORT_ZIG_INCLUDED)
  return()
endif()
set(_RA8_USBX_PORT_ZIG_INCLUDED TRUE)

include(${CMAKE_CURRENT_LIST_DIR}/zig_package.cmake)
if(NOT COMMAND _ra8_zig_target_for_toolchain)
  include(${CMAKE_CURRENT_LIST_DIR}/ra8_app/zig_libs.cmake)
endif()

function(ra8_build_usbx_port_zig)
  cmake_parse_arguments(
    ARG
    "DCD_ONLY;POLLED_ONLY;THREADX_NON_SECURE;PERIPH_NS_ALIAS;TRUSTZONE_ENABLE"
    "TARGET_NAME;OUTPUT_DIR;OUT_DCD_OBJ;OUT_INQ_OBJ;UX_MAX_SLAVE_LUN;UX_REQUEST_DATA_MAX_LENGTH"
    ""
    ${ARGN}
  )

  if(NOT RA8_ZIG_EXECUTABLE)
    message(FATAL_ERROR "port/usbx: Zig glue requires zig on PATH")
  endif()
  if(NOT DEFINED RA8_REPO_ROOT)
    get_filename_component(RA8_REPO_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
  endif()

  ra8_zig_package_dir(usbx _ux_usbx_dir)
  if(NOT DEFINED RA8_THREADX_ROOT)
    ra8_zig_package_dir(threadx RA8_THREADX_ROOT)
  endif()

  _ra8_zig_target_for_toolchain(_ux_zig_target _ux_zig_cpu)
  execute_process(
    COMMAND "${CMAKE_C_COMPILER}" -print-file-name=include
    OUTPUT_VARIABLE _ux_gcc_inc
    OUTPUT_STRIP_TRAILING_WHITESPACE
  )
  execute_process(
    COMMAND "${CMAKE_C_COMPILER}" -print-sysroot
    OUTPUT_VARIABLE _ux_sysroot
    OUTPUT_STRIP_TRAILING_WHITESPACE
  )
  set(_ux_libc_inc "${_ux_sysroot}/include")

  set(_ux_prefix "${ARG_OUTPUT_DIR}/${_ux_zig_cpu}")
  set(_dcd_obj "${_ux_prefix}/obj/ux_dcd_ra8_usb.o")
  set(_inq_obj "${_ux_prefix}/obj/ux_device_class_storage_inquiry.o")

  set(_outputs "${_dcd_obj}")
  set(_zig_opts
      -Dtarget=${_ux_zig_target}
      -Dcpu=${_ux_zig_cpu}
      -Doptimize=${RA8_ZIG_OPTIMIZE}
      -Dusbx-root=${_ux_usbx_dir}
      -Dthreadx-root=${RA8_THREADX_ROOT}
      -Dgcc-inc=${_ux_gcc_inc}
      -Dlibc-inc=${_ux_libc_inc}
  )
  if(ARG_UX_MAX_SLAVE_LUN)
    list(APPEND _zig_opts -Dux-max-slave-lun=${ARG_UX_MAX_SLAVE_LUN})
  endif()
  if(ARG_UX_REQUEST_DATA_MAX_LENGTH)
    list(APPEND _zig_opts -Dux-request-data-max-length=${ARG_UX_REQUEST_DATA_MAX_LENGTH})
  endif()
  if(ARG_DCD_ONLY)
    list(APPEND _zig_opts -Ddcd-only=true)
  else()
    list(APPEND _outputs "${_inq_obj}")
  endif()
  if(ARG_POLLED_ONLY)
    list(APPEND _zig_opts -Dpolled-only=true)
  endif()
  if(ARG_THREADX_NON_SECURE)
    list(APPEND _zig_opts -Dthreadx-non-secure=true)
  endif()
  if(ARG_PERIPH_NS_ALIAS)
    list(APPEND _zig_opts -Dperiph-ns-alias=true)
  endif()
  if(ARG_TRUSTZONE_ENABLE)
    list(APPEND _zig_opts -Dtrustzone-enable=true)
  endif()

  set(_usbx_port_dir "${RA8_REPO_ROOT}/port/usbx")
  add_custom_command(
    OUTPUT ${_outputs}
    COMMAND
      "${CMAKE_COMMAND}" -E env ${RA8_ZIG_EXECUTABLE} build --build-file
      "${_usbx_port_dir}/build.zig" --prefix "${_ux_prefix}" --cache-dir
      "${_ux_prefix}/.zig-cache" ${_zig_opts}
    DEPENDS
      "${_usbx_port_dir}/build.zig"
      "${_usbx_port_dir}/build.zig.zon"
      "${_usbx_port_dir}/src/ux_dcd_ra8_usb.zig"
      "${_usbx_port_dir}/src/ux_device_class_storage_inquiry.zig"
      "${_usbx_port_dir}/src/internal/state.zig"
      "${_usbx_port_dir}/src/internal/ep.zig"
      "${_usbx_port_dir}/src/internal/xfer.zig"
      "${_usbx_port_dir}/src/internal/isr.zig"
      "${_usbx_port_dir}/src/internal/setup.zig"
      "${_usbx_port_dir}/src/internal/dvst.zig"
      "${_usbx_port_dir}/src/internal/dvst_default.zig"
      "${_usbx_port_dir}/src/internal/irq.zig"
    COMMENT "Building port/usbx Zig objects (${ARG_TARGET_NAME}) for ${_ux_zig_target} ${_ux_zig_cpu}"
    VERBATIM
  )

  add_custom_target(${ARG_TARGET_NAME} DEPENDS ${_outputs})
  set_source_files_properties(${_outputs} PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

  if(ARG_OUT_DCD_OBJ)
    set(${ARG_OUT_DCD_OBJ} "${_dcd_obj}" PARENT_SCOPE)
  endif()
  if(ARG_OUT_INQ_OBJ AND NOT ARG_DCD_ONLY)
    set(${ARG_OUT_INQ_OBJ} "${_inq_obj}" PARENT_SCOPE)
  endif()
endfunction()