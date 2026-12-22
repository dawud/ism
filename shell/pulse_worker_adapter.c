#include "pulse_worker_adapter.h"
#include "pulse_table_adapter.h"
#include "ism_pulse_worker.h"
#include "pulse_response_ranges.h"
#if defined(ISM_USE_PULSE_PARSER) && ISM_USE_PULSE_PARSER
#if !defined(ISM_USE_PULSE_GUARDED_INGRESS) || !ISM_USE_PULSE_GUARDED_INGRESS
#error "The parser requires the guarded ingress path."
#endif
#include "parser_worker.h"
#endif

static uint32_t prepare(
  uint8_t mode, ism_pulse_worker_parser parse,
  ism_shell_connection *conn, uint64_t stream_id,
  uint8_t *response, uint32_t capacity)
{
  if (!ism_response_disjoint(conn, sizeof *conn, response, capacity) ||
      (uintptr_t)conn % _Alignof(ism_shell_connection) != 0 ||
      conn->send_retired || conn->send_pending ||
      ism_pulse_worker_abi_version() != ISM_PULSE_WORKER_ABI_VERSION) return 0;
  ism_pulse_table table;
  if (!ism_pulse_table_snapshot(conn, &table)) return 0;
  return ism_pulse_worker_dispatch(&table, stream_id, mode, parse, response, capacity, capacity);
}

uint32_t ism_pulse_shell_worker_prepare(
  ism_shell_connection *conn, uint64_t stream_id, uint8_t *response, uint32_t capacity)
{
#if defined(ISM_USE_PULSE_PARSER) && ISM_USE_PULSE_PARSER
  return prepare(ISM_PULSE_WORKER_PARSED, ism_parser_worker_parse, conn, stream_id, response, capacity);
#else
  return prepare(ISM_PULSE_WORKER_VALIDATED, NULL, conn, stream_id, response, capacity);
#endif
}

uint32_t ism_pulse_shell_worker_prepare_error(
  ism_shell_connection *conn, uint64_t stream_id, uint8_t *response, uint32_t capacity)
{
  return prepare(ISM_PULSE_WORKER_FORMERR, NULL, conn, stream_id, response, capacity);
}

uint32_t ism_pulse_shell_worker_prepare_empty_noerror(
  ism_shell_connection *conn, uint64_t stream_id, uint8_t *response, uint32_t capacity)
{
  return prepare(ISM_PULSE_WORKER_EMPTY_NOERROR, NULL, conn, stream_id, response, capacity);
}
