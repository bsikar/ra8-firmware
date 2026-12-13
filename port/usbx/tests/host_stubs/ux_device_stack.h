#pragma once
#include "ux_api.h"

UINT _ux_device_stack_initialize(UCHAR* device_framework_high_speed,
                                 ULONG device_framework_length_high_speed,
                                 UCHAR* device_framework_full_speed,
                                 ULONG device_framework_length_full_speed,
                                 UCHAR* string_framework,
                                 ULONG string_framework_length,
                                 UCHAR* language_id_framework,
                                 ULONG language_id_framework_length,
                                 UINT (*ux_system_slave_change_function)(ULONG));
UINT _ux_device_stack_class_register(UCHAR* class_name,
                                     UINT (*class_entry_function)(UX_SLAVE_CLASS_COMMAND*),
                                     ULONG configuration_number,
                                     ULONG interface_number,
                                     VOID* parameter);
UINT _ux_device_stack_control_request_process(UX_SLAVE_TRANSFER* transfer_request);
UINT _ux_device_stack_disconnect(VOID);
UINT _ux_device_stack_endpoint_stall(UX_SLAVE_ENDPOINT* endpoint);
UINT _ux_device_stack_transfer_request(UX_SLAVE_TRANSFER* transfer_request, ULONG slave_length, ULONG host_length);