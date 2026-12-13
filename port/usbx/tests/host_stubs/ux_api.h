#pragma once
#include <stdint.h>
#include "tx_api.h"

#define UX_NULL ((void*)0)
#define UX_TRUE 1U
#define UX_FALSE 0U

#define UX_SUCCESS 0x00U
#define UX_ERROR 0xFFU
#define UX_TRANSFER_ERROR 0x22U
#define UX_CONTROLLER_UNKNOWN 0x10U
#define UX_FUNCTION_NOT_SUPPORTED 0x54U

#define UX_DEVICE_ATTACHED 1UL
#define UX_DEVICE_ADDRESSED 2UL
#define UX_DEVICE_CONFIGURED 3UL
#define UX_DEVICE_SUSPENDED 4UL

#define UX_FULL_SPEED_DEVICE 0x01U
#define UX_HIGH_SPEED_DEVICE 0x02U
#define UX_ENDPOINT_RESET 0U
#define UX_TRANSFER_PHASE_DATA_IN 1U
#define UX_PERIODIC_RATE 1000UL
#define UX_CONTROL_TRANSFER_TIMEOUT 1000UL
#define UX_DEVICE_DESCRIPTOR_ENTRIES 14U

#define UX_DCD_STATUS_OPERATIONAL 1U
#define UX_DCD_STATUS_HALTED 2U
#define UX_DCD_TRANSFER_REQUEST 1U
#define UX_DCD_TRANSFER_ABORT 2U
#define UX_DCD_CREATE_ENDPOINT 3U
#define UX_DCD_DESTROY_ENDPOINT 4U
#define UX_DCD_RESET_ENDPOINT 5U
#define UX_DCD_STALL_ENDPOINT 6U
#define UX_DCD_SET_DEVICE_ADDRESS 7U
#define UX_DCD_GET_FRAME_NUMBER 8U
#define UX_DCD_CHANGE_STATE 9U
#define UX_DCD_ENDPOINT_STATUS 10U
#define UX_DCD_ISR_PENDING 11U

#ifndef UX_MAX_SLAVE_LUN
#define UX_MAX_SLAVE_LUN 2
#endif
#ifndef UX_SLAVE_REQUEST_DATA_MAX_LENGTH
#define UX_SLAVE_REQUEST_DATA_MAX_LENGTH 4096
#endif

typedef struct UX_SLAVE_DEVICE_DESCRIPTOR_STRUCT {
    ULONG bMaxPacketSize0;
} UX_SLAVE_DEVICE_DESCRIPTOR;

typedef struct UX_SLAVE_ENDPOINT_DESCRIPTOR_STRUCT {
    ULONG bEndpointAddress;
    ULONG bmAttributes;
    ULONG wMaxPacketSize;
} UX_SLAVE_ENDPOINT_DESCRIPTOR;

struct UX_SLAVE_ENDPOINT_STRUCT;

typedef struct UX_SLAVE_TRANSFER_STRUCT {
    ULONG ux_slave_transfer_request_status;
    struct UX_SLAVE_ENDPOINT_STRUCT* ux_slave_transfer_request_endpoint;
    UCHAR* ux_slave_transfer_request_data_pointer;
    UCHAR* ux_slave_transfer_request_current_data_pointer;
    ULONG ux_slave_transfer_request_requested_length;
    ULONG ux_slave_transfer_request_actual_length;
    ULONG ux_slave_transfer_request_transfer_length;
    ULONG ux_slave_transfer_request_in_transfer_length;
    ULONG ux_slave_transfer_request_completion_code;
    ULONG ux_slave_transfer_request_timeout;
    ULONG ux_slave_transfer_request_phase;
    ULONG ux_slave_transfer_request_force_zlp;
    UCHAR ux_slave_transfer_request_setup[8];
    TX_SEMAPHORE ux_slave_transfer_request_semaphore;
} UX_SLAVE_TRANSFER;

typedef struct UX_SLAVE_ENDPOINT_STRUCT {
    ULONG ux_slave_endpoint_state;
    UX_SLAVE_ENDPOINT_DESCRIPTOR ux_slave_endpoint_descriptor;
    UX_SLAVE_TRANSFER ux_slave_endpoint_transfer_request;
} UX_SLAVE_ENDPOINT;

typedef struct UX_SLAVE_DCD_STRUCT {
    UINT ux_slave_dcd_status;
    UINT ux_slave_dcd_controller_type;
    UINT (*ux_slave_dcd_function)(struct UX_SLAVE_DCD_STRUCT*, UINT, VOID*);
    VOID* ux_slave_dcd_controller_hardware;
} UX_SLAVE_DCD;

typedef struct UX_SLAVE_DEVICE_STRUCT {
    ULONG ux_slave_device_state;
    UX_SLAVE_DEVICE_DESCRIPTOR ux_slave_device_descriptor;
    UX_SLAVE_ENDPOINT ux_slave_device_control_endpoint;
} UX_SLAVE_DEVICE;

typedef struct UX_SLAVE_CLASS_COMMAND_STRUCT {
    UINT ux_slave_class_command_request;
} UX_SLAVE_CLASS_COMMAND;