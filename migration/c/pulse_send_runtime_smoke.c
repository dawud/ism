#include "msquic_runtime.h"
#include "pulse_send_adapter.h"
#include "pulse_stream_adapter.h"
#include "pulse_table_adapter.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { \
  fprintf(stderr, "send runtime check failed at %s:%d: %s\n", __FILE__, __LINE__, #x); exit(1); \
} } while (0)

static size_t allocations, releases, fail_at = SIZE_MAX;
void *__real_malloc(size_t size);
void *__real_calloc(size_t count, size_t size);
void __real_free(void *p);
void *__wrap_malloc(size_t size)
{
  if (allocations++ == fail_at) return NULL;
  return __real_malloc(size);
}
void *__wrap_calloc(size_t count, size_t size)
{
  if (allocations++ == fail_at) return NULL;
  return __real_calloc(count, size);
}
void __wrap_free(void *p)
{
  if (p != NULL) ++releases;
  __real_free(p);
}

typedef struct {
  ism_msquic_adapter adapter;
  ism_msquic_runtime_stream runtime;
  ism_shell_event_queue queue;
  ism_shell_event events[4];
  uint8_t response[128], send[128], ingress[128];
} Fixture;
static Fixture f;
static void *captured_cookie;
static const QUIC_BUFFER *captured_buffer;
static bool fail_send;
static unsigned sends, sequences;

static QUIC_STATUS QUIC_API submit(HQUIC stream, const QUIC_BUFFER *buffers,
                                  uint32_t count, QUIC_SEND_FLAGS flags, void *cookie)
{
  CHECK(stream == f.runtime.stream && count == 1 && flags == QUIC_SEND_FLAG_FIN);
  CHECK(buffers->Buffer == f.send && buffers->Length == f.adapter.send_len && cookie != NULL);
  captured_buffer = buffers;
  captured_cookie = cookie;
  ++sends;
  return fail_send ? QUIC_STATUS_INVALID_STATE : QUIC_STATUS_SUCCESS;
}
static const QUIC_API_TABLE api = {.StreamSend = submit};

static void initialize(uint64_t id)
{
  memset(&f, 0, sizeof f);
  memset(f.send, 0xa5, sizeof f.send);
  fail_send = false;
  sends = 0;
  captured_cookie = NULL;
  captured_buffer = NULL;
  ism_msquic_adapter_init(&f.adapter, f.response, sizeof f.response,
                         f.send, sizeof f.send, ism_msquic_runtime_send, &f.runtime);
  ism_shell_event_queue_init(&f.queue, f.events, 4);
  ism_msquic_runtime_stream_init(&f.runtime, &f.adapter, &f.queue, id, f.ingress, sizeof f.ingress);
  ism_msquic_runtime_bind_msquic_stream(&f.runtime, &api, (HQUIC)&f.runtime);
}

static void check_phase(ism_pulse_phase actual, ism_pulse_phase expected)
{
  CHECK(actual.tag == expected.tag && actual.high == expected.high &&
        actual.expected == expected.expected && actual.current == expected.current);
}

static void snapshot_phases(void)
{
  static const struct {
    ism_stream_phase input;
    ism_pulse_phase wire;
  } cases[] = {
    {{.tag = ISM_STREAM_LENGTH}, {.tag = ISM_PULSE_LENGTH}},
    {{.tag = ISM_STREAM_LENGTH_HIGH, .case_ReadingLengthHigh = 255},
     {.tag = ISM_PULSE_LENGTH_HIGH, .high = 255}},
    {{.tag = ISM_STREAM_BODY, .case_ReadingMessage = {.fst = 65535, .snd = 257}},
     {.tag = ISM_PULSE_BODY, .expected = 65535, .current = 257}},
    {{.tag = ISM_STREAM_AWAITING_FIN, .case_AwaitingFin = 258},
     {.tag = ISM_PULSE_AWAITING_FIN, .expected = 258}},
    {{.tag = ISM_STREAM_PROCESSING, .case_Processing = 259},
     {.tag = ISM_PULSE_PROCESSING, .expected = 259}},
    {{.tag = ISM_STREAM_DONE}, {.tag = ISM_PULSE_DONE}},
    {{.tag = 99}, {.tag = UINT8_MAX}},
    {{.tag = ISM_STREAM_BODY, .case_ReadingMessage = {.fst = 65536, .snd = UINT32_MAX}},
     {.tag = ISM_PULSE_BODY, .expected = 65536, .current = UINT32_MAX}},
  };
  /* Call the external definition as well as the encoder in the snapshot. */
  ism_pulse_phase (*volatile encode)(ism_stream_phase) = ism_pulse_phase_to_wire;
  initialize(4);
  ism_shell_connection *conn = &f.adapter.connection;
  CHECK(ism_shell_open_stream(conn, 4) == &conn->streams[0].ctx);
  /* The last three slots remain inactive. The decoder must still check each phase. */
  for (unsigned i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i) {
    ism_stream_phase original = conn->streams[i].ctx.sc_phase;
    for (size_t j = 0; j < sizeof cases / sizeof cases[0]; ++j) {
      conn->streams[i].ctx.sc_phase = cases[j].input;
      ism_pulse_table table;
      CHECK(ism_pulse_table_snapshot(conn, &table));
      check_phase(table.slots[i].phase, cases[j].wire);
      check_phase(encode(cases[j].input), cases[j].wire);
      bool valid = cases[j].wire.tag != UINT8_MAX && cases[j].wire.expected <= ISM_PULSE_MESSAGE_CAPACITY;
      CHECK(ism_pulse_table_apply(&table, ISM_PULSE_TABLE_FIND, 4) ==
            (valid ? 0U : ISM_PULSE_TABLE_INVALID));
    }
    conn->streams[i].ctx.sc_phase = original;
  }
  CHECK(ism_msquic_adapter_dispose(&f.adapter));
}

static uint32_t begin(uint64_t id)
{
  ism_stream_context *s = ism_shell_open_stream(&f.adapter.connection, id);
  CHECK(s != NULL);
  memset(s->sc_buf, 0, 12);
  s->sc_phase = (ism_stream_phase){.tag = ISM_STREAM_PROCESSING,
                                                   .case_Processing = 12};
  return ism_msquic_adapter_prepare_ready_response(&f.adapter, id);
}

static QUIC_STATUS complete(void *cookie, bool canceled)
{
  QUIC_STREAM_EVENT event = {.Type = QUIC_STREAM_EVENT_SEND_COMPLETE,
    .SEND_COMPLETE = {.Canceled = canceled, .ClientContext = cookie}};
  return ism_msquic_runtime_stream_callback(f.runtime.stream, &f.runtime, &event);
}

static void replay(bool first_drop, bool second_drop)
{
  initialize(4);
  CHECK(begin(4) == 14 && sends == 1);
  ism_msquic_send_receipt old = f.runtime.send_context.receipt;
  void *old_cookie = captured_cookie;
  uint8_t before[128]; memcpy(before, f.send, sizeof before);
  CHECK(old.notification.generation == 1 && old.notification.stream_id == 4);
  CHECK(!ism_msquic_adapter_dispose(&f.adapter));
  CHECK(!ism_msquic_adapter_on_send_complete(&f.adapter, 4, 14, false));
  CHECK(!ism_msquic_runtime_on_send_complete(&f.runtime, 14, false));
  CHECK(!ism_msquic_adapter_on_stream_reset(&f.adapter, 4));
  CHECK(ism_shell_dispatch_stream_reset(&f.adapter.connection, 4) == 0);
  CHECK(ism_shell_dispatch_response_send_finished(&f.adapter.connection, 4, f.send, 14, false) == 0);
  CHECK(ism_shell_dispatch_authenticated_stream_data(&f.adapter.connection, 4, f.ingress, 1) == 3);
  CHECK(QUIC_FAILED(complete(NULL, false)));
  CHECK(QUIC_FAILED(complete((void *)(uintptr_t)2, false)));
  CHECK(memcmp(before, f.send, sizeof before) == 0 && f.adapter.send_in_flight);
  CHECK(captured_buffer->Buffer == f.send && captured_buffer->Length == 14);
  CHECK(QUIC_SUCCEEDED(complete(old_cookie, first_drop)));
  CHECK(!f.adapter.send_in_flight && !f.runtime.send_in_flight);
  CHECK(QUIC_FAILED(complete(old_cookie, first_drop)));
  ism_msquic_runtime_stream_init(&f.runtime, &f.adapter, &f.queue, 4, f.ingress, sizeof f.ingress);
  ism_msquic_runtime_bind_msquic_stream(&f.runtime, &api, (HQUIC)&f.runtime);
  CHECK(begin(4) == 14 && sends == 2);
  CHECK(captured_cookie != old_cookie && f.runtime.send_context.receipt.notification.generation == 2);
  CHECK(QUIC_FAILED(complete(old_cookie, first_drop)));
  CHECK(ism_shell_event_queue_enqueue_send_notification(&f.queue, old, second_drop));
  CHECK(!ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
  ism_msquic_send_receipt wrong = f.runtime.send_context.receipt;
  wrong.notification.stream_id = 8;
  CHECK(!ism_msquic_adapter_on_send_notification(&f.adapter, wrong, false));
  wrong = f.runtime.send_context.receipt; wrong.session = (ism_pulse_send_session *)&f;
  CHECK(!ism_msquic_adapter_on_send_notification(&f.adapter, wrong, false));
  wrong = f.runtime.send_context.receipt; wrong.length++;
  CHECK(!ism_msquic_adapter_on_send_notification(&f.adapter, wrong, false));
  QUIC_STREAM_EVENT event = {.Type = QUIC_STREAM_EVENT_SEND_COMPLETE,
    .SEND_COMPLETE = {.ClientContext = captured_cookie}};
  CHECK(QUIC_FAILED(ism_msquic_runtime_stream_callback((HQUIC)&f.adapter, &f.runtime, &event)));
  for (unsigned i = 0; i < 4; ++i)
    CHECK(ism_shell_event_queue_enqueue_ready_response(&f.queue, 99));
  CHECK(!ism_shell_event_queue_enqueue_ready_response(&f.queue, 99));
  CHECK(QUIC_SUCCEEDED(complete(captured_cookie, second_drop)));
  CHECK(ism_shell_event_queue_len(&f.queue) == 4 && !f.adapter.send_in_flight);
  for (unsigned i = 0; i < 4; ++i)
    CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
  CHECK(memcmp(before, f.send, sizeof before) == 0);
  CHECK(ism_msquic_adapter_dispose(&f.adapter));
  CHECK(!ism_msquic_adapter_on_send_notification(&f.adapter, old, first_drop));
  CHECK(ism_shell_open_stream(&f.adapter.connection, 4) == NULL);
  ++sequences;
}

static void interleaving(bool drop)
{
  initialize(4);
  ism_shell_connection *c = &f.adapter.connection;
  CHECK(ism_shell_open_stream(c, 99) == &c->streams[0].ctx);
  CHECK(ism_shell_open_stream(c, 4) == &c->streams[1].ctx);
  CHECK(ism_shell_open_stream(c, 8) == &c->streams[2].ctx);
  c->streams[2].ctx.sc_id = 4;
  CHECK(begin(4) == 14);
  CHECK(c->send_descriptor.physical_slot == 1);
  CHECK(ism_shell_dispatch_stream_reset(c, 99) == 1);
  CHECK(ism_shell_find_stream(c, 4) == &c->streams[2].ctx);
  CHECK(ism_shell_open_stream(c, 44) == &c->streams[0].ctx);
  uint8_t prefix = 0;
  CHECK(ism_shell_dispatch_authenticated_stream_data(c, 44, &prefix, 1) == 0);
  CHECK(c->streams[0].ctx.sc_phase.tag == ISM_STREAM_LENGTH_HIGH);
  ism_stream_phase reserved_phase = c->streams[1].ctx.sc_phase;
  c->streams[1].ctx.sc_phase = c->streams[0].ctx.sc_phase;
  CHECK(QUIC_FAILED(complete(captured_cookie, drop)) && f.runtime.send_in_flight && c->send_pending);
  c->streams[1].ctx.sc_phase = reserved_phase;
  c->streams[0].ctx.sc_id = 45;
  CHECK(QUIC_FAILED(complete(captured_cookie, drop)) && c->ctx.cc_num == 3);
  c->streams[0].ctx.sc_id = 44;
  CHECK(QUIC_SUCCEEDED(complete(captured_cookie, drop)));
  CHECK(c->ctx.cc_num == 2 && c->active[0] == &c->streams[2].ctx && c->active[1] == &c->streams[0].ctx);
  CHECK(!c->streams[1].active && c->streams[0].active && c->streams[2].active);
  CHECK(c->streams[0].ctx.sc_phase.tag == ISM_STREAM_LENGTH_HIGH);
  CHECK(ism_msquic_adapter_dispose(&f.adapter));
  ++sequences;
}

static void failures(void)
{
  for (size_t fail = 0; fail < 2; ++fail) {
    initialize(4);
    allocations = releases = 0; fail_at = fail;
    CHECK(begin(4) == 0 && sends == 0 && !f.adapter.send_in_flight && !f.adapter.connection.send_pending);
    CHECK(f.adapter.connection.send_session == NULL && releases == fail);
    fail_at = SIZE_MAX;
    CHECK(begin(4) == 14 && f.runtime.send_context.receipt.notification.generation == 1);
    CHECK(QUIC_SUCCEEDED(complete(captured_cookie, true)));
    CHECK(ism_msquic_adapter_dispose(&f.adapter));
  }
  initialize(4);
  fail_send = true;
  CHECK(begin(4) == 0 && sends == 1 && !f.adapter.send_in_flight && !f.runtime.send_in_flight);
  CHECK(f.adapter.connection.ctx.cc_num == 0 && !f.adapter.connection.send_pending);
  void *failed_cookie = captured_cookie;
  fail_send = false;
  CHECK(begin(4) == 14 && f.runtime.send_context.receipt.notification.generation == 2);
  CHECK(QUIC_FAILED(complete(failed_cookie, false)));
  QUIC_STREAM_EVENT shutdown = {.Type = QUIC_STREAM_EVENT_SHUTDOWN_COMPLETE};
  CHECK(QUIC_SUCCEEDED(ism_msquic_runtime_stream_callback(f.runtime.stream, &f.runtime, &shutdown)));
  CHECK(f.runtime.send_in_flight && f.adapter.send_in_flight && f.runtime.shutdown_complete);
  CHECK(!ism_msquic_adapter_dispose(&f.adapter));
  CHECK(QUIC_SUCCEEDED(complete(captured_cookie, false)));
  CHECK(ism_msquic_adapter_dispose(&f.adapter));
}

static void exhaustion(void)
{
  initialize(4);
  ism_pulse_table table;
  CHECK(ism_pulse_table_snapshot(&f.adapter.connection, &table));
  f.adapter.connection.send_session = ism_pulse_send_create(&table, UINT64_MAX - 1);
  CHECK(f.adapter.connection.send_session != NULL);
  CHECK(begin(4) == 14 && (uintptr_t)captured_cookie == UINT64_MAX);
  CHECK(QUIC_SUCCEEDED(complete(captured_cookie, false)));
  CHECK(begin(4) == 0 && sends == 1 && !f.adapter.send_in_flight);
  CHECK(begin(4) == 0 && sends == 1);
  CHECK(ism_msquic_adapter_dispose(&f.adapter));
}

int main(void)
{
  snapshot_phases();
  for (unsigned a = 0; a < 2; ++a)
    for (unsigned b = 0; b < 2; ++b) replay(a != 0, b != 0);
  interleaving(false);
  interleaving(true);
  failures();
  exhaustion();
  puts("Pulse send runtime replay, interleaving, failure and teardown checks passed");
  CHECK(sequences == 6);
  return 0;
}
