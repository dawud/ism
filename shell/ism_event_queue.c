#include "ism_event_queue.h"

#include <stddef.h>
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
#include "pulse_response_ranges.h"
#endif

static bool
ism_shell_event_queue_has_storage(const ism_shell_event_queue *queue)
{
  return queue != NULL && queue->events != NULL && queue->capacity > 0U;
}

static bool
ism_shell_event_queue_enqueue(
  ism_shell_event_queue *queue,
  ism_shell_event event
)
{
  if (!ism_shell_event_queue_has_storage(queue) ||
      queue->count >= queue->capacity)
  {
    return false;
  }

  uint32_t tail = queue->head + queue->count;
  if (tail >= queue->capacity)
  {
    tail -= queue->capacity;
  }

  queue->events[tail] = event;
  queue->count++;
  return true;
}

void
ism_shell_event_queue_init(
  ism_shell_event_queue *queue,
  ism_shell_event *events,
  uint32_t capacity
)
{
  if (queue == NULL)
  {
    return;
  }

  queue->events = events;
  queue->capacity = capacity;
  queue->head = 0U;
  queue->count = 0U;
}

uint32_t
ism_shell_event_queue_len(const ism_shell_event_queue *queue)
{
  if (queue == NULL)
  {
    return 0U;
  }

  return queue->count;
}

bool
ism_shell_event_queue_enqueue_authenticated_stream_bytes(
  ism_shell_event_queue *queue,
  uint64_t stream_id,
  uint8_t *data,
  uint32_t len
)
{
  if (data == NULL && len > 0U)
  {
    return false;
  }

  return ism_shell_event_queue_enqueue(queue, (ism_shell_event){
    .kind = ISM_SHELL_EVENT_AUTHENTICATED_STREAM_BYTES,
    .stream_id = stream_id,
    .data = data,
    .len = len,
    .dropped = false
  });
}

bool
ism_shell_event_queue_enqueue_authenticated_stream_fin(
  ism_shell_event_queue *queue, uint64_t stream_id)
{
  return ism_shell_event_queue_enqueue(queue, (ism_shell_event){
    .kind = ISM_SHELL_EVENT_AUTHENTICATED_STREAM_FIN,
    .stream_id = stream_id
  });
}

#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
bool ism_shell_event_queue_enqueue_authenticated_stream_fragment(ism_shell_event_queue *queue,
  uint64_t stream_id, uint8_t *data, uint32_t capacity, uint32_t len, bool fin)
{
  if (len > capacity || (len != 0 && data == NULL)) return false;
  return ism_shell_event_queue_enqueue(queue, (ism_shell_event){
    .kind = ISM_SHELL_EVENT_AUTHENTICATED_STREAM_FRAGMENT, .stream_id = stream_id,
    .data = data, .input_capacity = capacity, .len = len, .fin = fin});
}
#endif

bool
ism_shell_event_queue_enqueue_ready_response(
  ism_shell_event_queue *queue,
  uint64_t stream_id
)
{
  return ism_shell_event_queue_enqueue(queue, (ism_shell_event){
    .kind = ISM_SHELL_EVENT_READY_RESPONSE,
    .stream_id = stream_id,
    .data = NULL,
    .len = 0U,
    .dropped = false
  });
}

bool
ism_shell_event_queue_enqueue_send_complete(
  ism_shell_event_queue *queue,
  uint64_t stream_id,
  uint32_t response_len,
  bool dropped
)
{
  return ism_shell_event_queue_enqueue(queue, (ism_shell_event){
    .kind = ISM_SHELL_EVENT_SEND_COMPLETE,
    .stream_id = stream_id,
    .data = NULL,
    .len = response_len,
    .dropped = dropped
  });
}

bool
ism_shell_event_queue_enqueue_stream_reset(
  ism_shell_event_queue *queue,
  uint64_t stream_id
)
{
  return ism_shell_event_queue_enqueue(queue, (ism_shell_event){
    .kind = ISM_SHELL_EVENT_STREAM_RESET,
    .stream_id = stream_id,
    .data = NULL,
    .len = 0U,
    .dropped = true
  });
}

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
bool ism_shell_event_queue_enqueue_send_notification(ism_shell_event_queue *queue,
                                                    ism_msquic_send_receipt receipt, bool dropped)
{
  if (receipt.session == NULL || receipt.notification.generation == 0) return false;
  return ism_shell_event_queue_enqueue(queue, (ism_shell_event){
    .kind = ISM_SHELL_EVENT_SEND_COMPLETE, .stream_id = receipt.notification.stream_id,
    .len = receipt.length, .dropped = dropped, .receipt = receipt});
}
#endif

bool
ism_shell_event_queue_dequeue(
  ism_shell_event_queue *queue,
  ism_shell_event *event
)
{
  if (!ism_shell_event_queue_has_storage(queue) ||
      event == NULL ||
      queue->count == 0U)
  {
    return false;
  }

  *event = queue->events[queue->head];
  queue->head++;
  if (queue->head >= queue->capacity)
  {
    queue->head = 0U;
  }
  queue->count--;
  return true;
}

bool
ism_shell_event_queue_dispatch_one(
  ism_shell_event_queue *queue,
  ism_msquic_adapter *adapter
)
{
  ism_shell_event event;

  if (adapter == NULL ||
      !ism_shell_event_queue_dequeue(queue, &event))
  {
    return false;
  }

  switch (event.kind)
  {
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
    case ISM_SHELL_EVENT_AUTHENTICATED_STREAM_FRAGMENT:
    {
      if (event.len != 0 &&
          (!ism_response_disjoint(event.data, event.input_capacity, adapter, sizeof *adapter) ||
           !ism_response_disjoint(event.data, event.input_capacity, adapter->response_buffer, adapter->response_capacity) ||
           !ism_response_disjoint(event.data, event.input_capacity, adapter->send_buffer, adapter->send_capacity)))
        return false;
      uint8_t phase = ism_shell_on_authenticated_stream_fragment(&adapter->connection,
        event.stream_id, event.data, event.input_capacity, event.len, event.fin);
      if (phase == 2U) {
        if (!event.fin) return ism_msquic_adapter_prepare_ready_response(adapter, event.stream_id) > 0U;
        if (!adapter->send_in_flight) (void)ism_msquic_adapter_prepare_ready_response(adapter, event.stream_id);
      }
      return phase != 3U;
    }
#endif
    case ISM_SHELL_EVENT_AUTHENTICATED_STREAM_BYTES:
    {
      uint8_t phase =
        ism_shell_dispatch_authenticated_stream_data(
          &adapter->connection,
          event.stream_id,
          event.data,
          event.len
        );

      if (phase == 2U)
      {
        return ism_msquic_adapter_prepare_ready_response(
          adapter,
          event.stream_id
        ) > 0U;
      }

      return phase != 3U;
    }

    case ISM_SHELL_EVENT_AUTHENTICATED_STREAM_FIN:
      return ism_msquic_adapter_on_authenticated_stream_fin(adapter, event.stream_id) == 2U;

    case ISM_SHELL_EVENT_READY_RESPONSE:
      (void)ism_msquic_adapter_prepare_ready_response(
        adapter,
        event.stream_id
      );
      return true;

    case ISM_SHELL_EVENT_SEND_COMPLETE:
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
      return ism_msquic_adapter_on_send_notification(adapter, event.receipt, event.dropped);
#else
      return ism_msquic_adapter_on_send_complete(
        adapter,
        event.stream_id,
        event.len,
        event.dropped
      );
#endif

    case ISM_SHELL_EVENT_STREAM_RESET:
      return ism_msquic_adapter_on_stream_reset(
        adapter,
        event.stream_id
      );

    default:
      return false;
  }
}

uint32_t
ism_shell_event_queue_dispatch_all(
  ism_shell_event_queue *queue,
  ism_msquic_adapter *adapter,
  uint32_t max_events
)
{
  uint32_t dispatched = 0U;

  while (dispatched < max_events &&
         ism_shell_event_queue_len(queue) > 0U)
  {
    if (!ism_shell_event_queue_dispatch_one(queue, adapter))
    {
      break;
    }

    dispatched++;
  }

  return dispatched;
}
