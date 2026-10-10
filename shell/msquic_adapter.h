#ifndef ISM_MSQUIC_ADAPTER_H
#define ISM_MSQUIC_ADAPTER_H

#include <stdbool.h>
#include <stdint.h>

#include "ism_shell.h"

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
/* Capture this receipt before submission.
 * Retain its original session, ID, generation, and length until truthful release. */
typedef struct ism_msquic_send_receipt_s {
  ism_pulse_send_session *session;
  ism_pulse_send_notification notification;
  uint32_t length;
} ism_msquic_send_receipt;
#endif

/* A send failure must mean that the transport retained no buffer ownership. */
typedef bool (*ism_msquic_send_fn)(
  void *ctx,
  uint64_t stream_id,
  uint8_t *data,
  uint32_t len,
  bool fin
);

typedef struct ism_msquic_adapter_s
{
  ism_shell_connection connection;
  uint8_t *response_buffer;
  uint32_t response_capacity;
  uint8_t *send_buffer;
  uint32_t send_capacity;
  ism_msquic_send_fn send;
  void *send_ctx;
  bool send_in_flight;
  uint64_t send_stream_id;
  uint32_t send_len;
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  ism_msquic_send_receipt send_receipt;
#endif
}
ism_msquic_adapter;

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
bool ism_msquic_adapter_capture_send(ism_msquic_adapter *adapter, uint64_t id,
                                   uint8_t *data, uint32_t length, bool fin,
                                   ism_msquic_send_receipt *receipt);
bool ism_msquic_adapter_on_send_notification(ism_msquic_adapter *adapter,
                                           ism_msquic_send_receipt receipt, bool dropped);
/* Drain callbacks and queued receipts before disposal.
 * Dispose only after the transport releases all sends. */
bool ism_msquic_adapter_dispose(ism_msquic_adapter *adapter);
#endif

/* Initialization starts a new callback namespace. Do not use it to reset a live session. */
void
ism_msquic_adapter_init(
  ism_msquic_adapter *adapter,
  uint8_t *response_buffer,
  uint32_t response_capacity,
  uint8_t *send_buffer,
  uint32_t send_capacity,
  ism_msquic_send_fn send,
  void *send_ctx
);

uint8_t
ism_msquic_adapter_on_authenticated_stream_bytes(
  ism_msquic_adapter *adapter,
  uint64_t stream_id,
  uint8_t *data,
  uint32_t len
);

uint32_t
ism_msquic_adapter_prepare_ready_response(
  ism_msquic_adapter *adapter,
  uint64_t stream_id
);

uint8_t
ism_msquic_adapter_on_authenticated_stream_fin(
  ism_msquic_adapter *adapter, uint64_t stream_id);

bool
ism_msquic_adapter_on_send_complete(
  ism_msquic_adapter *adapter,
  uint64_t stream_id,
  uint32_t response_len,
  bool dropped
);

bool
ism_msquic_adapter_on_stream_reset(
  ism_msquic_adapter *adapter,
  uint64_t stream_id
);

#endif /* ISM_MSQUIC_ADAPTER_H */
