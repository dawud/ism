#include "ism_pulse_ingress.h"
#include "pulse_send_adapter.h"
#include "pulse_stream_adapter.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(test) do { if (!(test)) { \
  fprintf(stderr, "Guarded shell test failed at line %d (%s)\n", __LINE__, #test); exit(1); \
} } while (0)

#ifdef ISM_TEST_RUST_INGRESS
extern unsigned ism_rust_pending_calls;
#endif

static ism_shell_connection conn, saved;
static uint8_t storage[80], *const response = storage + 16;
static uint8_t frame[14] = {0, 12, 0, 0, 1, [13] = 0xa5};
static const uint64_t reserved = UINT64_MAX, other = UINT32_MAX;

static void check_pending(void)
{
  CHECK(conn.send_pending && !conn.send_retired);
  ism_pulse_send_descriptor d;
  CHECK(ism_pulse_send_inspect(conn.send_session, &d) == ISM_PULSE_SEND_ACCEPTED);
  CHECK(d.notification.stream_id == reserved && d.notification.generation == 1);
  CHECK(d.length == 14 && d.fin == 1 && d.data == response && d.physical_slot == 0);
  CHECK(conn.send_descriptor.notification.stream_id == d.notification.stream_id &&
        conn.send_descriptor.notification.generation == d.notification.generation &&
        conn.send_descriptor.data == d.data && conn.send_descriptor.length == d.length &&
        conn.send_descriptor.fin == d.fin && conn.send_descriptor.physical_slot == d.physical_slot);
  for (size_t i = 0; i < sizeof storage; ++i) CHECK(storage[i] == 0x79);

  ism_pulse_table table;
  CHECK(ism_pulse_send_snapshot(conn.send_session, &table) == ISM_PULSE_SEND_ACCEPTED);
  CHECK(table.count == conn.ctx.cc_num && table.capacity == conn.ctx.cc_capacity);
  for (uint32_t i = 0; i < table.count; ++i) {
    CHECK(table.order[i] < ISM_SHELL_MAX_STREAMS);
    ism_pulse_table_slot slot = table.slots[table.order[i]];
    ism_stream_context *live = conn.active[i];
    CHECK(slot.id == live->sc_id && slot.message == live->sc_buf);
    ism_pulse_phase phase = ism_pulse_phase_to_wire(live->sc_phase);
    CHECK(phase.tag == slot.phase.tag && phase.high == slot.phase.high &&
          phase.expected == slot.phase.expected && phase.current == slot.phase.current);
  }
  CHECK(memcmp(conn.streams[0].message_buffer, frame + 2, 12) == 0);
}

static void reject(uint64_t id, uint8_t *input, uint32_t capacity, uint32_t length)
{
  memcpy(&saved, &conn, sizeof conn);
#ifdef ISM_TEST_RUST_INGRESS
  unsigned calls = ism_rust_pending_calls;
#endif
  CHECK(ism_shell_on_authenticated_stream_fragment(&conn, id, input, capacity, length, true) == 3);
  CHECK(conn.ctx.cc_num == saved.ctx.cc_num && conn.ctx.cc_capacity == saved.ctx.cc_capacity);
  CHECK(conn.ctx.cc_active == saved.ctx.cc_active && conn.send_session == saved.send_session);
  for (unsigned i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) {
    const ism_shell_stream *a = &conn.streams[i], *b = &saved.streams[i];
    CHECK(conn.active[i] == saved.active[i] && a->active == b->active);
    CHECK(a->ctx.sc_id == b->ctx.sc_id && a->ctx.sc_buf == b->ctx.sc_buf);
    ism_pulse_phase x = ism_pulse_phase_to_wire(a->ctx.sc_phase);
    ism_pulse_phase y = ism_pulse_phase_to_wire(b->ctx.sc_phase);
    CHECK(x.tag == y.tag && x.high == y.high && x.expected == y.expected && x.current == y.current);
    CHECK(memcmp(a->message_buffer, b->message_buffer, sizeof a->message_buffer) == 0);
  }
#ifdef ISM_TEST_RUST_INGRESS
  CHECK(calls == ism_rust_pending_calls);
#endif
  check_pending();
}

static void begin(void)
{
  ism_shell_connection_init(&conn);
  memset(storage, 0x79, sizeof storage);
  CHECK(ism_shell_on_authenticated_stream_fragment(&conn, reserved, frame, 14, 14, true) == 2);
}

static void reserve(void)
{
  CHECK(ism_pulse_shell_send_begin(&conn, response, sizeof storage - 16, 14, reserved, true));
  check_pending();
}

static void finish(bool dropped)
{
  ism_pulse_send_notification n = conn.send_descriptor.notification;
  CHECK(ism_pulse_shell_send_finish(&conn, conn.send_session, n, dropped));
  CHECK(!ism_pulse_shell_send_finish(&conn, conn.send_session, n, dropped));
  CHECK(ism_shell_find_stream(&conn, reserved) == NULL);
  CHECK(ism_pulse_shell_send_dispose(&conn));
}

static void split_frame(uint32_t split, bool dropped)
{
  begin();
  reserve();
  reject(reserved, frame, sizeof frame, sizeof frame);
  reject(reserved, NULL, 0, 0);
  reject(other, NULL, 1, 1);
  reject(other, frame, 1, 2);
  reject(other, response + 32, 1, 1);
  reject(other, storage, 17, 1);
  reject(other, (uint8_t *)conn.send_session, 1, 1);
  for (unsigned i = 0; i < ISM_SHELL_MAX_STREAMS; ++i)
    reject(other, conn.streams[i].message_buffer, 1, 1);

#ifdef ISM_TEST_RUST_INGRESS
  unsigned calls = ism_rust_pending_calls;
#endif
  CHECK(ism_shell_on_authenticated_stream_fragment(&conn, other, frame, 14, split, false) ==
        (split < 2 ? 0 : split == 14 ? 4 : 1));
  check_pending();
  uint8_t *tail = split == 14 ? response : frame + split;
  CHECK(ism_shell_on_authenticated_stream_fragment(&conn, other, tail, 14 - split, 14 - split, true) == 2);
  check_pending();
#ifdef ISM_TEST_RUST_INGRESS
  CHECK(ism_rust_pending_calls == calls + 2);
#endif
  ism_stream_context *target = ism_shell_find_stream(&conn, other);
  CHECK(target && target->sc_phase.tag == ISM_STREAM_PROCESSING && target->sc_phase.case_Processing == 12);
  CHECK(memcmp(target->sc_buf, frame + 2, 12) == 0 && target->sc_buf[12] == 0);
  reject(other, response + 63, 1, 1);
  finish(dropped);
  CHECK(conn.ctx.cc_num == 1 && conn.active[0] == target && target->sc_id == other);
}

static void empty_fin(void)
{
  begin();
  ism_stream_context *target = ism_shell_open_stream(&conn, other);
  CHECK(target);
  target->sc_phase = (ism_stream_phase){.tag = ISM_STREAM_BODY, .case_ReadingMessage = {12, 12}};
  reserve();
  reject(other, NULL, 0, 0);
  CHECK(ism_shell_dispatch_stream_reset(&conn, other) == 1);
  uint8_t excess[15] = {0, 12, 0, 0, 1, [13] = 0x66, [14] = 0x77};
  CHECK(ism_shell_on_authenticated_stream_fragment(&conn, other, excess, 15, 15, true) == 3);
  target = ism_shell_find_stream(&conn, other);
  CHECK(target && target->sc_phase.tag == ISM_STREAM_DONE);
  CHECK(memcmp(target->sc_buf, excess + 2, 12) == 0 && target->sc_buf[12] == 0);
  check_pending();
  finish(false);
}

int main(void)
{
  CHECK(ism_pulse_ingress_abi_version() == ISM_PULSE_INGRESS_ABI_VERSION);
  for (uint32_t split = 0; split <= sizeof frame; ++split) {
    split_frame(split, false);
    split_frame(split, true);
  }
  empty_fin();
  puts("The guarded shell passed the combined ingress tests.");
  return 0;
}
