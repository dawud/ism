#include "pulse_send_adapter.h"
#include "pulse_stream_adapter.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(test) do { if (!(test)) { \
  fprintf(stderr, "Stream check failed at line %d (%s)\n", __LINE__, #test); exit(1); \
} } while (0)

_Static_assert(ISM_PULSE_STREAM_ABI_VERSION == 1 && ISM_PULSE_MESSAGE_CAPACITY == 65535,
               "Unexpected stream interface");
_Static_assert(ISM_PULSE_LENGTH == 0 && ISM_PULSE_LENGTH_HIGH == 1 && ISM_PULSE_BODY == 2 &&
               ISM_PULSE_AWAITING_FIN == 3 && ISM_PULSE_PROCESSING == 4 && ISM_PULSE_DONE == 5,
               "Unexpected phase tags");
_Static_assert(sizeof(size_t) == 8 && sizeof(ism_pulse_phase) == 12 && _Alignof(ism_pulse_phase) == 4 &&
               offsetof(ism_pulse_phase, expected) == 0 && offsetof(ism_pulse_phase, current) == 4 &&
               offsetof(ism_pulse_phase, tag) == 8 && offsetof(ism_pulse_phase, high) == 9,
               "Unexpected phase layout");
_Static_assert(sizeof(ism_pulse_result) == 16 && _Alignof(ism_pulse_result) == 4 &&
               offsetof(ism_pulse_result, phase) == 0 && offsetof(ism_pulse_result, code) == 12,
               "Unexpected result layout");

static void rejected(ism_pulse_result r)
{
  CHECK(r.code == 3 && r.phase.tag == ISM_PULSE_DONE && r.phase.expected == 0 &&
        r.phase.current == 0 && r.phase.high == 0);
}

static void descriptors(void)
{
  const size_t n = ISM_PULSE_MESSAGE_CAPACITY;
  static uint8_t bytes[ISM_PULSE_MESSAGE_CAPACITY + 4];
  uint8_t *message = bytes + 2;
  const ism_pulse_phase body = {.tag = ISM_PULSE_BODY, .expected = 12};
  bytes[0] = 0xa5;
  rejected(ism_pulse_stream_data(body, 7, message, n, bytes, 3, 1));
  rejected(ism_pulse_stream_data(body, 7, message, n + 1, message + n, 2, 1));
  rejected(ism_pulse_stream_data(body, 7, message, SIZE_MAX, bytes, 1, 1));
  rejected(ism_pulse_stream_data(body, 7, message, n, bytes, SIZE_MAX, 1));
  CHECK(message[0] == 0 && bytes[0] == 0xa5);
  CHECK(ism_pulse_stream_data(body, 7, message, n, bytes, 2, 1).code == 1);
  CHECK(message[0] == 0xa5 && message[1] == 0 && bytes[0] == 0xa5);
  CHECK(ism_pulse_stream_data(body, 7, message, n, message, SIZE_MAX, 0).code == 1);

  const ism_pulse_phase waiting = {.tag = ISM_PULSE_AWAITING_FIN, .expected = 12};
  uint8_t id[2] = {0};
  rejected(ism_pulse_stream_fin(waiting, 7, NULL, 2));
  rejected(ism_pulse_stream_fin(waiting, 7, id, SIZE_MAX));
  rejected(ism_pulse_stream_fin((ism_pulse_phase){.tag = 99}, 7, id, 2));
  rejected(ism_pulse_stream_fin((ism_pulse_phase){.tag = ISM_PULSE_PROCESSING, .expected = 65536},
                                7, id, 2));
  CHECK(ism_pulse_stream_fin(waiting, 7, id, sizeof id).code == 2);
}

static void shell(void)
{
  static ism_shell_connection conn;
  const uint64_t a = UINT64_MAX, b = UINT32_MAX;
  uint8_t frame[14] = {0, 12, 0, 0, 1, [13] = 0xa5};
  uint8_t response[14] = {0, 12};
  ism_shell_connection_init(&conn);
  CHECK(ism_shell_on_authenticated_stream_data(&conn, a, frame, 1) == 0);
  ism_stream_context *first = ism_shell_find_stream(&conn, a);
  CHECK(first && first->sc_id == a && first->sc_phase.tag == ISM_STREAM_LENGTH_HIGH);
  CHECK(ism_shell_dispatch_authenticated_stream_data(&conn, a, frame + 1, 5) == 1);
  CHECK(first->sc_phase.tag == ISM_STREAM_BODY && first->sc_phase.case_ReadingMessage.fst == 12 &&
        first->sc_phase.case_ReadingMessage.snd == 4);
  CHECK(ism_shell_on_authenticated_stream_data(&conn, a, frame + 6, 8) == 4);
  CHECK(first->sc_phase.tag == ISM_STREAM_AWAITING_FIN && first->sc_phase.case_AwaitingFin == 12);
  CHECK(memcmp(first->sc_buf, frame + 2, 12) == 0);
  CHECK(ism_shell_on_authenticated_stream_fin(&conn, a) == 2);
  CHECK(first->sc_phase.tag == ISM_STREAM_PROCESSING && first->sc_phase.case_Processing == 12);

  CHECK(ism_pulse_shell_send_begin(&conn, response, sizeof response, sizeof response, a, true));
  CHECK(ism_shell_on_authenticated_stream_data(&conn, a, frame, 1) == 3);
  CHECK(ism_shell_on_authenticated_stream_fin(&conn, a) == 3);
  CHECK(first->sc_phase.tag == ISM_STREAM_PROCESSING && memcmp(first->sc_buf, frame + 2, 12) == 0);
  CHECK(ism_shell_dispatch_authenticated_stream_data(&conn, b, frame, sizeof frame) == 4);
  ism_stream_context *second = ism_shell_find_stream(&conn, b);
  CHECK(second && second != first && second->sc_id == b && second->sc_buf != first->sc_buf);
  CHECK(ism_pulse_shell_send_finish(&conn, conn.send_session, conn.send_descriptor.notification, false));
  CHECK(!ism_shell_find_stream(&conn, a) && ism_shell_find_stream(&conn, b) == second);
  CHECK(ism_shell_on_authenticated_stream_fin(&conn, b) == 2);
  CHECK(ism_shell_on_authenticated_stream_fin(&conn, b) == 2);
  CHECK(memcmp(second->sc_buf, frame + 2, 12) == 0);
  CHECK(ism_shell_dispatch_stream_reset(&conn, b) == 1);

  CHECK(ism_shell_on_authenticated_stream_data(&conn, b, NULL, 0) == 0);
  CHECK(ism_shell_on_authenticated_stream_fin(&conn, b) == 3);
  CHECK(ism_shell_dispatch_stream_reset(&conn, b) == 1);
  frame[3] = 1;
  CHECK(ism_shell_on_authenticated_stream_data(&conn, a, frame, sizeof frame) == 4);
  CHECK(ism_shell_on_authenticated_stream_fin(&conn, a) == 3);
  CHECK(ism_shell_dispatch_stream_reset(&conn, a) == 1);
  first = ism_shell_open_stream(&conn, a);
  CHECK(first && first->sc_phase.tag == ISM_STREAM_LENGTH);
  CHECK(ism_pulse_ingress_data(first, b, frame, 1) == 3);
  CHECK(first->sc_id == a && first->sc_phase.tag == ISM_STREAM_DONE);
  CHECK(ism_shell_dispatch_stream_reset(&conn, a) == 1 && conn.ctx.cc_num == 0);
  CHECK(ism_pulse_shell_send_dispose(&conn));
}

int main(void)
{
  descriptors();
  shell();
  puts("The Rust stream interface passed the C shell tests.");
  return 0;
}
