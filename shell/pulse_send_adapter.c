#include "pulse_send_adapter.h"
#include "pulse_table_adapter.h"
#include "pulse_stream_adapter.h"
#include "pulse_response_ranges.h"
#if defined(ISM_USE_PULSE_GUARDED_INGRESS) && ISM_USE_PULSE_GUARDED_INGRESS
#include "ism_pulse_ingress.h"
#endif

bool ism_pulse_shell_send_locked(const ism_shell_connection *conn, uint64_t id)
{
  return conn == NULL || conn->send_retired ||
    (conn->send_pending && conn->send_descriptor.notification.stream_id == id);
}

/* The guarded path requires matching phases for every active context.
 * Older paths permit unrelated live phases to differ from the session. */
static bool correspondence(ism_shell_connection *conn, ism_pulse_table *wire)
{
  ism_pulse_table current;
  if (conn == NULL || !conn->send_pending ||
      !ism_pulse_table_snapshot(conn, &current) ||
      ism_pulse_send_snapshot(conn->send_session, wire) != ISM_PULSE_SEND_ACCEPTED ||
      wire->count != current.count || wire->capacity != current.capacity) return false;
  for (uint32_t i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) {
    uint32_t p = wire->order[i];
    if (p != current.order[i] || wire->slots[i].message != current.slots[i].message ||
        wire->slots[i].message_capacity != current.slots[i].message_capacity ||
        (i < wire->count && wire->slots[p].id != current.slots[p].id)) return false;
#if defined(ISM_USE_PULSE_GUARDED_INGRESS) && ISM_USE_PULSE_GUARDED_INGRESS
    if (i < wire->count) {
      ism_pulse_phase a = wire->slots[p].phase, b = current.slots[p].phase;
      if (a.tag != b.tag || a.high != b.high || a.expected != b.expected || a.current != b.current) return false;
    }
#endif
  }
  uint32_t p = conn->send_descriptor.physical_slot;
  if (p >= ISM_SHELL_MAX_STREAMS) return false;
  ism_pulse_phase a = wire->slots[p].phase, b = current.slots[p].phase;
  return a.tag == b.tag && a.high == b.high && a.expected == b.expected && a.current == b.current;
}

/* Import table order and active flags only.
 * Do not overwrite unrelated live phases with old shadow values. */
static void apply_order(ism_shell_connection *conn, const ism_pulse_table *wire)
{
  bool active[ISM_SHELL_MAX_STREAMS] = {false};
  for (uint32_t i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) {
    conn->active[i] = &conn->streams[wire->order[i]].ctx;
    if (i < wire->count) active[wire->order[i]] = true;
  }
  conn->ctx.cc_num = wire->count;
  for (uint32_t i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) {
    ism_shell_stream *s = &conn->streams[i];
    s->active = active[i];
    if (!active[i]) {
      s->ctx.sc_id = 0;
      s->ctx.sc_phase = (ism_stream_phase){.tag = ISM_STREAM_LENGTH};
    }
  }
}

ism_stream_context *ism_pulse_shell_send_find(ism_shell_connection *conn, uint64_t id)
{
  ism_pulse_table wire;
  if (!correspondence(conn, &wire)) return NULL;
  uint32_t i = ism_pulse_send_table_apply(conn->send_session, ISM_PULSE_TABLE_FIND, id);
  return i < wire.count ? &conn->streams[wire.order[i]].ctx : NULL;
}

ism_stream_context *ism_pulse_shell_send_open(ism_shell_connection *conn, uint64_t id)
{
  ism_pulse_table wire;
  if (!correspondence(conn, &wire)) return NULL;
  uint32_t i = ism_pulse_send_table_apply(conn->send_session, ISM_PULSE_TABLE_FIND, id);
  if (i < wire.count) return &conn->streams[wire.order[i]].ctx;
  if (i == ISM_PULSE_SEND_INVALID) return NULL;
  i = ism_pulse_send_table_apply(conn->send_session, ISM_PULSE_TABLE_ALLOCATE, id);
  if (i >= wire.capacity ||
      ism_pulse_send_snapshot(conn->send_session, &wire) != ISM_PULSE_SEND_ACCEPTED) return NULL;
  ism_shell_stream *s = &conn->streams[wire.order[i]];
  s->ctx.sc_id = wire.slots[wire.order[i]].id;
  s->ctx.sc_phase = ism_pulse_phase_from_wire(wire.slots[wire.order[i]].phase);
  apply_order(conn, &wire);
  return &s->ctx;
}

uint8_t ism_pulse_shell_send_close(ism_shell_connection *conn, uint64_t id)
{
  ism_pulse_table wire;
  if (ism_pulse_shell_send_locked(conn, id) || !correspondence(conn, &wire)) return 0;
  uint32_t result = ism_pulse_send_table_apply(conn->send_session, ISM_PULSE_TABLE_CLOSE, id);
  if (result == ISM_PULSE_SEND_INVALID ||
      ism_pulse_send_snapshot(conn->send_session, &wire) != ISM_PULSE_SEND_ACCEPTED) return 0;
  apply_order(conn, &wire);
  return 1;
}

#if defined(ISM_USE_PULSE_GUARDED_INGRESS) && ISM_USE_PULSE_GUARDED_INGRESS
bool ism_pulse_shell_send_check_input(ism_shell_connection *conn, uint8_t *input, uint32_t capacity)
{
  ism_pulse_table wire;
  return ism_pulse_send_abi_version() == ISM_PULSE_SEND_ABI_VERSION &&
    ism_pulse_ingress_abi_version() == ISM_PULSE_INGRESS_ABI_VERSION &&
    correspondence(conn, &wire) &&
    ism_response_disjoint(conn, sizeof *conn, input, capacity) &&
    ism_pulse_send_check_input(conn->send_session, input, capacity) == ISM_PULSE_SEND_ACCEPTED;
}

uint8_t ism_pulse_shell_send_ingress(ism_shell_connection *conn, uint64_t id,
  uint8_t *input, uint32_t capacity, uint32_t len, bool fin)
{
  ism_pulse_table wire;
  if (ism_pulse_shell_send_locked(conn, id) || len > capacity ||
      ism_pulse_ingress_abi_version() != ISM_PULSE_INGRESS_ABI_VERSION ||
      ism_pulse_send_abi_version() != ISM_PULSE_SEND_ABI_VERSION || !correspondence(conn, &wire) ||
      (len != 0 && !ism_pulse_shell_send_check_input(conn, input, capacity))) return 3U;
  ism_stream_context *target = ism_pulse_shell_send_open(conn, id);
  if (target == NULL) return 3U;
  /* Preserve both state copies when the compatibility guard rejects an inconsistent empty FIN. */
  if (fin && len == 0 && ism_pulse_ingress_reject_empty_fin(ism_pulse_phase_to_wire(target->sc_phase)))
    return ISM_PULSE_CODE_DONE;
  ism_pulse_phase phase;
  if (ism_pulse_send_ingress(conn->send_session, id, input, capacity, len, fin, &phase) != ISM_PULSE_SEND_ACCEPTED)
    return 3U;
  target->sc_phase = ism_pulse_phase_from_wire(phase);
  return ism_pulse_ingress_phase_code(phase);
}
#endif

bool ism_pulse_shell_send_begin(ism_shell_connection *conn, uint8_t *data,
                              uint32_t capacity, uint32_t length, uint64_t id, bool fin)
{
  ism_pulse_table wire;
  if (conn == NULL || conn->send_retired || conn->send_pending ||
      ism_pulse_send_abi_version() != ISM_PULSE_SEND_ABI_VERSION ||
      !ism_response_disjoint(conn, sizeof *conn, data, capacity) ||
      !ism_pulse_table_snapshot(conn, &wire)) return false;
  if (conn->send_session == NULL) {
    conn->send_session = ism_pulse_send_create(&wire, 0);
    if (conn->send_session == NULL) return false;
  } else if (ism_pulse_send_load_table(conn->send_session, &wire) != ISM_PULSE_SEND_ACCEPTED) return false;
  if (ism_pulse_send_begin(conn->send_session, data, capacity, length, id, fin ? 1 : 0,
                          &conn->send_descriptor) != ISM_PULSE_SEND_ACCEPTED) return false;
  conn->send_pending = true;
  return true;
}

bool ism_pulse_shell_send_finish(ism_shell_connection *conn, ism_pulse_send_session *session,
                               ism_pulse_send_notification notification, bool dropped)
{
  ism_pulse_table wire;
  if (conn == NULL || conn->send_retired || session == NULL || session != conn->send_session ||
      !correspondence(conn, &wire) ||
      ism_pulse_send_finish(session, notification, dropped ? ISM_PULSE_SEND_DROPPED : ISM_PULSE_SEND_COMPLETED)
        != ISM_PULSE_SEND_ACCEPTED) return false;
  if (ism_pulse_send_snapshot(session, &wire) != ISM_PULSE_SEND_ACCEPTED) return false;
  apply_order(conn, &wire);
  conn->send_pending = false;
  return true;
}

bool ism_pulse_shell_send_dispose(ism_shell_connection *conn)
{
  if (conn == NULL || conn->send_pending) return false;
  if (conn->send_session != NULL &&
      ism_pulse_send_destroy(conn->send_session) != ISM_PULSE_SEND_ACCEPTED) return false;
  conn->send_session = NULL;
  conn->send_retired = true;
  return true;
}
