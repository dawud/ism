#include "DNS_Migration_PulseShellScheduler.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { \
  fprintf(stderr, "The scheduler failed at line %d.\n", __LINE__); \
  exit(1); \
} } while (0)

typedef DNS_Migration_PulseStream_stream_context Context;
typedef DNS_Migration_PulseMultiplexer_connection_context Connection;
typedef DNS_Migration_PulseShellScheduler_shell_event Event;
typedef DNS_Migration_PulseSend_outcome Outcome;

static uint8_t validate(uint8_t *request, uint32_t name, uint32_t offset, uint32_t length)
{
  (void)request;
  (void)name;
  (void)offset;
  (void)length;
  abort();
}

static uint8_t parse(uint8_t *request, uint32_t length)
{
  (void)request;
  (void)length;
  abort();
}

static void dispatch(Event event)
{
  DNS_Migration_PulseShellScheduler_dispatch_shell_event(validate, parse, event);
}

static void data(Context *ctx, uint8_t *input, uint32_t length, bool fin)
{
  dispatch((Event){
    .tag = DNS_Migration_PulseShellScheduler_AuthenticatedStreamData,
    .case_AuthenticatedStreamData = {
      .ptr = ctx,
      .fragment = {.msif_stream_id = ctx->sc_id, .msif_data = input, .msif_len = length, .msif_fin = fin}
    }
  });
}

static void ready(Connection *conn, uint64_t id, uint8_t *response, uint32_t capacity)
{
  dispatch((Event){
    .tag = DNS_Migration_PulseShellScheduler_ProcessingReady,
    .case_ProcessingReady = {.cp = conn, .response = response, .capacity = capacity, .id = id}
  });
}

static void finish(Connection *conn, uint64_t id, uint8_t *response, Outcome outcome)
{
  dispatch((Event){
    .tag = DNS_Migration_PulseShellScheduler_ResponseSendFinished,
    .case_ResponseSendFinished = {
      .cp = conn,
      .descriptor = {.stream_id = id, .data = response, .length = 12, .fin = true},
      .outcome = outcome
    }
  });
}

static void sequence(unsigned split, bool bad_id, Outcome outcome)
{
  static uint8_t first[65535], second[65535];
  uint8_t input[15] = {[1] = 12, [3] = bad_id, [13] = 0xa5};
  uint8_t original[sizeof input], response[16], expected[16];
  memcpy(original, input, sizeof input);
  memset(first, 0xff, sizeof first);
  memset(second, 0x34, sizeof second);
  memset(response, 0x79, sizeof response);
  memcpy(expected, response, sizeof expected);

  Context a = {.sc_id = 4, .sc_phase = {.tag = DNS_QUIC_StreamModel_ReadingLength}, .sc_buf = first};
  Context b = {.sc_id = 4, .sc_phase = {.tag = DNS_QUIC_StreamModel_Processing, .case_Processing = 12},
               .sc_buf = second};
  Context *slots[] = {&a, &b};
  Connection conn = {.cc_active = slots, .cc_num = 2, .cc_capacity = 2};

  data(&a, input, split, false);
  ready(&conn, 4, response, sizeof response);
  CHECK(!memcmp(response, expected, sizeof response));
  data(&a, input + split, 14 - split, true);
  CHECK(!memcmp(input, original, sizeof input));
  CHECK(!memcmp(first, original + 2, 12) && first[12] == 0xff);
  CHECK(a.sc_id == 4 && a.sc_buf == first);
  if (bad_id) CHECK(a.sc_phase.tag == DNS_QUIC_StreamModel_Done);
  else CHECK(a.sc_phase.tag == DNS_QUIC_StreamModel_Processing && a.sc_phase.case_Processing == 12);

  ready(&conn, 99, response, 12);
  ready(&conn, 4, response, 11);
  CHECK(!memcmp(response, expected, sizeof response));
  ready(&conn, 4, response, 12);
  if (!bad_id) {
    memset(expected, 0, 12);
    expected[2] = 0x81;
    expected[3] = 1;
  }
  CHECK(!memcmp(response, expected, sizeof response));
  finish(&conn, 99, response, outcome);
  CHECK(conn.cc_num == 2 && slots[0] == &a && slots[1] == &b);
  finish(&conn, 4, response, outcome);
  CHECK(conn.cc_num == 1 && slots[0] == &b && slots[1] == &a);
  CHECK(!memcmp(response, expected, sizeof response));

  ready(&conn, 4, response, sizeof response);
  memset(expected, 0, 12);
  expected[0] = expected[1] = 0x34;
  expected[2] = 0x81;
  expected[3] = 1;
  CHECK(!memcmp(response, expected, sizeof response));
  finish(&conn, 4, response, outcome);
  CHECK(!conn.cc_num && conn.cc_capacity == 2 && conn.cc_active == slots);
  memset(response, 0x79, sizeof response);
  ready(&conn, 4, response, sizeof response);
  finish(&conn, 4, response, outcome);
  for (size_t i = 0; i < sizeof response; ++i) CHECK(response[i] == 0x79);
  CHECK(!conn.cc_num && !memcmp(first, original + 2, 12));
  for (size_t i = 12; i < sizeof first; ++i) CHECK(first[i] == 0xff);
  for (size_t i = 0; i < sizeof second; ++i) CHECK(second[i] == 0x34);
}

int main(void)
{
  unsigned count = 0;
  for (unsigned split = 0; split <= 14; ++split) {
    for (unsigned bad_id = 0; bad_id < 2; ++bad_id) {
      sequence(split, bad_id, DNS_Migration_PulseSend_SendCompleted);
      sequence(split, bad_id, DNS_Migration_PulseSend_SendDropped);
      count += 2;
    }
  }
  printf("The scheduler tests passed for %u event sequences.\n", count);
  return 0;
}
