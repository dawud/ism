#include "msquic_runtime.h"
#include "ism_pulse_ingress.h"
#include "pulse_stream_adapter.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Ingress runtime check failed at line %d.\n", __LINE__); exit(1); } } while (0)

typedef struct {
  ism_msquic_adapter adapter;
  ism_shell_event_queue queue;
  ism_shell_event events[2];
  ism_msquic_runtime_stream runtime;
  uint8_t ingress[64], response[64], send[64];
} fixture;
static fixture f, saved;
static uint8_t query[19], input_copy[65538];
static unsigned calls, fins, sends, shutdowns;
static uint32_t final_length;
static bool bad_abi, fail_send;

uint32_t __real_ism_pulse_ingress_abi_version(void);
uint32_t __wrap_ism_pulse_ingress_abi_version(void)
{
  return bad_abi ? 1U : __real_ism_pulse_ingress_abi_version();
}

ism_pulse_result __real_ism_pulse_ingress_fragment(ism_pulse_phase, uint64_t, uint64_t,
  uint8_t *, size_t, uint8_t *, size_t, uint32_t, uint8_t);
ism_pulse_result __wrap_ism_pulse_ingress_fragment(ism_pulse_phase phase, uint64_t context_id,
  uint64_t fragment_id, uint8_t *message, size_t capacity, uint8_t *input, size_t input_capacity,
  uint32_t length, uint8_t fin)
{
  CHECK(capacity == ISM_SHELL_STREAM_BUFFER_SIZE && length <= input_capacity);
  CHECK(input_capacity <= sizeof input_copy);
  if (length != 0) memcpy(input_copy, input, input_capacity);
  ++calls;
  if (fin) { ++fins; final_length = length; }
  ism_pulse_result result = __real_ism_pulse_ingress_fragment(phase, context_id, fragment_id,
    message, capacity, input, input_capacity, length, fin);
  if (length != 0) CHECK(memcmp(input_copy, input, input_capacity) == 0);
  return result;
}

#if defined(ISM_USE_PULSE_GUARDED_INGRESS) && ISM_USE_PULSE_GUARDED_INGRESS
uint32_t __real_ism_pulse_send_ingress(ism_pulse_send_session *, uint64_t,
  uint8_t *, size_t, uint32_t, uint8_t, ism_pulse_phase *);
uint32_t __wrap_ism_pulse_send_ingress(ism_pulse_send_session *session, uint64_t id,
  uint8_t *input, size_t capacity, uint32_t length, uint8_t fin, ism_pulse_phase *out)
{
  CHECK(capacity <= sizeof input_copy);
  if (length != 0) memcpy(input_copy, input, capacity);
  ++calls;
  if (fin) { ++fins; final_length = length; }
  uint32_t result = __real_ism_pulse_send_ingress(session, id, input, capacity, length, fin, out);
  if (length != 0) CHECK(memcmp(input_copy, input, capacity) == 0);
  return result;
}
#endif

static QUIC_STATUS QUIC_API submit(HQUIC stream, const QUIC_BUFFER *buffers,
  uint32_t count, QUIC_SEND_FLAGS flags, void *context)
{
  CHECK(stream == (HQUIC)(uintptr_t)1 && count == 1 && flags == QUIC_SEND_FLAG_FIN);
  CHECK(context == ism_msquic_runtime_send_cookie(&f.runtime));
  CHECK(buffers[0].Buffer == f.send && buffers[0].Length == 19);
  uint8_t expected[19]; memcpy(expected, query, sizeof expected); expected[4] = 0x81;
  CHECK(memcmp(expected, f.send, sizeof expected) == 0);
  ++sends;
  return fail_send ? QUIC_STATUS_INVALID_STATE : QUIC_STATUS_SUCCESS;
}

static void QUIC_API shutdown_connection(HQUIC connection, QUIC_CONNECTION_SHUTDOWN_FLAGS flags,
  QUIC_UINT62 error)
{
  CHECK(connection == (HQUIC)(uintptr_t)2 && flags == QUIC_CONNECTION_SHUTDOWN_FLAG_NONE && error == 2);
  ++shutdowns;
}

static const QUIC_API_TABLE api = {.StreamSend = submit, .ConnectionShutdown = shutdown_connection};

static void initialize(void)
{
  memset(&f, 0, sizeof f);
  memset(f.ingress, 0x79, sizeof f.ingress);
  memset(f.send, 0x79, sizeof f.send);
  memset(f.response, 0x79, sizeof f.response);
  memset(query, 0, sizeof query);
  query[1] = 17; query[4] = 1; query[7] = 1; query[16] = query[18] = 1;
  calls = fins = sends = shutdowns = final_length = 0;
  bad_abi = fail_send = false;
  ism_msquic_adapter_init(&f.adapter, f.response, sizeof f.response, f.send, sizeof f.send,
    ism_msquic_runtime_send, &f.runtime);
  ism_shell_event_queue_init(&f.queue, f.events, 2);
  ism_msquic_runtime_stream_init(&f.runtime, &f.adapter, &f.queue, 4, f.ingress, sizeof f.ingress);
  ism_msquic_runtime_bind_msquic_stream(&f.runtime, &api, (HQUIC)(uintptr_t)1);
  f.runtime.connection = (HQUIC)(uintptr_t)2;
}

static QUIC_STATUS event(QUIC_STREAM_EVENT *e)
{
  return ism_msquic_runtime_stream_callback((HQUIC)(uintptr_t)1, &f.runtime, e);
}

static QUIC_STATUS receive(QUIC_BUFFER *buffers, uint32_t count, bool fin)
{
  QUIC_STREAM_EVENT e = {.Type = QUIC_STREAM_EVENT_RECEIVE};
  e.RECEIVE.Buffers = buffers; e.RECEIVE.BufferCount = count;
  e.RECEIVE.Flags = fin ? QUIC_RECEIVE_FLAG_FIN : QUIC_RECEIVE_FLAG_NONE;
  for (uint32_t i = 0; i < count && buffers != NULL; ++i) e.RECEIVE.TotalBufferLength += buffers[i].Length;
  return event(&e);
}

static void finish(void)
{
  if (f.runtime.send_in_flight) {
    QUIC_STREAM_EVENT e = {.Type = QUIC_STREAM_EVENT_SEND_COMPLETE};
    e.SEND_COMPLETE.ClientContext = ism_msquic_runtime_send_cookie(&f.runtime);
    CHECK(QUIC_SUCCEEDED(event(&e)));
    CHECK(QUIC_FAILED(event(&e)));
  }
  CHECK(ism_msquic_adapter_dispose(&f.adapter));
}

static void splits(void)
{
  for (uint32_t split = 0; split <= sizeof query; ++split) {
    initialize();
    uint8_t original[19]; memcpy(original, query, sizeof query);
    QUIC_BUFFER buffers[] = {{split, query}, {0, NULL}, {sizeof query - split, query + split}, {0, NULL}};
    CHECK(QUIC_SUCCEEDED(receive(buffers, 4, true)));
    CHECK(calls == (split != 0 && split != sizeof query ? 2U : 1U));
    CHECK(fins == 1 && final_length == (split == sizeof query ? split : sizeof query - split));
    CHECK(sends == 1 && f.runtime.received_fin && f.queue.count == 0 && f.adapter.connection.send_pending);
    CHECK(memcmp(query, original, sizeof query) == 0);
    unsigned before = calls;
    QUIC_STREAM_EVENT fin = {.Type = QUIC_STREAM_EVENT_PEER_SEND_SHUTDOWN};
    CHECK(QUIC_SUCCEEDED(event(&fin)) && QUIC_SUCCEEDED(receive(NULL, 0, true)));
    CHECK(calls == before && sends == 1);
    memcpy(&saved, &f, sizeof f);
    QUIC_BUFFER extra = {1, query};
    CHECK(QUIC_FAILED(receive(&extra, 1, false)) && shutdowns == 1);
    CHECK(calls == before && memcmp(&f, &saved, sizeof f) == 0);
    finish();
  }
}

static void empty_and_rejected(void)
{
  initialize();
  QUIC_BUFFER all = {sizeof query, query};
  CHECK(QUIC_SUCCEEDED(receive(&all, 1, false)) && sends == 0);
  CHECK(QUIC_SUCCEEDED(receive(NULL, 0, true)) && final_length == 0 && sends == 1);
  finish();
  initialize();
  QUIC_BUFFER empty[] = {{0, NULL}, {0, NULL}};
  CHECK(QUIC_FAILED(receive(empty, 2, true)) && calls == 1 && fins == 1 && sends == 0);
  CHECK(!f.runtime.received_fin && shutdowns == 1);
  finish();
  for (unsigned bad = 0; bad < 5; ++bad) {
    initialize();
    all = (QUIC_BUFFER){sizeof query, query};
    if (bad == 0) query[2] = 1;
    if (bad == 1) all.Length = 1;
    if (bad == 2) query[1] = 11;
    if (bad == 3) bad_abi = true;
    if (bad == 4) all.Buffer = NULL;
    CHECK(QUIC_FAILED(receive(&all, 1, true)) && sends == 0 && !f.runtime.received_fin);
    CHECK(shutdowns == 1 && calls == (bad >= 3 ? 0U : 1U));
    finish();
  }
  initialize();
  fail_send = true;
  all = (QUIC_BUFFER){sizeof query, query};
  CHECK(QUIC_SUCCEEDED(receive(&all, 1, true)) && sends == 1);
  CHECK(!f.adapter.send_in_flight && !f.runtime.send_in_flight && f.runtime.received_fin);
  CHECK(ism_msquic_runtime_on_fin(&f.runtime) && calls == 1);
  finish();
}

static void storage_checks(void)
{
  initialize();
  ism_stream_context *inconsistent = ism_shell_open_stream(&f.adapter.connection, 4);
  CHECK(inconsistent != NULL);
  inconsistent->sc_phase = (ism_stream_phase){.tag = ISM_STREAM_BODY, .case_ReadingMessage = {12, 12}};
  CHECK(!ism_msquic_runtime_on_fin(&f.runtime));
  CHECK(inconsistent->sc_phase.tag == ISM_STREAM_DONE && calls == 0 && sends == 0);
  finish();
  for (unsigned bad = 0; bad < 9; ++bad) {
    initialize();
    switch (bad) {
      case 0: f.runtime.ingress_buffer = f.send + 20; f.runtime.ingress_capacity = 20; break;
      case 1: f.runtime.ingress_buffer = f.response; break;
      case 2: f.runtime.ingress_buffer = (uint8_t *)&f.adapter; break;
      case 3: f.runtime.ingress_buffer = (uint8_t *)&f.runtime; break;
      case 4: f.runtime.ingress_buffer = (uint8_t *)&f.queue; break;
      case 5: f.runtime.ingress_buffer = (uint8_t *)f.events; break;
      case 6: f.runtime.ingress_buffer = query; break;
      case 7: f.runtime.ingress_capacity = 1; break;
      case 8: CHECK(ism_shell_event_queue_enqueue_ready_response(&f.queue, 99)); break;
    }
    memcpy(&saved, &f, sizeof f);
    QUIC_BUFFER all = {sizeof query, query};
    CHECK(QUIC_FAILED(receive(&all, 1, true)) && calls == 0 && sends == 0);
    CHECK(memcmp(&saved, &f, sizeof f) == 0);
    finish();
  }
  initialize();
  memcpy(&saved, &f, sizeof f);
  CHECK(ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 4,
    (uint8_t *)&f.adapter.connection, sizeof f.adapter.connection, 1, true) == 3);
  CHECK(memcmp(&saved, &f, sizeof f) == 0 && calls == 0);
  CHECK(!ism_shell_event_queue_enqueue_authenticated_stream_fragment(&f.queue, 4, query, 1, 2, true));
  CHECK(ism_shell_event_queue_enqueue_authenticated_stream_fragment(&f.queue, 4, query, sizeof query, sizeof query, true));
  CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter) && sends == 1);
  ism_msquic_runtime_stream other;
  ism_msquic_runtime_stream_init(&other, &f.adapter, &f.queue, 8, f.send + 20, 20);
  ism_msquic_runtime_buffer b = {query, 1};
  memcpy(&saved, &f, sizeof f);
  CHECK(!ism_msquic_runtime_on_receive(&other, &b, 1));
  CHECK(ism_shell_on_authenticated_stream_fragment(&f.adapter.connection, 4, query, sizeof query, 1, false) == 3);
  CHECK(memcmp(&saved, &f, sizeof f) == 0 && calls == 1);
  CHECK(ism_shell_event_queue_enqueue_authenticated_stream_fragment(&f.queue, 8, f.send + 20, 20, 1, false));
  CHECK(!ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
  CHECK(memcmp(saved.send, f.send, sizeof f.send) == 0 && calls == 1);
  other.ingress_buffer = f.ingress; other.ingress_capacity = sizeof f.ingress;
  b.len = sizeof query;
  CHECK(ism_msquic_runtime_on_receive(&other, &b, 1) && ism_msquic_runtime_on_fin(&other));
  CHECK(calls == 3 && sends == 1 && other.received_fin);
  CHECK(memcmp(saved.send, f.send, sizeof f.send) == 0);
  finish();
}

int main(void)
{
  splits();
  empty_and_rejected();
  storage_checks();
  puts("Combined ingress runtime tests passed.");
  return 0;
}
