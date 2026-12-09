#include "ism_pulse_send.h"
#include "DNS_Migration_PulseSend.h"
#include "pulse_phase_decode.h"
#include "pulse_response_ranges.h"
#include <stdlib.h>

typedef DNS_Migration_PulseStream_stream_context Context;
typedef DNS_Migration_PulseSend_descriptor Descriptor;

struct ism_pulse_send_session_s {
  Context contexts[ISM_PULSE_TABLE_SLOTS];
  Context *order[ISM_PULSE_TABLE_SLOTS];
  DNS_Migration_PulseMultiplexer_connection_context conn;
  DNS_Migration_PulseSend_send_slot control;
  ism_pulse_table metadata;
  size_t response_capacity;
};

static bool aligned_range(const void *p, size_t size, size_t alignment)
{
  return ism_response_range_ok(p, size) && (uintptr_t)p % alignment == 0;
}

static bool pending(const ism_pulse_send_session *s)
{
  return s->control->active.tag == FStar_Pervasives_Native_Some;
}

/* Only live allocations supplied by the caller can justify these numeric checks.
 * They reject malformed sizes/overlap; they are not pointer validity checks. */
static bool separate_from_session(const ism_pulse_send_session *s, const void *p, size_t n)
{
  if (!ism_response_disjoint(s, sizeof *s, p, n) ||
      !ism_response_disjoint(s->control, sizeof *s->control, p, n)) return false;
  for (uint32_t i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i)
    if (!ism_response_disjoint(s->metadata.slots[i].message,
                              s->metadata.slots[i].message_capacity, p, n)) return false;
  return !pending(s) || ism_response_disjoint(s->control->active.v.send.data,
                                             s->response_capacity, p, n);
}

static bool valid_table(const ism_pulse_table *t, const ism_pulse_send_session *s)
{
  if (!aligned_range(t, sizeof *t, _Alignof(ism_pulse_table))) return false;
  if (s != NULL && (!ism_response_disjoint(s, sizeof *s, t, sizeof *t) ||
                   !ism_response_disjoint(s->control, sizeof *s->control, t, sizeof *t))) return false;
  if (t->count > t->capacity || t->capacity > ISM_PULSE_TABLE_SLOTS) return false;
  for (uint32_t i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i) {
    const ism_pulse_table_slot *slot = &t->slots[i];
    DNS_QUIC_StreamModel_stream_phase phase;
    if (t->order[i] >= ISM_PULSE_TABLE_SLOTS ||
        slot->message_capacity < ISM_PULSE_MESSAGE_CAPACITY ||
        !ism_response_disjoint(t, sizeof *t, slot->message, slot->message_capacity) ||
        !ism_pulse_decode_phase(slot->phase, &phase)) return false;
    if (s != NULL && (!ism_response_disjoint(s, sizeof *s, slot->message, slot->message_capacity) ||
                     !ism_response_disjoint(s->control, sizeof *s->control,
                                            slot->message, slot->message_capacity))) return false;
    for (uint32_t j = 0; j < i; ++j)
      if (t->order[i] == t->order[j] ||
          !ism_response_disjoint(slot->message, slot->message_capacity,
                                 t->slots[j].message, t->slots[j].message_capacity)) return false;
  }
  return true;
}

static void import_table(ism_pulse_send_session *s, const ism_pulse_table *t)
{
  s->metadata = *t;
  for (uint32_t i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i) {
    s->contexts[i].sc_id = t->slots[i].id;
    (void)ism_pulse_decode_phase(t->slots[i].phase, &s->contexts[i].sc_phase);
    s->contexts[i].sc_buf = t->slots[i].message;
    s->order[i] = &s->contexts[t->order[i]];
  }
  s->conn = (DNS_Migration_PulseMultiplexer_connection_context){s->order, t->count, t->capacity};
}

static void export_order(ism_pulse_send_session *s)
{
  s->metadata.count = s->conn.cc_num;
  for (uint32_t i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i)
    s->metadata.order[i] = (uint32_t)(s->order[i] - s->contexts);
}

static ism_pulse_send_descriptor export_descriptor(ism_pulse_send_session *s, Descriptor d)
{
  return (ism_pulse_send_descriptor){
    .notification = {d.stream_id, d.generation}, .data = d.data, .length = d.length,
    .physical_slot = (uint32_t)(d.context - s->contexts), .fin = d.fin ? 1U : 0U
  };
}

uint32_t ism_pulse_send_abi_version(void) { return ISM_PULSE_SEND_ABI_VERSION; }

ism_pulse_send_session *ism_pulse_send_create(const ism_pulse_table *table, uint64_t floor)
{
  if (!valid_table(table, NULL)) return NULL;
  ism_pulse_send_session *s = calloc(1, sizeof *s);
  if (s == NULL) return NULL;
  s->control = DNS_Migration_PulseSend_create_slot(floor);
  /* Extracted Box allocation may return NULL. Never treat that branch as an
   * established Pulse ownership resource, or call a generated dereference. */
  if (s->control == NULL) { free(s); return NULL; }
  import_table(s, table);
  return s;
}

uint32_t ism_pulse_send_destroy(ism_pulse_send_session *s)
{
  if (s == NULL) return ISM_PULSE_SEND_INVALID;
  if (pending(s)) return ISM_PULSE_SEND_REJECTED;
  DNS_Migration_PulseSend_destroy_slot(s->control);
  free(s);
  return ISM_PULSE_SEND_ACCEPTED;
}

uint32_t ism_pulse_send_load_table(ism_pulse_send_session *s, const ism_pulse_table *table)
{
  if (s == NULL) return ISM_PULSE_SEND_INVALID;
  if (pending(s)) return ISM_PULSE_SEND_REJECTED;
  if (!valid_table(table, s)) return ISM_PULSE_SEND_INVALID;
  import_table(s, table);
  return ISM_PULSE_SEND_ACCEPTED;
}

uint32_t ism_pulse_send_snapshot(ism_pulse_send_session *s, ism_pulse_table *out)
{
  if (s == NULL || !aligned_range(out, sizeof *out, _Alignof(ism_pulse_table)) ||
      !separate_from_session(s, out, sizeof *out)) return ISM_PULSE_SEND_INVALID;
  *out = s->metadata;
  return ISM_PULSE_SEND_ACCEPTED;
}

uint32_t ism_pulse_send_begin(ism_pulse_send_session *s, uint8_t *response,
                            size_t capacity, uint32_t length, uint64_t id,
                            uint8_t fin, ism_pulse_send_descriptor *out)
{
  if (s == NULL) return ISM_PULSE_SEND_INVALID;
  if (pending(s)) return ISM_PULSE_SEND_REJECTED;
  if (fin > 1 || length > capacity ||
      !aligned_range(out, sizeof *out, _Alignof(ism_pulse_send_descriptor)) ||
      !separate_from_session(s, response, capacity) ||
      !separate_from_session(s, out, sizeof *out) ||
      !ism_response_disjoint(response, capacity, out, sizeof *out)) return ISM_PULSE_SEND_INVALID;
  FStar_Pervasives_Native_option__DNS_Migration_PulseSend_descriptor result =
    DNS_Migration_PulseSend_begin_send(s->control, &s->conn, response, length, id, fin != 0);
  if (result.tag == FStar_Pervasives_Native_None) return ISM_PULSE_SEND_REJECTED;
  s->response_capacity = capacity;
  *out = export_descriptor(s, result.v);
  return ISM_PULSE_SEND_ACCEPTED;
}

uint32_t ism_pulse_send_inspect(ism_pulse_send_session *s, ism_pulse_send_descriptor *out)
{
  if (s == NULL) return ISM_PULSE_SEND_INVALID;
  if (!pending(s)) return ISM_PULSE_SEND_REJECTED;
  if (!aligned_range(out, sizeof *out, _Alignof(ism_pulse_send_descriptor)) ||
      !separate_from_session(s, out, sizeof *out)) return ISM_PULSE_SEND_INVALID;
  *out = export_descriptor(s, DNS_Migration_PulseSend_inspect_pending(s->control, &s->conn));
  return ISM_PULSE_SEND_ACCEPTED;
}

uint32_t ism_pulse_send_table_apply(ism_pulse_send_session *s, uint32_t operation, uint64_t id)
{
  if (s == NULL || operation > ISM_PULSE_TABLE_CLOSE || !pending(s)) return ISM_PULSE_SEND_INVALID;
  if (operation == ISM_PULSE_TABLE_FIND)
    return DNS_Migration_PulseSend_find_while_pending(s->control, &s->conn, id);
  if (operation == ISM_PULSE_TABLE_ALLOCATE) {
    uint32_t result = DNS_Migration_PulseSend_allocate_while_pending(s->control, &s->conn, id);
    if (result < s->conn.cc_capacity) {
      uint32_t physical = (uint32_t)(s->order[result] - s->contexts);
      s->metadata.slots[physical].id = s->contexts[physical].sc_id;
      s->metadata.slots[physical].phase = (ism_pulse_phase){.tag = ISM_PULSE_LENGTH};
      export_order(s);
    }
    return result;
  }
  bool closed = DNS_Migration_PulseSend_close_other(s->control, &s->conn, id);
  if (closed) export_order(s);
  return closed ? 1U : 0U;
}

uint32_t ism_pulse_send_check_input(ism_pulse_send_session *s, uint8_t *input, size_t capacity)
{
  if (s == NULL) return ISM_PULSE_SEND_INVALID;
  if (!pending(s)) return ISM_PULSE_SEND_REJECTED;
  return separate_from_session(s, input, capacity) ? ISM_PULSE_SEND_ACCEPTED : ISM_PULSE_SEND_INVALID;
}

static ism_pulse_phase encode_phase(DNS_QUIC_StreamModel_stream_phase phase)
{
  ism_pulse_phase out = {.tag = ISM_PULSE_DONE};
  switch (phase.tag) {
    case DNS_QUIC_StreamModel_ReadingLength:
      out.tag = ISM_PULSE_LENGTH;
      break;
    case DNS_QUIC_StreamModel_ReadingLengthHigh:
      out.tag = ISM_PULSE_LENGTH_HIGH;
      out.high = phase.case_ReadingLengthHigh;
      break;
    case DNS_QUIC_StreamModel_ReadingMessage:
      out.tag = ISM_PULSE_BODY;
      out.expected = phase.case_ReadingMessage.expected;
      out.current = phase.case_ReadingMessage.current;
      break;
    case DNS_QUIC_StreamModel_AwaitingFin:
      out.tag = ISM_PULSE_AWAITING_FIN;
      out.expected = phase.case_AwaitingFin;
      break;
    case DNS_QUIC_StreamModel_Processing:
      out.tag = ISM_PULSE_PROCESSING;
      out.expected = phase.case_Processing;
      break;
    default:
      break;
  }
  return out;
}

uint32_t ism_pulse_send_ingress(ism_pulse_send_session *s, uint64_t id,
                              uint8_t *input, size_t input_capacity, uint32_t len,
                              uint8_t fin, ism_pulse_phase *out)
{
  if (s == NULL) return ISM_PULSE_SEND_INVALID;
  if (!pending(s)) return ISM_PULSE_SEND_REJECTED;
  if (fin > 1 || len > input_capacity ||
      !aligned_range(out, sizeof *out, _Alignof(ism_pulse_phase)) ||
      !separate_from_session(s, out, sizeof *out)) return ISM_PULSE_SEND_INVALID;
  uint8_t empty = 0;
  if (len == 0) {
    input = &empty;
  } else if (!separate_from_session(s, input, input_capacity) ||
             !ism_response_disjoint(input, input_capacity, out, sizeof *out)) {
    return ISM_PULSE_SEND_INVALID;
  }
  uint32_t index = DNS_Migration_PulseSend_find_while_pending(s->control, &s->conn, id);
  if (index >= s->conn.cc_num) return ISM_PULSE_SEND_REJECTED;
  Context *target = s->order[index];
  DNS_Migration_PulseIngress_authenticated_stream_fragment fragment = {
    .msif_stream_id = id, .msif_data = input, .msif_len = len, .msif_fin = fin != 0
  };
  FStar_Pervasives_Native_option__DNS_QUIC_StreamModel_stream_phase result =
    DNS_Migration_PulseSend_ingress_while_pending(s->control, &s->conn, target, target->sc_buf, fragment);
  if (result.tag == FStar_Pervasives_Native_None) return ISM_PULSE_SEND_REJECTED;
  uint32_t physical = (uint32_t)(target - s->contexts);
  s->metadata.slots[physical].phase = encode_phase(result.v);
  *out = s->metadata.slots[physical].phase;
  return ISM_PULSE_SEND_ACCEPTED;
}

uint32_t ism_pulse_send_finish(ism_pulse_send_session *s,
                             ism_pulse_send_notification notification, uint32_t outcome)
{
  if (s == NULL || outcome > ISM_PULSE_SEND_DROPPED) return ISM_PULSE_SEND_INVALID;
  DNS_Migration_PulseSend_notification n = {notification.stream_id, notification.generation};
  DNS_Migration_PulseSend_outcome result = outcome == ISM_PULSE_SEND_COMPLETED ?
    DNS_Migration_PulseSend_SendCompleted : DNS_Migration_PulseSend_SendDropped;
  if (!pending(s)) {
    (void)DNS_Migration_PulseSend_reject_idle_notification(s->control, n, result);
    return ISM_PULSE_SEND_REJECTED;
  }
  if (!DNS_Migration_PulseSend_finish_send(s->control, &s->conn, n, result)) return ISM_PULSE_SEND_REJECTED;
  export_order(s);
  s->response_capacity = 0;
  return ISM_PULSE_SEND_ACCEPTED;
}
