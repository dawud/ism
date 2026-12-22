#include "ism_event_queue.h"
#include "ism_pulse_worker.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Worker smoke failure at line %d: %s\n", __LINE__, #x); exit(1); } } while (0)

uint32_t __real_ism_pulse_worker_dispatch(const ism_pulse_table *, uint64_t, uint8_t,
  ism_pulse_worker_parser, uint8_t *, size_t, uint32_t);
static unsigned worker_calls, sends;
static bool send_failure;
static uint32_t wanted_send;
static uint8_t expected[64], query[19];
typedef struct {
  ism_msquic_adapter adapter;
  ism_shell_event_queue queue;
  ism_shell_event events[4];
  uint8_t response[64], send[64], scratch[64];
} Fixture;
static Fixture f, saved;
static uint32_t (*header_ops[])(ism_shell_connection *, uint64_t, uint8_t *, uint32_t) = {
  ism_shell_process_ready_stream, ism_shell_dispatch_ready_stream,
  ism_shell_process_ready_stream_empty_response, ism_shell_dispatch_ready_stream_empty_response};

uint32_t __wrap_ism_pulse_worker_dispatch(const ism_pulse_table *table, uint64_t id, uint8_t mode,
  ism_pulse_worker_parser parse, uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  CHECK(!f.adapter.connection.send_pending && !parse && destination_capacity == capacity);
  if (mode == ISM_PULSE_WORKER_VALIDATED) {
    CHECK(destination == f.response);
    for (uint32_t i = 0; i < table->count; ++i) {
      const ism_pulse_table_slot *slot = &table->slots[table->order[i]];
      if (slot->id != id) continue;
      if (slot->phase.tag == ISM_PULSE_PROCESSING) {
        CHECK(slot->message_capacity == ISM_SHELL_STREAM_BUFFER_SIZE && slot->phase.expected == 17);
        CHECK(memcmp(slot->message, query + 2, 17) == 0);
        ++worker_calls;
      }
      break;
    }
  } else {
    CHECK(destination == f.scratch && (mode == ISM_PULSE_WORKER_FORMERR || mode == ISM_PULSE_WORKER_EMPTY_NOERROR));
  }
  return __real_ism_pulse_worker_dispatch(table, id, mode, parse, destination, destination_capacity, capacity);
}

static bool submit(void *ctx, uint64_t id, uint8_t *data, uint32_t length, bool fin)
{
  CHECK(ctx == &f && (id == 4 || id == 8) && fin);
  CHECK(data == f.send && length == wanted_send && memcmp(data, expected, length) == 0);
  ++sends;
  return !send_failure;
}

static void initialize(unsigned mode)
{
  memset(&f, 0, sizeof f);
  memset(f.response, 0xa5, sizeof f.response);
  memset(f.send, 0xa5, sizeof f.send);
  memset(query, 0, sizeof query);
  query[1] = 17;
  query[4] = 1;
  query[7] = mode == 1 ? 2 : 1;
  query[16] = query[18] = 1;
  if (mode == 2) query[3] = 1;
  wanted_send = mode == 1 ? 14 : 19;
  memset(expected, 0xa5, sizeof expected);
  if (mode == 1) {
    memset(expected, 0, 14);
    expected[1] = 12;
    expected[4] = 0x81;
    expected[5] = 1;
  } else {
    memcpy(expected, query, sizeof query);
    expected[4] = 0x81;
  }
  sends = worker_calls = 0;
  ism_msquic_adapter_init(&f.adapter, f.response, mode == 3 ? 16 : sizeof f.response,
                         f.send, mode == 4 ? 18 : sizeof f.send, submit, &f);
  ism_shell_event_queue_init(&f.queue, f.events, 4);
}

static void receive(uint64_t id, bool finish)
{
  unsigned before = worker_calls;
  CHECK(ism_shell_event_queue_enqueue_authenticated_stream_bytes(&f.queue, id, query, 1));
  CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
  CHECK(ism_shell_event_queue_enqueue_ready_response(&f.queue, id));
  CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
  CHECK(worker_calls == before);
  CHECK(ism_shell_event_queue_enqueue_authenticated_stream_bytes(&f.queue, id, query + 1, sizeof query - 1));
  CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
  CHECK(ism_shell_event_queue_enqueue_ready_response(&f.queue, id));
  CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
  CHECK(worker_calls == before);
  if (finish) {
    CHECK(ism_shell_event_queue_enqueue_authenticated_stream_fin(&f.queue, id));
    CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter) == (query[3] == 0));
  }
}

static void ready(uint64_t id)
{
  CHECK(ism_shell_event_queue_enqueue_ready_response(&f.queue, id));
  CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
}

static void scenario(unsigned mode, bool drop, bool fail)
{
  initialize(mode);
  send_failure = fail;
  ready(99);
  CHECK(worker_calls == 0 && sends == 0);
  receive(4, true);
  CHECK(worker_calls == (unsigned)(mode != 2));
  bool submitted = mode < 2;
  CHECK(sends == (unsigned)submitted);
  if (submitted) CHECK(memcmp(f.send, expected, sizeof expected) == 0);
  else for (unsigned i = 0; i < sizeof f.send; ++i) CHECK(f.send[i] == 0xa5);
  if (submitted && !fail) {
    CHECK(f.adapter.send_in_flight && f.adapter.connection.send_pending);
    ism_msquic_send_receipt first = f.adapter.send_receipt;
    receive(8, true);
    ready(8);
    CHECK(worker_calls == 1 && sends == 1);
    memcpy(&saved, &f, sizeof f);
    CHECK(ism_shell_process_ready_stream_validated_minimal_response(
      &f.adapter.connection, 8, f.send, sizeof f.send) == 0);
    CHECK(ism_shell_dispatch_ready_stream_validated_minimal_response(
      &f.adapter.connection, 8, f.send + first.length, 1) == 0);
    CHECK(ism_shell_dispatch_ready_stream_validated_minimal_response(
      &f.adapter.connection, 4, f.scratch, sizeof f.scratch) == 0);
    for (unsigned op = 0; op < sizeof header_ops / sizeof header_ops[0]; ++op) {
      CHECK(header_ops[op](&f.adapter.connection, 8, f.send, sizeof f.send) == 0);
      CHECK(header_ops[op](&f.adapter.connection, 8, f.send + first.length, sizeof f.send - first.length) == 0);
      CHECK(header_ops[op](&f.adapter.connection, 4, f.scratch, sizeof f.scratch) == 0);
    }
    CHECK(worker_calls == 1 && memcmp(&f, &saved, sizeof f) == 0);
    CHECK(ism_shell_event_queue_enqueue_send_notification(&f.queue, first, drop));
    CHECK(ism_shell_event_queue_dispatch_one(&f.queue, &f.adapter));
    CHECK(!f.adapter.send_in_flight && !f.adapter.connection.send_pending);
    for (unsigned op = 0; op < sizeof header_ops / sizeof header_ops[0]; ++op) {
      uint8_t header[64] = {0};
      memset(f.scratch, 0xa5, sizeof f.scratch);
      memset(header, 0xa5, sizeof header);
      memset(header, 0, 12);
      header[2] = 0x81;
      header[3] = op < 2 ? 1 : 0;
      CHECK(header_ops[op](&f.adapter.connection, 8, f.scratch, sizeof f.scratch) == 12);
      CHECK(memcmp(header, f.scratch, sizeof header) == 0);
    }
    ready(8);
    CHECK(worker_calls == 2 && sends == 2 && f.adapter.send_in_flight);
    CHECK(!ism_msquic_adapter_on_send_notification(&f.adapter, first, false));
    CHECK(ism_msquic_adapter_on_send_notification(&f.adapter, f.adapter.send_receipt, drop));
    CHECK(memcmp(f.send, expected, sizeof expected) == 0);
  } else {
    CHECK(!f.adapter.send_in_flight && !f.adapter.connection.send_pending);
  }
  CHECK(ism_msquic_adapter_dispose(&f.adapter));
}

int main(void)
{
  for (unsigned mode = 0; mode < 5; ++mode)
    for (unsigned drop = 0; drop < 2; ++drop)
      for (unsigned fail = 0; fail < 2; ++fail) scenario(mode, drop != 0, fail != 0);
  initialize(0);
  receive(4, false);
  CHECK(ism_msquic_adapter_on_stream_reset(&f.adapter, 4));
  ready(4);
  CHECK(worker_calls == 0 && sends == 0);
  CHECK(ism_msquic_adapter_dispose(&f.adapter));
  puts("Pulse worker runtime tests passed.");
  return 0;
}
