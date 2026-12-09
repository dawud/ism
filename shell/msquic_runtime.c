#include "msquic_runtime.h"

#include <stddef.h>
#include <string.h>
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
#include "pulse_response_ranges.h"
#include "pulse_send_adapter.h"
#endif

void
ism_msquic_runtime_stream_init(
  ism_msquic_runtime_stream *runtime,
  ism_msquic_adapter *adapter,
  ism_shell_event_queue *queue,
  uint64_t stream_id,
  uint8_t *ingress_buffer,
  uint32_t ingress_capacity
)
{
  if (runtime == NULL)
  {
    return;
  }

  runtime->adapter = adapter;
  runtime->queue = queue;
  runtime->stream_id = stream_id;
  runtime->ingress_buffer = ingress_buffer;
  runtime->ingress_capacity = ingress_capacity;
  runtime->received_fin = false;
#if ISM_ENABLE_MSQUIC
  runtime->api = NULL;
  runtime->stream = 0;
  runtime->connection = 0;
  runtime->send_buffer = (QUIC_BUFFER){ 0 };
  runtime->send_context = (ism_msquic_runtime_send_context){ 0 };
  runtime->send_in_flight = false;
  runtime->reset_pending = false;
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  runtime->shutdown_complete = false;
#endif
#endif
}

static bool
ism_msquic_runtime_copy_enqueue_and_dispatch(
  ism_msquic_runtime_stream *runtime,
  uint8_t *data,
  uint32_t len
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
  , bool fin
#endif
)
{
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
  if (runtime == NULL || runtime->adapter == NULL || runtime->queue == NULL) return false;
  if (runtime->received_fin) return len == 0;
  ism_msquic_adapter *adapter = runtime->adapter;
  ism_shell_event_queue *queue = runtime->queue;
  if (queue->count != 0 || queue->events == NULL || queue->capacity == 0 ||
      ism_pulse_shell_send_locked(&adapter->connection, runtime->stream_id)) return false;
  /* Check receive storage before copying bytes or changing queued metadata.
     The caller still supplies live storage and serializes callbacks. */
  if (len != 0) {
    size_t capacity = runtime->ingress_capacity;
    size_t event_bytes = (size_t)queue->capacity * sizeof *queue->events;
    if (event_bytes / queue->capacity != sizeof *queue->events || len > capacity ||
        !ism_response_disjoint(runtime->ingress_buffer, capacity, data, len) ||
        !ism_response_disjoint(runtime->ingress_buffer, capacity, runtime, sizeof *runtime) ||
        !ism_response_disjoint(runtime->ingress_buffer, capacity, adapter, sizeof *adapter) ||
        !ism_response_disjoint(runtime->ingress_buffer, capacity, queue, sizeof *queue) ||
        !ism_response_disjoint(runtime->ingress_buffer, capacity, queue->events, event_bytes) ||
        !ism_response_disjoint(runtime->ingress_buffer, capacity, adapter->response_buffer, adapter->response_capacity) ||
        !ism_response_disjoint(runtime->ingress_buffer, capacity, adapter->send_buffer, adapter->send_capacity))
      return false;
#if defined(ISM_USE_PULSE_GUARDED_INGRESS) && ISM_USE_PULSE_GUARDED_INGRESS
    if (adapter->connection.send_pending &&
        !ism_pulse_shell_send_check_input(&adapter->connection, runtime->ingress_buffer, runtime->ingress_capacity))
      return false;
#endif
    memcpy(runtime->ingress_buffer, data, len);
  }
  bool accepted = ism_shell_event_queue_enqueue_authenticated_stream_fragment(queue, runtime->stream_id,
    len == 0 ? NULL : runtime->ingress_buffer, len == 0 ? 0 : runtime->ingress_capacity, len, fin) &&
    ism_shell_event_queue_dispatch_one(queue, adapter);
  if (fin && accepted) runtime->received_fin = true;
  return accepted;
#else
  if (runtime == NULL ||
      runtime->ingress_buffer == NULL ||
      data == NULL ||
      len > runtime->ingress_capacity ||
      ism_shell_event_queue_len(runtime->queue) != 0U ||
      (runtime->received_fin && len > 0U))
  {
    return false;
  }

  memcpy(runtime->ingress_buffer, data, len);

  return
    ism_shell_event_queue_enqueue_authenticated_stream_bytes(
      runtime->queue,
      runtime->stream_id,
      runtime->ingress_buffer,
      len
    ) &&
    ism_shell_event_queue_dispatch_one(
      runtime->queue,
      runtime->adapter
    );
#endif
}

bool
ism_msquic_runtime_on_receive(
  ism_msquic_runtime_stream *runtime,
  const ism_msquic_runtime_buffer *buffers,
  uint32_t buffer_count
)
{
  if (runtime == NULL ||
      runtime->adapter == NULL ||
      runtime->queue == NULL ||
      (buffers == NULL && buffer_count > 0U))
  {
    return false;
  }

  for (uint32_t i = 0U; i < buffer_count; i++)
  {
    if (buffers[i].len == 0U)
    {
      continue;
    }

    if (buffers[i].data == NULL ||
        !ism_msquic_runtime_copy_enqueue_and_dispatch(
          runtime,
          buffers[i].data,
          buffers[i].len
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
          , false
#endif
        ))
    {
      return false;
    }
  }

  return true;
}

bool
ism_msquic_runtime_on_fin(ism_msquic_runtime_stream *runtime)
{
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
  return ism_msquic_runtime_copy_enqueue_and_dispatch(runtime, NULL, 0, true);
#else
  if (runtime == NULL || runtime->adapter == NULL || runtime->queue == NULL)
  {
    return false;
  }
  if (runtime->received_fin)
  {
    return true; /* MsQuic may report both RECEIVE/FIN and PEER_SEND_SHUTDOWN. */
  }
  if (ism_shell_event_queue_len(runtime->queue) != 0U)
  {
    return false;
  }
  bool accepted = ism_shell_event_queue_enqueue_authenticated_stream_fin(
    runtime->queue, runtime->stream_id) &&
    ism_shell_event_queue_dispatch_one(runtime->queue, runtime->adapter);
  runtime->received_fin = accepted;
  return accepted;
#endif
}

bool
ism_msquic_runtime_on_send_complete(
  ism_msquic_runtime_stream *runtime,
  uint32_t response_len,
  bool dropped
)
{
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  (void)runtime; (void)response_len; (void)dropped;
  return false;
#else
  if (runtime == NULL ||
      runtime->adapter == NULL ||
      runtime->queue == NULL)
  {
    return false;
  }

  return
    ism_shell_event_queue_enqueue_send_complete(
      runtime->queue,
      runtime->stream_id,
      response_len,
      dropped
    ) &&
    ism_shell_event_queue_dispatch_one(
      runtime->queue,
      runtime->adapter
    );
#endif
}

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
bool ism_msquic_runtime_on_send_notification(ism_msquic_runtime_stream *runtime,
                                           ism_msquic_send_receipt receipt, bool dropped)
{
  if (runtime == NULL || runtime->adapter == NULL || runtime->queue == NULL ||
      runtime->stream_id != receipt.notification.stream_id) return false;
  /* A full queue must not discard a truthful completion. Leave unrelated queued events in place. */
  if (ism_shell_event_queue_len(runtime->queue) != 0)
    return ism_msquic_adapter_on_send_notification(runtime->adapter, receipt, dropped);
  return ism_shell_event_queue_enqueue_send_notification(runtime->queue, receipt, dropped) &&
    ism_shell_event_queue_dispatch_one(runtime->queue, runtime->adapter);
}
#endif

bool
ism_msquic_runtime_on_stream_reset(
  ism_msquic_runtime_stream *runtime
)
{
  if (runtime == NULL ||
      runtime->adapter == NULL ||
      runtime->queue == NULL)
  {
    return false;
  }

  return
    ism_shell_event_queue_enqueue_stream_reset(
      runtime->queue,
      runtime->stream_id
    ) &&
    ism_shell_event_queue_dispatch_one(
      runtime->queue,
      runtime->adapter
    );
}

#if ISM_ENABLE_MSQUIC
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
_Static_assert(UINTPTR_MAX == UINT64_MAX, "send cookies require native 64-bit pointers");
/* The generation is an opaque value on the reviewed native target. Never dereference the cookie. */
void *ism_msquic_runtime_send_cookie(const ism_msquic_runtime_stream *runtime)
{
  return (void *)(uintptr_t)runtime->send_context.receipt.notification.generation;
}
#endif
void
ism_msquic_runtime_bind_msquic_stream(
  ism_msquic_runtime_stream *runtime,
  const QUIC_API_TABLE *api,
  HQUIC stream
)
{
  if (runtime == NULL)
  {
    return;
  }

  runtime->api = api;
  runtime->stream = stream;
}

bool
ism_msquic_runtime_send(
  void *ctx,
  uint64_t stream_id,
  uint8_t *data,
  uint32_t len,
  bool fin
)
{
  ism_msquic_runtime_stream *runtime =
    (ism_msquic_runtime_stream *)ctx;

  if (runtime == NULL ||
      runtime->api == NULL ||
      runtime->api->StreamSend == NULL ||
      runtime->stream == 0 ||
      runtime->stream_id != stream_id ||
      data == NULL ||
      len == 0U ||
      runtime->send_in_flight)
  {
    return false;
  }

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  if (runtime->shutdown_complete ||
      !ism_msquic_adapter_capture_send(runtime->adapter, stream_id, data, len, fin,
                                      &runtime->send_context.receipt)) return false;
  if ((uint64_t)(uintptr_t)ism_msquic_runtime_send_cookie(runtime) !=
      runtime->send_context.receipt.notification.generation) return false;
#endif
  runtime->send_buffer = (QUIC_BUFFER){
    .Length = len,
    .Buffer = data
  };
  runtime->send_context.response_len = len;
  runtime->send_in_flight = true;
  runtime->reset_pending = false;

  QUIC_STATUS status = runtime->api->StreamSend(
    runtime->stream,
    &runtime->send_buffer,
    1U,
    fin ? QUIC_SEND_FLAG_FIN : QUIC_SEND_FLAG_NONE,
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
    ism_msquic_runtime_send_cookie(runtime)
#else
    &runtime->send_context
#endif
  );

  if (QUIC_FAILED(status))
  {
    runtime->send_buffer = (QUIC_BUFFER){ 0 };
    runtime->send_context.response_len = 0U;
    runtime->send_in_flight = false;
    runtime->reset_pending = false;
    return false;
  }

  return true;
}

static bool
ism_msquic_runtime_on_msquic_receive(
  ism_msquic_runtime_stream *runtime,
  const QUIC_STREAM_EVENT *event
)
{
  if (event == NULL ||
      (event->RECEIVE.Buffers == NULL &&
       event->RECEIVE.BufferCount > 0U))
  {
    return false;
  }

#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
  uint32_t last = event->RECEIVE.BufferCount;
  bool fin = (event->RECEIVE.Flags & QUIC_RECEIVE_FLAG_FIN) != 0;
  while (last > 0 && event->RECEIVE.Buffers[last - 1].Length == 0) --last;
#endif

  for (uint32_t i = 0U; i < event->RECEIVE.BufferCount; i++)
  {
    const QUIC_BUFFER *buffer = &event->RECEIVE.Buffers[i];
    if (buffer->Length == 0U)
    {
      continue;
    }

    if (buffer->Buffer == NULL ||
        !ism_msquic_runtime_copy_enqueue_and_dispatch(
          runtime,
          buffer->Buffer,
          buffer->Length
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
          , fin && i + 1 == last
#endif
        ))
    {
      return false;
    }
  }

#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
  return !fin || last != 0 || ism_msquic_runtime_on_fin(runtime);
#else
  return (event->RECEIVE.Flags & QUIC_RECEIVE_FLAG_FIN) == 0 ||
    ism_msquic_runtime_on_fin(runtime);
#endif
}

static QUIC_STATUS
ism_msquic_runtime_protocol_error(ism_msquic_runtime_stream *runtime)
{
  if (runtime->api != NULL && runtime->api->ConnectionShutdown != NULL &&
      runtime->connection != 0)
  {
    runtime->api->ConnectionShutdown(runtime->connection,
      QUIC_CONNECTION_SHUTDOWN_FLAG_NONE, 2U /* DOQ_PROTOCOL_ERROR */);
  }
  return QUIC_STATUS_INVALID_STATE;
}

QUIC_STATUS QUIC_API
ism_msquic_runtime_stream_callback(
  HQUIC stream,
  void *context,
  QUIC_STREAM_EVENT *event
)
{
#if !defined(ISM_USE_PULSE_SEND) || !ISM_USE_PULSE_SEND
  (void)stream;
#endif

  ism_msquic_runtime_stream *runtime =
    (ism_msquic_runtime_stream *)context;

  if (runtime == NULL || event == NULL)
  {
    return QUIC_STATUS_INVALID_PARAMETER;
  }

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  if (runtime->stream == 0 || runtime->stream != stream) return QUIC_STATUS_INVALID_PARAMETER;
#endif

  switch (event->Type)
  {
    case QUIC_STREAM_EVENT_START_COMPLETE:
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
      if (runtime->send_in_flight) return QUIC_STATUS_INVALID_STATE;
#endif
      runtime->stream_id = event->START_COMPLETE.ID;
      return QUIC_STATUS_SUCCESS;

    case QUIC_STREAM_EVENT_RECEIVE:
      return ism_msquic_runtime_on_msquic_receive(runtime, event)
        ? QUIC_STATUS_SUCCESS
        : ism_msquic_runtime_protocol_error(runtime);

    case QUIC_STREAM_EVENT_PEER_SEND_SHUTDOWN:
      return ism_msquic_runtime_on_fin(runtime)
        ? QUIC_STATUS_SUCCESS
        : ism_msquic_runtime_protocol_error(runtime);

    case QUIC_STREAM_EVENT_SEND_COMPLETE:
    {
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
      if (!runtime->send_in_flight || event->SEND_COMPLETE.ClientContext == NULL ||
          event->SEND_COMPLETE.ClientContext != ism_msquic_runtime_send_cookie(runtime))
        return QUIC_STATUS_INVALID_PARAMETER;
      ism_msquic_send_receipt receipt = runtime->send_context.receipt;
      bool dropped = event->SEND_COMPLETE.Canceled != 0 || runtime->reset_pending;
      if (!ism_msquic_runtime_on_send_notification(runtime, receipt, dropped))
        return QUIC_STATUS_INVALID_STATE;
      runtime->send_buffer = (QUIC_BUFFER){0};
      runtime->send_context.response_len = 0;
      runtime->send_in_flight = false;
      runtime->reset_pending = false;
      return QUIC_STATUS_SUCCESS;
#else
      const ism_msquic_runtime_send_context *send_context =
        (const ism_msquic_runtime_send_context *)
          event->SEND_COMPLETE.ClientContext;

      if (send_context == NULL ||
          send_context != &runtime->send_context ||
          !runtime->send_in_flight)
      {
        return QUIC_STATUS_INVALID_PARAMETER;
      }

      uint32_t response_len = send_context->response_len;
      bool dropped = event->SEND_COMPLETE.Canceled != 0 ||
                     runtime->reset_pending;
      runtime->send_buffer = (QUIC_BUFFER){ 0 };
      runtime->send_context.response_len = 0U;
      runtime->send_in_flight = false;
      runtime->reset_pending = false;

      if (!runtime->adapter->send_in_flight)
      {
        return QUIC_STATUS_SUCCESS;
      }

      return
        ism_msquic_runtime_on_send_complete(
          runtime,
          response_len,
          dropped
        )
          ? QUIC_STATUS_SUCCESS
          : QUIC_STATUS_INVALID_STATE;
#endif
    }

    case QUIC_STREAM_EVENT_PEER_SEND_ABORTED:
    case QUIC_STREAM_EVENT_PEER_RECEIVE_ABORTED:
    case QUIC_STREAM_EVENT_SHUTDOWN_COMPLETE:
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
      if (event->Type == QUIC_STREAM_EVENT_SHUTDOWN_COMPLETE) runtime->shutdown_complete = true;
#endif
      if (runtime->send_in_flight)
      {
        runtime->reset_pending = true;
        return QUIC_STATUS_SUCCESS;
      }

      return ism_msquic_runtime_on_stream_reset(runtime)
        ? QUIC_STATUS_SUCCESS
        : QUIC_STATUS_INVALID_STATE;

    default:
      return QUIC_STATUS_SUCCESS;
  }
}
#endif
