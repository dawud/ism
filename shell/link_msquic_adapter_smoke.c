#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "msquic_adapter.h"

typedef struct fake_msquic_send_s
{
  bool called;
  uint32_t calls;
  uint64_t stream_id;
  uint32_t len;
  bool fin;
  uint8_t first;
  uint8_t second;
  uint8_t rcode_low;
  bool fail;
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  ism_msquic_adapter *owner;
  ism_msquic_send_receipt receipt;
#endif
}
fake_msquic_send;

static bool
fake_send(
  void *ctx,
  uint64_t stream_id,
  uint8_t *data,
  uint32_t len,
  bool fin
)
{
  fake_msquic_send *capture = (fake_msquic_send *)ctx;
  if (capture == 0)
  {
    return false;
  }
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  if (!ism_msquic_adapter_capture_send(capture->owner, stream_id, data, len, fin, &capture->receipt)) return false;
#endif

  capture->called = true;
  capture->calls++;
  capture->stream_id = stream_id;
  capture->len = len;
  capture->fin = fin;

  if (len > 0U)
  {
    capture->first = data[0];
  }
  if (len > 1U)
  {
    capture->second = data[1];
  }
  if (len > 5U)
  {
    capture->rcode_low = data[5];
  }

  return !capture->fail;
}

static bool test_complete(ism_msquic_adapter *adapter, uint64_t id, uint32_t length, bool dropped)
{
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  ism_msquic_send_receipt receipt = ((fake_msquic_send *)adapter->send_ctx)->receipt;
  receipt.notification.stream_id = id;
  receipt.length = length;
  return ism_msquic_adapter_on_send_notification(adapter, receipt, dropped);
#else
  return ism_msquic_adapter_on_send_complete(adapter, id, length, dropped);
#endif
}

static bool test_reset_after_release(ism_msquic_adapter *adapter, uint64_t id)
{
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  if (ism_msquic_adapter_on_stream_reset(adapter, id) || !adapter->send_in_flight) return false;
  return test_complete(adapter, id, adapter->send_len, true);
#else
  return ism_msquic_adapter_on_stream_reset(adapter, id);
#endif
}

static uint8_t ingest_with_fin(ism_msquic_adapter *adapter, uint64_t id,
                               uint8_t *data, uint32_t len)
{
  uint8_t phase = ism_msquic_adapter_on_authenticated_stream_bytes(adapter, id, data, len);
  return phase == 4U ? ism_msquic_adapter_on_authenticated_stream_fin(adapter, id) : phase;
}

bool ism_smoke_msquic_adapter(void)
{
  ism_msquic_adapter adapter;
  ism_msquic_adapter invalid_adapter;
  ism_msquic_adapter capped_adapter;
  ism_msquic_adapter reset_adapter;
  ism_msquic_adapter failed_send_adapter;
  uint8_t response[128] = { 0U };
  uint8_t send_buffer[128] = { 0U };
  uint8_t invalid_response[128] = { 0U };
  uint8_t invalid_send_buffer[128] = { 0U };
  uint8_t capped_response[1] = { 0U };
  uint8_t capped_send[1] = { 0U };
  uint8_t reset_response[128] = { 0U };
  uint8_t reset_send_buffer[128] = { 0U };
  uint8_t failed_send_response[128] = { 0U };
  uint8_t failed_send_buffer[128] = { 0U };
  fake_msquic_send capture = { 0 };
  fake_msquic_send invalid_capture = { 0 };
  fake_msquic_send reset_capture = { 0 };
  fake_msquic_send failed_send_capture = { .fail = true };
#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  capture.owner = &adapter;
  invalid_capture.owner = &invalid_adapter;
  reset_capture.owner = &reset_adapter;
  failed_send_capture.owner = &failed_send_adapter;
#endif
  uint8_t expected_formerr_stream[] = {
    0x00U, 0x0cU,
    0x00U, 0x00U,
    0x81U, 0x01U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U, 0x00U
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
  uint8_t invalid_header_query[] = {
    0x00U, 0x0cU,
    0x00U, 0x00U,
    0x01U, 0x00U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U, 0x00U
  };
  uint8_t partial_length_prefix[] = {
    0x00U
  };
  const uint64_t stream_id = 17U;
  const uint64_t invalid_stream_id = 19U;
  const uint64_t reset_stream_id = 23U;

  ism_msquic_adapter_init(
    &adapter,
    response,
    (uint32_t)sizeof response,
    send_buffer,
    (uint32_t)sizeof send_buffer,
    fake_send,
    &capture
  );

  uint8_t phase =
    ingest_with_fin(
      &adapter,
      stream_id,
      exact_a_query,
      (uint32_t)sizeof exact_a_query
    );

  if (phase != 2U ||
      !capture.called ||
      capture.stream_id != stream_id ||
      capture.calls != 1U ||
      capture.len != (uint32_t)sizeof expected_validated_stream_response ||
      !capture.fin ||
      !adapter.send_in_flight ||
      adapter.send_stream_id != stream_id ||
      adapter.send_len != capture.len ||
      capture.first != 0x00U ||
      capture.second != 0x21U ||
      capture.rcode_low != 0x00U ||
      memcmp(
        send_buffer,
        expected_validated_stream_response,
        sizeof expected_validated_stream_response
      ) != 0)
  {
    return false;
  }

  if (ism_msquic_adapter_prepare_ready_response(
        &adapter,
        stream_id
      ) != 0U ||
      capture.calls != 1U ||
      !adapter.send_in_flight)
  {
    return false;
  }

  if (test_complete(
        &adapter,
        stream_id + 1U,
        capture.len,
        false
      ) ||
      !adapter.send_in_flight)
  {
    return false;
  }

  if (ism_msquic_adapter_on_stream_reset(
        &adapter,
        stream_id + 1U
      ) ||
      !adapter.send_in_flight)
  {
    return false;
  }

  if (test_complete(
        &adapter,
        stream_id,
        capture.len + 1U,
        false
      ) ||
      !adapter.send_in_flight)
  {
    return false;
  }

  if (!test_reset_after_release(
        &adapter,
        stream_id
      ) ||
      adapter.send_in_flight ||
      adapter.send_len != 0U ||
      adapter.connection.ctx.cc_num != 0U)
  {
    return false;
  }

  if (!ism_msquic_adapter_on_stream_reset(
        &adapter,
        stream_id
      ) ||
      adapter.connection.ctx.cc_num != 0U)
  {
    return false;
  }

  ism_msquic_adapter_init(
    &invalid_adapter,
    invalid_response,
    (uint32_t)sizeof invalid_response,
    invalid_send_buffer,
    (uint32_t)sizeof invalid_send_buffer,
    fake_send,
    &invalid_capture
  );

  uint8_t invalid_phase =
    ingest_with_fin(
      &invalid_adapter,
      invalid_stream_id,
      invalid_header_query,
      (uint32_t)sizeof invalid_header_query
    );

  if (invalid_phase != 2U ||
      !invalid_capture.called ||
      invalid_capture.stream_id != invalid_stream_id ||
      invalid_capture.calls != 1U ||
      invalid_capture.len != (uint32_t)sizeof expected_formerr_stream ||
      !invalid_capture.fin ||
      !invalid_adapter.send_in_flight ||
      invalid_adapter.send_stream_id != invalid_stream_id ||
      invalid_adapter.send_len != invalid_capture.len ||
      invalid_capture.first != 0x00U ||
      invalid_capture.second != 0x0cU ||
      invalid_capture.rcode_low != 0x01U ||
      memcmp(
        invalid_send_buffer,
        expected_formerr_stream,
        sizeof expected_formerr_stream
      ) != 0)
  {
    return false;
  }

  if (!test_complete(
        &invalid_adapter,
        invalid_stream_id,
        invalid_capture.len,
        false
      ) ||
      invalid_adapter.send_in_flight ||
      invalid_adapter.send_len != 0U ||
      invalid_adapter.connection.ctx.cc_num != 0U)
  {
    return false;
  }

  ism_msquic_adapter_init(
    &capped_adapter,
    capped_response,
    0U,
    capped_send,
    0U,
    fake_send,
    &capture
  );

  if (ism_msquic_adapter_prepare_ready_response(
        &capped_adapter,
        stream_id
      ) != 0U ||
      test_complete(
        &capped_adapter,
        stream_id,
        0U,
        false
      ))
  {
    return false;
  }

  ism_msquic_adapter_init(
    &reset_adapter,
    reset_response,
    (uint32_t)sizeof reset_response,
    reset_send_buffer,
    (uint32_t)sizeof reset_send_buffer,
    fake_send,
    &reset_capture
  );

  uint8_t reset_phase =
    ingest_with_fin(
      &reset_adapter,
      reset_stream_id,
      partial_length_prefix,
      (uint32_t)sizeof partial_length_prefix
    );

  if (reset_phase != 0U ||
      reset_capture.calls != 0U ||
      reset_adapter.connection.ctx.cc_num != 1U)
  {
    return false;
  }

  if (!ism_msquic_adapter_on_stream_reset(
        &reset_adapter,
        reset_stream_id
      ) ||
      reset_adapter.connection.ctx.cc_num != 0U ||
      reset_adapter.send_in_flight)
  {
    return false;
  }

  if (!ism_msquic_adapter_on_stream_reset(
        &reset_adapter,
        reset_stream_id
      ) ||
      reset_adapter.connection.ctx.cc_num != 0U)
  {
    return false;
  }

  ism_msquic_adapter_init(
    &failed_send_adapter,
    failed_send_response,
    (uint32_t)sizeof failed_send_response,
    failed_send_buffer,
    (uint32_t)sizeof failed_send_buffer,
    fake_send,
    &failed_send_capture
  );

  if (ingest_with_fin(
        &failed_send_adapter,
        stream_id,
        exact_a_query,
        (uint32_t)sizeof exact_a_query
      ) != 2U ||
      failed_send_capture.calls != 1U ||
      failed_send_adapter.send_in_flight ||
      failed_send_adapter.send_stream_id != 0U ||
      failed_send_adapter.send_len != 0U ||
      failed_send_adapter.connection.ctx.cc_num != 0U)
  {
    return false;
  }

#if defined(ISM_USE_PULSE_SEND) && ISM_USE_PULSE_SEND
  if (!ism_msquic_adapter_dispose(&adapter) || !ism_msquic_adapter_dispose(&invalid_adapter) ||
      !ism_msquic_adapter_dispose(&capped_adapter) || !ism_msquic_adapter_dispose(&reset_adapter) ||
      !ism_msquic_adapter_dispose(&failed_send_adapter)) return false;
#endif
  return true;
}
