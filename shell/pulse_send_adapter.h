#ifndef ISM_PULSE_SEND_ADAPTER_H
#define ISM_PULSE_SEND_ADAPTER_H

#include "ism_shell.h"

/* Serialize all calls on a live connection. Do not move or reinitialize the
 * connection before disposal. Keep byte storage live and separate as the send ABI requires. */
bool ism_pulse_shell_send_locked(const ism_shell_connection *conn, uint64_t id);
ism_stream_context *ism_pulse_shell_send_find(ism_shell_connection *conn, uint64_t id);
ism_stream_context *ism_pulse_shell_send_open(ism_shell_connection *conn, uint64_t id);
uint8_t ism_pulse_shell_send_close(ism_shell_connection *conn, uint64_t id);
bool ism_pulse_shell_send_begin(ism_shell_connection *conn, uint8_t *data,
                              uint32_t capacity, uint32_t length, uint64_t id, bool fin);
bool ism_pulse_shell_send_finish(ism_shell_connection *conn, ism_pulse_send_session *session,
                               ism_pulse_send_notification notification, bool dropped);
bool ism_pulse_shell_send_dispose(ism_shell_connection *conn);

#if defined(ISM_USE_PULSE_GUARDED_INGRESS) && ISM_USE_PULSE_GUARDED_INGRESS
/* Serialize calls and retain all storage through the synchronous ingress operation. */
bool ism_pulse_shell_send_check_input(ism_shell_connection *conn, uint8_t *input, uint32_t capacity);
uint8_t ism_pulse_shell_send_ingress(ism_shell_connection *conn, uint64_t id,
  uint8_t *input, uint32_t capacity, uint32_t len, bool fin);
#endif

#endif
