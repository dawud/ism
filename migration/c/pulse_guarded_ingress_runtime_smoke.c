#include "msquic_runtime.h"
#include "pulse_send_adapter.h"
#include "pulse_stream_adapter.h"
#include "ism_pulse_ingress.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Guarded ingress runtime check failed at line %d.\n", __LINE__); exit(1); } } while (0)

typedef struct {
  ism_msquic_adapter adapter;
  ism_shell_event_queue queue;
  ism_shell_event events[2];
  ism_msquic_runtime_stream runtime;
  uint8_t input[64], response[64], send[64];
} fixture;
static fixture f, saved;
static uint8_t query[19], oracle[ISM_PULSE_MESSAGE_CAPACITY], original_input[64];
static unsigned guarded_calls, input_checks, sends, comparisons;
static bool bad_abi, bad_ingress_abi, reject_input;

uint32_t __real_ism_pulse_ingress_abi_version(void);
uint32_t __wrap_ism_pulse_ingress_abi_version(void)
{
  return bad_ingress_abi ? 1U : __real_ism_pulse_ingress_abi_version();
}

uint32_t __real_ism_pulse_send_abi_version(void);
uint32_t __wrap_ism_pulse_send_abi_version(void)
{
  return bad_abi ? 0 : __real_ism_pulse_send_abi_version();
}

uint32_t __real_ism_pulse_send_check_input(ism_pulse_send_session *, uint8_t *, size_t);
uint32_t __wrap_ism_pulse_send_check_input(ism_pulse_send_session *session, uint8_t *input, size_t capacity)
{
  ++input_checks;
  return reject_input ? ISM_PULSE_SEND_INVALID : __real_ism_pulse_send_check_input(session, input, capacity);
}

uint32_t __real_ism_pulse_send_ingress(ism_pulse_send_session *, uint64_t,
  uint8_t *, size_t, uint32_t, uint8_t, ism_pulse_phase *);
uint32_t __wrap_ism_pulse_send_ingress(ism_pulse_send_session *session, uint64_t id,
  uint8_t *input, size_t capacity, uint32_t length, uint8_t fin, ism_pulse_phase *out)
{
  CHECK(id != f.adapter.send_stream_id && session == f.adapter.connection.send_session);
  CHECK(capacity <= sizeof original_input);
  if (length) memcpy(original_input, input, capacity);
  uint8_t response[64]; memcpy(response, f.send, sizeof response);
  ism_pulse_send_descriptor before, after;
  CHECK(ism_pulse_send_inspect(session, &before) == ISM_PULSE_SEND_ACCEPTED);
  ++guarded_calls;
#ifdef ISM_TEST_RUST_INGRESS
  extern unsigned ism_rust_pending_calls;
  unsigned previous = ism_rust_pending_calls;
#endif
  uint32_t result = __real_ism_pulse_send_ingress(session, id, input, capacity, length, fin, out);
#ifdef ISM_TEST_RUST_INGRESS
  CHECK(ism_rust_pending_calls == previous + 1);
#endif
  CHECK(ism_pulse_send_inspect(session, &after) == ISM_PULSE_SEND_ACCEPTED);
  CHECK(before.data == after.data && before.length == after.length && before.fin == after.fin &&
    before.physical_slot == after.physical_slot && before.notification.stream_id == after.notification.stream_id &&
    before.notification.generation == after.notification.generation);
  CHECK(memcmp(response, f.send, sizeof response) == 0);
  if (length) CHECK(memcmp(original_input, input, capacity) == 0);
  return result;
}

static bool send_response(void *context, uint64_t id, uint8_t *data, uint32_t length, bool fin)
{
  (void)context;
  CHECK(id == 4 && data == f.send && length == sizeof query && fin);
  ++sends;
  return true;
}

static void initialize(ism_pulse_phase phase)
{
  memset(&f, 0, sizeof f);
  memset(f.input, 0x79, sizeof f.input);
  memset(f.send, 0xa5, sizeof f.send);
  memset(query, 0, sizeof query);
  query[1] = 17; query[4] = 1; query[7] = 1; query[16] = query[18] = 1;
  guarded_calls = input_checks = sends = 0;
  bad_abi = bad_ingress_abi = reject_input = false;
  ism_msquic_adapter_init(&f.adapter, f.response, sizeof f.response, f.send, sizeof f.send, send_response, NULL);
  ism_shell_event_queue_init(&f.queue, f.events, 2);
  ism_msquic_runtime_stream_init(&f.runtime, &f.adapter, &f.queue, 8, f.input, sizeof f.input);
  ism_stream_context *other = ism_shell_open_stream(&f.adapter.connection, 8);
  CHECK(other != NULL);
  other->sc_phase = ism_pulse_phase_from_wire(phase);
  memset(other->sc_buf, 0x79, ISM_SHELL_STREAM_BUFFER_SIZE);
  other->sc_buf[0] = other->sc_buf[1] = 0;
}

static void begin(void)
{
  CHECK(ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 4, query, sizeof query, sizeof query, true) == 2);
  CHECK(ism_msquic_adapter_prepare_ready_response(&f.adapter, 4) == sizeof query);
  CHECK(f.adapter.connection.send_pending && sends == 1);
}

static ism_pulse_table snapshot(void)
{
  ism_pulse_table out;
  CHECK(ism_pulse_send_snapshot(f.adapter.connection.send_session, &out) == ISM_PULSE_SEND_ACCEPTED);
  return out;
}

static void correspondence(void)
{
  ism_pulse_table wire = snapshot();
  ism_shell_connection *conn = &f.adapter.connection;
  CHECK(wire.count == conn->ctx.cc_num && wire.capacity == conn->ctx.cc_capacity);
  for (unsigned i = 0; i < 4; ++i) {
    unsigned p = wire.order[i];
    CHECK(conn->active[i] == &conn->streams[p].ctx);
    if (i < wire.count) {
      ism_stream_context *ctx = conn->active[i];
      ism_pulse_phase phase = ism_pulse_phase_to_wire(ctx->sc_phase), expected = wire.slots[p].phase;
      CHECK(ctx->sc_id == wire.slots[p].id && ctx->sc_buf == wire.slots[p].message);
      CHECK(phase.tag == expected.tag && phase.high == expected.high &&
        phase.expected == expected.expected && phase.current == expected.current);
    }
  }
}

static void complete(bool dropped)
{
  ism_msquic_send_receipt original = f.adapter.send_receipt, stale = original;
  --stale.notification.generation;
  CHECK(!ism_msquic_adapter_on_send_notification(&f.adapter, stale, dropped));
  correspondence();
  CHECK(ism_msquic_adapter_on_send_notification(&f.adapter, original, dropped));
  CHECK(!ism_msquic_adapter_on_send_notification(&f.adapter, original, dropped));
  correspondence();
}

static void dispose(void)
{
  CHECK(ism_pulse_shell_send_dispose(&f.adapter.connection));
}

static void split_sequences(void)
{
  for (unsigned dropped = 0; dropped < 2; ++dropped)
    for (unsigned split = 0; split <= sizeof query; ++split) {
      initialize((ism_pulse_phase){.tag = ISM_PULSE_LENGTH}); begin();
      uint8_t send[64]; memcpy(send, f.send, sizeof send);
      ism_msquic_runtime_buffer buffers[] = {{query, split}, {query + split, sizeof query - split}};
      CHECK(ism_msquic_runtime_on_receive(&f.runtime, buffers, 2));
      CHECK(ism_msquic_runtime_on_fin(&f.runtime));
      CHECK(guarded_calls == (split && split < sizeof query ? 3U : 2U));
      CHECK(input_checks >= 2 && sends == 1 && f.runtime.received_fin);
      CHECK(ism_msquic_runtime_on_fin(&f.runtime));
      CHECK(memcmp(send, f.send, sizeof send) == 0);
      correspondence();
      ism_stream_context *other = ism_shell_find_stream(&f.adapter.connection, 8);
      CHECK(other != NULL && other->sc_phase.tag == ISM_STREAM_PROCESSING);
      CHECK(memcmp(other->sc_buf, query + 2, 17) == 0 && other->sc_buf[17] == 0x79);
      CHECK(ism_msquic_adapter_prepare_ready_response(&f.adapter, 8) == 0);
      complete(dropped);
      CHECK(other->sc_phase.tag == ISM_STREAM_PROCESSING && ism_shell_find_stream(&f.adapter.connection, 8) == other);
      dispose(); ++comparisons;
    }
}

static void differential(void)
{
  const ism_pulse_phase phases[] = {
    {.tag = ISM_PULSE_LENGTH}, {.tag = ISM_PULSE_LENGTH_HIGH},
    {.tag = ISM_PULSE_BODY, .expected = 17, .current = 5},
    {.tag = ISM_PULSE_BODY, .expected = 17, .current = 17},
    {.tag = ISM_PULSE_BODY, .expected = 17, .current = 18},
    {.tag = ISM_PULSE_AWAITING_FIN, .expected = 17},
    {.tag = ISM_PULSE_PROCESSING, .expected = 17}, {.tag = ISM_PULSE_DONE}
  };
  const unsigned lengths[] = {0, 1, 2, 12, 19};
  for (unsigned p = 0; p < sizeof phases / sizeof phases[0]; ++p)
    for (unsigned n = 0; n < sizeof lengths / sizeof lengths[0]; ++n)
      for (unsigned fin = 0; fin < 2; ++fin) {
        initialize(phases[p]); begin();
        ism_stream_context *other = ism_shell_find_stream(&f.adapter.connection, 8);
        memcpy(oracle, other->sc_buf, sizeof oracle);
        uint8_t result = ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 8,
          query, sizeof query, lengths[n], fin);
        if (fin && lengths[n] == 0 && phases[p].tag == ISM_PULSE_BODY && phases[p].current == phases[p].expected) {
          CHECK(result == 3 && guarded_calls == 0);
          CHECK(other->sc_phase.tag == ISM_STREAM_BODY && other->sc_phase.case_ReadingMessage.snd == 17);
        } else {
          ism_pulse_result expected = ism_pulse_ingress_fragment(phases[p], 8, 8, oracle, sizeof oracle,
            query, sizeof query, lengths[n], fin);
          ism_pulse_phase actual = ism_pulse_phase_to_wire(other->sc_phase);
          CHECK(result == expected.code && actual.tag == expected.phase.tag && actual.high == expected.phase.high &&
            actual.expected == expected.phase.expected && actual.current == expected.phase.current && guarded_calls == 1);
        }
        CHECK(memcmp(oracle, other->sc_buf, sizeof oracle) == 0);
        correspondence(); complete(fin); dispose(); ++comparisons;
      }
}

static void close_reopen(void)
{
  for (unsigned dropped = 0; dropped < 2; ++dropped) {
    initialize((ism_pulse_phase){.tag = ISM_PULSE_LENGTH});
    CHECK(ism_shell_open_stream(&f.adapter.connection, 12) != NULL);
    begin();
    CHECK(ism_shell_dispatch_stream_reset(&f.adapter.connection, 8) == 1);
    correspondence();
    CHECK(ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 8, query, sizeof query, 1, false) == 0);
    CHECK(ism_shell_dispatch_stream_reset(&f.adapter.connection, 12) == 1);
    correspondence();
    CHECK(ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 8, query + 1, sizeof query - 1,
      sizeof query - 1, true) == 2);
    CHECK(guarded_calls == 2);
    complete(dropped);
    CHECK(ism_shell_find_stream(&f.adapter.connection, 8)->sc_phase.tag == ISM_STREAM_PROCESSING);
    dispose(); ++comparisons;
  }
}

static void rejection_checks(void)
{
  for (unsigned bad = 0; bad < 10; ++bad) {
    initialize((ism_pulse_phase){.tag = ISM_PULSE_LENGTH}); begin();
    switch (bad) {
      case 0: f.runtime.stream_id = 4; break;
      case 1: f.runtime.ingress_buffer = (uint8_t *)f.adapter.connection.send_session; break;
      case 2: f.runtime.ingress_buffer = f.send + 32; f.runtime.ingress_capacity = 32; break;
      case 3: reject_input = true; break;
      case 4: bad_abi = true; break;
      case 5: f.adapter.connection.streams[0].ctx.sc_phase.tag = ISM_STREAM_DONE; break;
      case 6: f.runtime.ingress_buffer = f.response; break;
      case 7: f.runtime.ingress_buffer = (uint8_t *)&f.adapter; break;
      case 8: CHECK(ism_shell_event_queue_enqueue_ready_response(&f.queue, 8)); break;
      case 9: bad_ingress_abi = true; break;
    }
    saved = f;
    ism_pulse_table before = snapshot();
    if (bad_ingress_abi)
      CHECK(ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 8, NULL, 0, 0, true) == 3);
    ism_msquic_runtime_buffer buffer = {query, sizeof query};
    CHECK(!ism_msquic_runtime_on_receive(&f.runtime, &buffer, 1));
    CHECK(memcmp(&saved, &f, sizeof f) == 0 && guarded_calls == 0);
    ism_pulse_table after = snapshot();
    CHECK(memcmp(&before, &after, sizeof before) == 0);
    bad_abi = bad_ingress_abi = reject_input = false;
    if (bad == 5) f.adapter.connection.streams[0].ctx.sc_phase.tag = ISM_STREAM_LENGTH;
    complete(false); dispose(); ++comparisons;
  }
  initialize((ism_pulse_phase){.tag = ISM_PULSE_LENGTH}); begin();
  saved = f;
  CHECK(ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 20, f.send + 32, 32, 1, false) == 3);
  CHECK(memcmp(&f, &saved, sizeof f) == 0 && guarded_calls == 0);
  CHECK(ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 20, query, 1, 2, false) == 3);
  CHECK(memcmp(&f, &saved, sizeof f) == 0);
  complete(false); dispose(); ++comparisons;
}

int main(void)
{
  split_sequences(); differential(); close_reopen(); rejection_checks();
  printf("Guarded ingress runtime tests passed. %u comparisons.\n", comparisons);
  return 0;
}
