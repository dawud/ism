#ifndef ISM_PULSE_WORKER_ADAPTER_H
#define ISM_PULSE_WORKER_ADAPTER_H

#include "ism_shell.h"

/* The caller supplies a live connection and separate writable response storage.
 * The capacity must describe the response storage.
 * Serialize calls with receive, reset, send, and completion operations.
 * The adapter rejects all pending sends, including requests for unrelated streams.
 * The function preserves connection metadata and message bytes.
 * The function does not submit a send or retain the response pointer.
 * Numeric range checks do not establish allocation provenance or exclusive ownership.
 */
uint32_t ism_pulse_shell_worker_prepare(
  ism_shell_connection *conn, uint64_t stream_id,
  uint8_t *response, uint32_t capacity);

/* These functions use the same connection and response contract. */
uint32_t ism_pulse_shell_worker_prepare_error(
  ism_shell_connection *conn, uint64_t stream_id,
  uint8_t *response, uint32_t capacity);
uint32_t ism_pulse_shell_worker_prepare_empty_noerror(
  ism_shell_connection *conn, uint64_t stream_id,
  uint8_t *response, uint32_t capacity);

#endif
