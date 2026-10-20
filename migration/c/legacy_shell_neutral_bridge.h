#ifndef ISM_LEGACY_SHELL_NEUTRAL_BRIDGE_H
#define ISM_LEGACY_SHELL_NEUTRAL_BRIDGE_H

#include "ism_shell_neutral.h"
#include <assert.h>
#include <stdlib.h>

/* This test-only bridge converts fields between distinct shell layouts.
 * It calls the separately compiled baseline operations.
 * It never casts one connection type to the other.
 * The fixtures supply valid embedded tables and separate output storage. */
_Static_assert(sizeof(ism_neutral_phase) != sizeof(ism_stream_phase), "distinct phase layouts required");

static ism_stream_phase native_phase(ism_neutral_phase p)
{
  ism_stream_phase n = {0};
  switch (p.tag) {
  case ISM_NEUTRAL_LENGTH: n.tag = ISM_STREAM_LENGTH; break;
  case ISM_NEUTRAL_LENGTH_HIGH:
    n.tag = ISM_STREAM_LENGTH_HIGH; n.case_ReadingLengthHigh = p.case_ReadingLengthHigh; break;
  case ISM_NEUTRAL_BODY:
    n.tag = ISM_STREAM_BODY; n.case_ReadingMessage.fst = p.case_ReadingMessage.fst;
    n.case_ReadingMessage.snd = p.case_ReadingMessage.snd; break;
  case ISM_NEUTRAL_AWAITING_FIN:
    n.tag = ISM_STREAM_AWAITING_FIN; n.case_AwaitingFin = p.case_AwaitingFin; break;
  case ISM_NEUTRAL_PROCESSING:
    n.tag = ISM_STREAM_PROCESSING; n.case_Processing = p.case_Processing; break;
  case ISM_NEUTRAL_DONE: n.tag = ISM_STREAM_DONE; break;
  default: abort();
  }
  return n;
}

static void export_phase(ism_neutral_phase *p, ism_stream_phase n)
{
  ism_stream_phase before = native_phase(*p);
  bool same = before.tag == n.tag;
  switch (n.tag) {
  case ISM_STREAM_LENGTH_HIGH: same = same && before.case_ReadingLengthHigh == n.case_ReadingLengthHigh; break;
  case ISM_STREAM_BODY: same = same && before.case_ReadingMessage.fst == n.case_ReadingMessage.fst &&
                              before.case_ReadingMessage.snd == n.case_ReadingMessage.snd; break;
  case ISM_STREAM_AWAITING_FIN: same = same && before.case_AwaitingFin == n.case_AwaitingFin; break;
  case ISM_STREAM_PROCESSING: same = same && before.case_Processing == n.case_Processing; break;
  default: break;
  }
  if (same) return;
  *p = (ism_neutral_phase){0};
  switch (n.tag) {
  case ISM_STREAM_LENGTH: p->tag = ISM_NEUTRAL_LENGTH; break;
  case ISM_STREAM_LENGTH_HIGH:
    p->tag = ISM_NEUTRAL_LENGTH_HIGH; p->case_ReadingLengthHigh = n.case_ReadingLengthHigh; break;
  case ISM_STREAM_BODY:
    p->tag = ISM_NEUTRAL_BODY; p->case_ReadingMessage.fst = n.case_ReadingMessage.fst;
    p->case_ReadingMessage.snd = n.case_ReadingMessage.snd; break;
  case ISM_STREAM_AWAITING_FIN:
    p->tag = ISM_NEUTRAL_AWAITING_FIN; p->case_AwaitingFin = n.case_AwaitingFin; break;
  case ISM_STREAM_PROCESSING:
    p->tag = ISM_NEUTRAL_PROCESSING; p->case_Processing = n.case_Processing; break;
  case ISM_STREAM_DONE: p->tag = ISM_NEUTRAL_DONE; break;
  default: abort();
  }
}

static unsigned neutral_index(ism_neutral_shell_connection *c, ism_neutral_stream_context *p)
{
  for (unsigned i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) if (p == &c->streams[i].ctx) return i;
  abort();
}

static unsigned native_index(ism_shell_connection *c, ism_stream_context *p)
{
  for (unsigned i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) if (p == &c->streams[i].ctx) return i;
  abort();
}

static void import_connection(ism_shell_connection *n, ism_neutral_shell_connection *p)
{
  memset(n, 0, sizeof *n);
  assert(p->ctx.cc_active == p->active);
  n->ctx.cc_active = n->active;
  n->ctx.cc_num = p->ctx.cc_num;
  n->ctx.cc_capacity = p->ctx.cc_capacity;
  for (unsigned i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) {
    n->active[i] = &n->streams[neutral_index(p, p->active[i])].ctx;
    assert(p->streams[i].ctx.sc_buf == p->streams[i].message_buffer);
    n->streams[i].ctx = (ism_stream_context){p->streams[i].ctx.sc_id,
      native_phase(p->streams[i].ctx.sc_phase), n->streams[i].message_buffer};
    n->streams[i].active = p->streams[i].active;
    memcpy(n->streams[i].message_buffer, p->streams[i].message_buffer, ISM_SHELL_STREAM_BUFFER_SIZE);
  }
}

static void export_connection(ism_neutral_shell_connection *p, ism_shell_connection *n)
{
  assert(n->ctx.cc_active == n->active);
  p->ctx.cc_active = p->active;
  p->ctx.cc_num = n->ctx.cc_num;
  p->ctx.cc_capacity = n->ctx.cc_capacity;
  for (unsigned i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) {
    p->active[i] = &p->streams[native_index(n, n->active[i])].ctx;
    assert(n->streams[i].ctx.sc_buf == n->streams[i].message_buffer);
    p->streams[i].ctx.sc_id = n->streams[i].ctx.sc_id;
    export_phase(&p->streams[i].ctx.sc_phase, n->streams[i].ctx.sc_phase);
    p->streams[i].ctx.sc_buf = p->streams[i].message_buffer;
    p->streams[i].active = n->streams[i].active;
    memcpy(p->streams[i].message_buffer, n->streams[i].message_buffer, ISM_SHELL_STREAM_BUFFER_SIZE);
  }
}

void legacy_ism_shell_connection_init(ism_neutral_shell_connection *p)
{
  ism_shell_connection n;
  native_ism_shell_connection_init(&n);
  memset(p, 0, sizeof *p);
  for (unsigned i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) p->streams[i].ctx.sc_phase.tag = ISM_NEUTRAL_DONE;
  export_connection(p, &n);
}

#define POINTER_WRAPPER(name) \
ism_neutral_stream_context *legacy_ism_shell_##name(ism_neutral_shell_connection *p, uint64_t id) \
{ \
  ism_shell_connection n; import_connection(&n, p); \
  ism_stream_context *result = native_ism_shell_##name(&n, id); \
  unsigned index = result == NULL ? ISM_SHELL_MAX_STREAMS : native_index(&n, result); \
  export_connection(p, &n); \
  return index == ISM_SHELL_MAX_STREAMS ? NULL : &p->streams[index].ctx; \
}
POINTER_WRAPPER(find_stream)
POINTER_WRAPPER(open_stream)
#undef POINTER_WRAPPER

#define ID_WRAPPER(name) \
uint8_t legacy_ism_shell_##name(ism_neutral_shell_connection *p, uint64_t id) \
{ ism_shell_connection n; import_connection(&n, p); \
  uint8_t result = native_ism_shell_##name(&n, id); export_connection(p, &n); return result; }
ID_WRAPPER(on_authenticated_stream_fin)
ID_WRAPPER(dispatch_stream_reset)
#undef ID_WRAPPER

#define DATA_WRAPPER(name) \
uint8_t legacy_ism_shell_##name(ism_neutral_shell_connection *p, uint64_t id, uint8_t *data, uint32_t length) \
{ ism_shell_connection n; import_connection(&n, p); \
  uint8_t result = native_ism_shell_##name(&n, id, data, length); export_connection(p, &n); return result; }
DATA_WRAPPER(on_authenticated_stream_data)
DATA_WRAPPER(dispatch_authenticated_stream_data)
#undef DATA_WRAPPER

#define RESPONSE_WRAPPER(name) \
uint32_t legacy_ism_shell_##name(ism_neutral_shell_connection *p, uint64_t id, uint8_t *data, uint32_t capacity) \
{ ism_shell_connection n; import_connection(&n, p); \
  uint32_t result = native_ism_shell_##name(&n, id, data, capacity); export_connection(p, &n); return result; }
RESPONSE_WRAPPER(process_ready_stream)
RESPONSE_WRAPPER(process_ready_stream_empty_response)
RESPONSE_WRAPPER(process_ready_stream_validated_minimal_response)
RESPONSE_WRAPPER(dispatch_ready_stream)
RESPONSE_WRAPPER(dispatch_ready_stream_empty_response)
RESPONSE_WRAPPER(dispatch_ready_stream_validated_minimal_response)
#undef RESPONSE_WRAPPER

#define SEND_WRAPPER(name, type) \
type legacy_ism_shell_##name(ism_neutral_shell_connection *p, uint64_t id, uint8_t *data, uint32_t length, bool flag) \
{ ism_shell_connection n; import_connection(&n, p); \
  type result = native_ism_shell_##name(&n, id, data, length, flag); export_connection(p, &n); return result; }
SEND_WRAPPER(prepare_response_send, uint32_t)
SEND_WRAPPER(complete_response_send, uint8_t)
SEND_WRAPPER(dispatch_response_send_finished, uint8_t)
#undef SEND_WRAPPER

uint32_t legacy_ism_shell_prepare_doq_response_send(ism_neutral_shell_connection *p,
  uint64_t id, uint8_t *response, uint32_t length, uint8_t *destination, uint32_t capacity, bool fin)
{
  ism_shell_connection n; import_connection(&n, p);
  uint32_t result = native_ism_shell_prepare_doq_response_send(&n, id, response, length, destination, capacity, fin);
  export_connection(p, &n);
  return result;
}

uint8_t legacy_ism_ingress_data(ism_neutral_stream_context *p, uint64_t id, uint8_t *data, uint32_t length)
{
  ism_stream_context n = {p->sc_id, native_phase(p->sc_phase), p->sc_buf};
  uint8_t result = DNS_ShellBoundary_dispatch_authenticated_stream_data(&n, id, data, length);
  export_phase(&p->sc_phase, n.sc_phase);
  return result;
}

uint8_t legacy_ism_ingress_fin(ism_neutral_stream_context *p)
{
  ism_stream_context n = {p->sc_id, native_phase(p->sc_phase), p->sc_buf};
  uint8_t result = DNS_ShellBoundary_dispatch_authenticated_stream_fin(&n);
  export_phase(&p->sc_phase, n.sc_phase);
  return result;
}

#endif
