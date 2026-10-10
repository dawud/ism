#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "msquic_runtime.h"

typedef struct runtime_send_capture_s
{
  bool called;
  uint64_t stream_id;
  uint32_t len;
  bool fin;
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  ism_msquic_adapter *owner;
  ism_msquic_send_receipt receipt;
#endif
}
runtime_send_capture;

static bool
runtime_fake_send(
  void *ctx,
  uint64_t stream_id,
  uint8_t *data,
  uint32_t len,
  bool fin
)
{
  runtime_send_capture *capture = (runtime_send_capture *)ctx;
  if (capture == 0 || data == 0)
  {
    return false;
  }

  capture->called = true;
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  if (!ism_msquic_adapter_capture_send(capture->owner, stream_id, data, len, fin, &capture->receipt)) return false;
#endif
  capture->stream_id = stream_id;
  capture->len = len;
  capture->fin = fin;
  return true;
}

bool ism_smoke_msquic_runtime(void)
{
  ism_msquic_adapter adapter;
  ism_shell_event events[1];
  ism_shell_event_queue queue;
  ism_msquic_runtime_stream runtime;
  runtime_send_capture capture = { 0 };
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  capture.owner = &adapter;
#endif
  uint8_t response[128] = { 0U };
  uint8_t send_buffer[128] = { 0U };
  uint8_t ingress_buffer[64] = { 0U };
  uint8_t undersized_ingress_buffer[1] = { 0U };
  uint8_t reset_response[128] = { 0U };
  uint8_t reset_send_buffer[128] = { 0U };
  uint8_t reset_ingress_buffer[4] = { 0U };
  uint8_t exact_a_query[] = {
    0x00U, 0x21U,
    0x00U, 0x00U,
    0x01U, 0x00U,
    0x00U, 0x01U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x03U, 0x77U, 0x77U, 0x77U,
    0x07U, 0x65U, 0x78U, 0x61U, 0x6dU, 0x70U, 0x6cU, 0x65U,
    0x03U, 0x63U, 0x6fU, 0x6dU,
    0x00U,
    0x00U, 0x01U,
    0x00U, 0x01U
  };
  uint8_t expected_validated_stream_response[] = {
    0x00U, 0x21U,
    0x00U, 0x00U,
    0x81U, 0x00U,
    0x00U, 0x01U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x03U, 0x77U, 0x77U, 0x77U,
    0x07U, 0x65U, 0x78U, 0x61U, 0x6dU, 0x70U, 0x6cU, 0x65U,
    0x03U, 0x63U, 0x6fU, 0x6dU,
    0x00U,
    0x00U, 0x01U,
    0x00U, 0x01U
  };
  ism_msquic_runtime_buffer buffers[] = {
    {
      .data = exact_a_query,
      .len = (uint32_t)sizeof exact_a_query
    }
  };
  uint8_t partial_length_prefix[] = {
    0x00U
  };
  ism_msquic_runtime_buffer reset_buffers[] = {
    {
      .data = partial_length_prefix,
      .len = (uint32_t)sizeof partial_length_prefix
    }
  };
  const uint64_t stream_id = 31U;
  const uint64_t reset_stream_id = 37U;

  ism_msquic_adapter_init(
    &adapter,
    response,
    (uint32_t)sizeof response,
    send_buffer,
    (uint32_t)sizeof send_buffer,
    runtime_fake_send,
    &capture
  );
  ism_shell_event_queue_init(&queue, events, 1U);
  ism_msquic_runtime_stream_init(
    &runtime,
    &adapter,
    &queue,
    stream_id,
    ingress_buffer,
    (uint32_t)sizeof ingress_buffer
  );

  if (!ism_msquic_runtime_on_receive(
        &runtime,
        buffers,
        (uint32_t)(sizeof buffers / sizeof buffers[0])
      ) ||
      capture.called ||
      !ism_msquic_runtime_on_fin(&runtime) ||
      !capture.called ||
      capture.stream_id != stream_id ||
      capture.len != (uint32_t)sizeof expected_validated_stream_response ||
      !capture.fin ||
      memcmp(
        ingress_buffer,
        exact_a_query,
        sizeof exact_a_query
      ) != 0 ||
      memcmp(
        send_buffer,
        expected_validated_stream_response,
        sizeof expected_validated_stream_response
      ) != 0 ||
      ism_shell_event_queue_len(&queue) != 0U)
  {
    return false;
  }

  memset(exact_a_query, 0, sizeof exact_a_query);

  if (
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
      !ism_msquic_runtime_on_send_notification(&runtime, capture.receipt, false) ||
#else
      !ism_msquic_runtime_on_send_complete(
        &runtime,
        capture.len,
        false
      ) ||
#endif
      adapter.connection.ctx.cc_num != 0U ||
      ism_shell_event_queue_len(&queue) != 0U)
  {
    return false;
  }

  capture = (runtime_send_capture){ 0 };
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  if (!ism_msquic_adapter_dispose(&adapter)) return false;
  capture.owner = &adapter;
#endif
  ism_msquic_adapter_init(
    &adapter,
    reset_response,
    (uint32_t)sizeof reset_response,
    reset_send_buffer,
    (uint32_t)sizeof reset_send_buffer,
    runtime_fake_send,
    &capture
  );
  ism_shell_event_queue_init(&queue, events, 1U);
  ism_msquic_runtime_stream_init(
    &runtime,
    &adapter,
    &queue,
    reset_stream_id,
    reset_ingress_buffer,
    (uint32_t)sizeof reset_ingress_buffer
  );

  if (!ism_msquic_runtime_on_receive(
        &runtime,
        reset_buffers,
        (uint32_t)(sizeof reset_buffers / sizeof reset_buffers[0])
      ) ||
      capture.called ||
      adapter.connection.ctx.cc_num != 1U ||
      !ism_msquic_runtime_on_stream_reset(&runtime) ||
      adapter.connection.ctx.cc_num != 0U ||
      !ism_msquic_runtime_on_stream_reset(&runtime) ||
      ism_shell_event_queue_len(&queue) != 0U)
  {
    return false;
  }

  ism_shell_event_queue_init(&queue, events, 1U);
  ism_msquic_runtime_stream_init(
    &runtime,
    &adapter,
    &queue,
    stream_id,
    undersized_ingress_buffer,
    (uint32_t)sizeof undersized_ingress_buffer
  );

  if (ism_msquic_runtime_on_receive(
        &runtime,
        buffers,
        (uint32_t)(sizeof buffers / sizeof buffers[0])
      ) ||
      ism_shell_event_queue_len(&queue) != 0U)
  {
    return false;
  }

  return true;
}
