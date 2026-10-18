#include "pulse_worker_adapter.h"
#include "pulse_table_adapter.h"
#include "ism_pulse_worker.h"
#include "pulse_response_ranges.h"

typedef uint32_t (*worker_builder)(uint8_t *, size_t, uint32_t, uint8_t *, size_t, uint32_t);

static uint32_t prepare(
  worker_builder build,
  ism_shell_connection *conn, uint64_t stream_id,
  uint8_t *response, uint32_t capacity)
{
  if (!ism_response_disjoint(conn, sizeof *conn, response, capacity) ||
      (uintptr_t)conn % _Alignof(ism_shell_connection) != 0 ||
      conn->send_retired || conn->send_pending ||
      ism_pulse_worker_abi_version() != ISM_PULSE_WORKER_ABI_VERSION) return 0;
  DNS_QUIC_StreamMapping_stream_context *stream = ism_pulse_table_find(conn, stream_id);
  if (stream == NULL || stream->sc_phase.tag != DNS_QUIC_StreamMapping_Processing) return 0;
  for (uint32_t i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) {
    ism_shell_stream *slot = &conn->streams[i];
    if (stream == &slot->ctx) {
      if (!slot->active || stream->sc_buf != slot->message_buffer ||
          stream->sc_phase.case_Processing > sizeof slot->message_buffer) return 0;
      return build(slot->message_buffer, sizeof slot->message_buffer,
        stream->sc_phase.case_Processing, response, capacity, capacity);
    }
  }
  return 0;
}

uint32_t ism_pulse_shell_worker_prepare(
  ism_shell_connection *conn, uint64_t stream_id, uint8_t *response, uint32_t capacity)
{
  return prepare(ism_pulse_worker_prepare, conn, stream_id, response, capacity);
}

uint32_t ism_pulse_shell_worker_prepare_error(
  ism_shell_connection *conn, uint64_t stream_id, uint8_t *response, uint32_t capacity)
{
  return prepare(ism_pulse_worker_prepare_error, conn, stream_id, response, capacity);
}

uint32_t ism_pulse_shell_worker_prepare_empty_noerror(
  ism_shell_connection *conn, uint64_t stream_id, uint8_t *response, uint32_t capacity)
{
  return prepare(ism_pulse_worker_prepare_empty_noerror, conn, stream_id, response, capacity);
}
