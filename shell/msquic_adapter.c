#include "msquic_adapter.h"
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
#include "pulse_send_adapter.h"
#include "pulse_response_ranges.h"
#endif

#include <stddef.h>
#include <string.h>

void
ism_msquic_adapter_init(
  ism_msquic_adapter *adapter,
  uint8_t *response_buffer,
  uint32_t response_capacity,
  uint8_t *send_buffer,
  uint32_t send_capacity,
  ism_msquic_send_fn send,
  void *send_ctx
)
{
  if (adapter == NULL)
  {
    return;
  }

  memset(adapter, 0, sizeof *adapter);
  ism_shell_connection_init(&adapter->connection);
  adapter->response_buffer = response_buffer;
  adapter->response_capacity = response_capacity;
  adapter->send_buffer = send_buffer;
  adapter->send_capacity = send_capacity;
  adapter->send = send;
  adapter->send_ctx = send_ctx;
}

uint8_t
ism_msquic_adapter_on_authenticated_stream_bytes(
  ism_msquic_adapter *adapter,
  uint64_t stream_id,
  uint8_t *data,
  uint32_t len
)
{
  if (adapter == NULL || data == NULL)
  {
    return 3U;
  }

  uint8_t phase =
    ism_shell_dispatch_authenticated_stream_data(
      &adapter->connection,
      stream_id,
      data,
      len
    );

  if (phase == 2U)
  {
    (void)ism_msquic_adapter_prepare_ready_response(adapter, stream_id);
  }

  return phase;
}

uint32_t
ism_msquic_adapter_prepare_ready_response(
  ism_msquic_adapter *adapter,
  uint64_t stream_id
)
{
  if (adapter == NULL ||
      adapter->response_buffer == NULL ||
      adapter->response_capacity == 0U ||
      adapter->send_buffer == NULL ||
      adapter->send_capacity == 0U ||
      adapter->send == NULL ||
      adapter->send_in_flight)
  {
    return 0U;
  }

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  if (adapter->connection.send_retired ||
      !ism_response_disjoint(adapter, sizeof *adapter, adapter->response_buffer, adapter->response_capacity) ||
      !ism_response_disjoint(adapter, sizeof *adapter, adapter->send_buffer, adapter->send_capacity) ||
      !ism_response_disjoint(adapter->response_buffer, adapter->response_capacity,
                             adapter->send_buffer, adapter->send_capacity)) return 0;
#endif

  uint32_t response_len =
    ism_shell_dispatch_ready_stream_validated_minimal_response(
      &adapter->connection,
      stream_id,
      adapter->response_buffer,
      adapter->response_capacity
    );

  if (response_len == 0U)
  {
    return 0U;
  }

  uint32_t send_len =
    ism_shell_prepare_doq_response_send(
      &adapter->connection,
      stream_id,
      adapter->response_buffer,
      response_len,
      adapter->send_buffer,
      adapter->send_capacity,
      true
    );

  if (send_len > 0U)
  {
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
    if (!ism_pulse_shell_send_begin(&adapter->connection, adapter->send_buffer,
                                   adapter->send_capacity, send_len, stream_id, true)) return 0;
    adapter->send_receipt = (ism_msquic_send_receipt){
      adapter->connection.send_session, adapter->connection.send_descriptor.notification, send_len};
#endif
    adapter->send_in_flight = true;
    adapter->send_stream_id = stream_id;
    adapter->send_len = send_len;

    bool sent = adapter->send(
      adapter->send_ctx,
      stream_id,
      adapter->send_buffer,
      send_len,
      true
    );
    if (!sent)
    {
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
      (void)ism_msquic_adapter_on_send_notification(adapter, adapter->send_receipt, true);
#else
      (void)ism_shell_dispatch_response_send_finished(
        &adapter->connection,
        stream_id,
        adapter->send_buffer,
        send_len,
        true
      );
      adapter->send_in_flight = false;
      adapter->send_stream_id = 0U;
      adapter->send_len = 0U;
#endif
      return 0U;
    }
  }

  return send_len;
}

uint8_t
ism_msquic_adapter_on_authenticated_stream_fin(
  ism_msquic_adapter *adapter, uint64_t stream_id)
{
  if (adapter == NULL)
  {
    return 3U;
  }
  uint8_t phase = ism_shell_on_authenticated_stream_fin(&adapter->connection, stream_id);
  if (phase == 2U && !adapter->send_in_flight)
  {
    (void)ism_msquic_adapter_prepare_ready_response(adapter, stream_id);
  }
  return phase;
}

bool
ism_msquic_adapter_on_send_complete(
  ism_msquic_adapter *adapter,
  uint64_t stream_id,
  uint32_t response_len,
  bool dropped
)
{
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  (void)adapter; (void)stream_id; (void)response_len; (void)dropped;
  return false;
#else
  if (adapter == NULL ||
      adapter->send_buffer == NULL ||
      adapter->send_capacity == 0U ||
      response_len > adapter->send_capacity ||
      !adapter->send_in_flight ||
      adapter->send_stream_id != stream_id ||
      adapter->send_len != response_len)
  {
    return false;
  }

  bool completed =
    ism_shell_dispatch_response_send_finished(
      &adapter->connection,
      stream_id,
      adapter->send_buffer,
      response_len,
      dropped
    ) == 1U;

  if (completed)
  {
    adapter->send_in_flight = false;
    adapter->send_stream_id = 0U;
    adapter->send_len = 0U;
  }

  return completed;
#endif
}

bool
ism_msquic_adapter_on_stream_reset(
  ism_msquic_adapter *adapter,
  uint64_t stream_id
)
{
  if (adapter == NULL)
  {
    return false;
  }

  if (adapter->send_in_flight)
  {
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
    if (adapter->send_stream_id == stream_id ||
        ism_shell_find_stream(&adapter->connection, stream_id) == NULL) return false;
    return ism_shell_dispatch_stream_reset(&adapter->connection, stream_id) == 1;
#else
    if (adapter->send_stream_id != stream_id)
    {
      return false;
    }

    return ism_msquic_adapter_on_send_complete(
      adapter,
      stream_id,
      adapter->send_len,
      true
    );
#endif
  }

  return
    ism_shell_dispatch_stream_reset(
      &adapter->connection,
      stream_id
    ) == 1U;
}

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
bool ism_msquic_adapter_capture_send(ism_msquic_adapter *adapter, uint64_t id,
                                   uint8_t *data, uint32_t length, bool fin,
                                   ism_msquic_send_receipt *receipt)
{
  if (adapter == NULL || receipt == NULL || !adapter->send_in_flight ||
      !adapter->connection.send_pending || adapter->send_stream_id != id ||
      adapter->send_buffer != data || adapter->send_len != length ||
      adapter->connection.send_descriptor.fin != (fin ? 1 : 0)) return false;
  *receipt = adapter->send_receipt;
  return true;
}

bool ism_msquic_adapter_on_send_notification(ism_msquic_adapter *adapter,
                                           ism_msquic_send_receipt receipt, bool dropped)
{
  if (adapter == NULL || !adapter->send_in_flight || receipt.length != adapter->send_len ||
      !ism_pulse_shell_send_finish(&adapter->connection, receipt.session, receipt.notification, dropped)) return false;
  adapter->send_in_flight = false;
  adapter->send_stream_id = 0;
  adapter->send_len = 0;
  return true;
}

bool ism_msquic_adapter_dispose(ism_msquic_adapter *adapter)
{
  return adapter != NULL && !adapter->send_in_flight && ism_pulse_shell_send_dispose(&adapter->connection);
}
#endif
