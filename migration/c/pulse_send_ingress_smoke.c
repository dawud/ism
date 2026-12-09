#include "ism_pulse_send.h"
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef ISM_SEND_INGRESS_DIRECT_TEST
#include "DNS_Migration_PulseSend.h"
#include "pulse_phase_decode.h"
static DNS_Migration_PulseStream_stream_context contexts[4], *order[4];
static DNS_Migration_PulseMultiplexer_connection_context connection;
static DNS_Migration_PulseSend_send_slot control;
static uint8_t reference[4][ISM_PULSE_MESSAGE_CAPACITY + 2], reference_response[256];
#endif

#define CHECK(x) do { if (!(x)) { \
  fprintf(stderr, "guarded ingress check failed at %s:%d: %s\n", __FILE__, __LINE__, #x); exit(1); \
} } while (0)

static _Alignas(ism_pulse_phase) uint8_t messages[4][ISM_PULSE_MESSAGE_CAPACITY + 2];
static _Alignas(ism_pulse_phase) uint8_t response[256], input[65538];
static uint8_t saved_messages[sizeof messages], saved_input[sizeof input];
static ism_pulse_table initial;
static ism_pulse_send_session *session;
static ism_pulse_send_descriptor descriptor;
static unsigned cases;

static bool same_phase(ism_pulse_phase a, ism_pulse_phase b)
{
  return a.tag == b.tag && a.high == b.high && a.expected == b.expected && a.current == b.current;
}

static ism_pulse_table snapshot(void)
{
  ism_pulse_table out;
  CHECK(ism_pulse_send_snapshot(session, &out) == ISM_PULSE_SEND_ACCEPTED);
  return out;
}

static void same_table(ism_pulse_table a, ism_pulse_table b)
{
  CHECK(a.count == b.count && a.capacity == b.capacity);
  for (unsigned i = 0; i < 4; ++i) {
    CHECK(a.order[i] == b.order[i] && a.slots[i].id == b.slots[i].id);
    CHECK(same_phase(a.slots[i].phase, b.slots[i].phase));
    CHECK(a.slots[i].message == b.slots[i].message);
    CHECK(a.slots[i].message_capacity == b.slots[i].message_capacity);
  }
}

#ifdef ISM_SEND_INGRESS_DIRECT_TEST
static bool generated_phase(ism_pulse_phase a, DNS_QUIC_StreamModel_stream_phase b)
{
  switch (b.tag) {
    case DNS_QUIC_StreamModel_ReadingLength: return a.tag == ISM_PULSE_LENGTH;
    case DNS_QUIC_StreamModel_ReadingLengthHigh:
      return a.tag == ISM_PULSE_LENGTH_HIGH && a.high == b.case_ReadingLengthHigh;
    case DNS_QUIC_StreamModel_ReadingMessage:
      return a.tag == ISM_PULSE_BODY && a.expected == b.case_ReadingMessage.expected &&
        a.current == b.case_ReadingMessage.current;
    case DNS_QUIC_StreamModel_AwaitingFin:
      return a.tag == ISM_PULSE_AWAITING_FIN && a.expected == b.case_AwaitingFin;
    case DNS_QUIC_StreamModel_Processing:
      return a.tag == ISM_PULSE_PROCESSING && a.expected == b.case_Processing;
    default: CHECK(b.tag == DNS_QUIC_StreamModel_Done); return a.tag == ISM_PULSE_DONE;
  }
}
#endif

static void correspondence(void)
{
  for (unsigned i = 0; i < sizeof response; ++i) CHECK(response[i] == 0xa5);
  for (unsigned i = 0; i < 4; ++i) {
    CHECK(messages[i][0] == 0x79 && messages[i][sizeof messages[i] - 1] == 0x79);
  }
#ifdef ISM_SEND_INGRESS_DIRECT_TEST
  ism_pulse_table out = snapshot();
  CHECK(out.count == connection.cc_num && out.capacity == connection.cc_capacity);
  for (unsigned i = 0; i < 4; ++i) {
    CHECK(out.order[i] == (uint32_t)(order[i] - contexts));
    CHECK(out.slots[i].id == contexts[i].sc_id && generated_phase(out.slots[i].phase, contexts[i].sc_phase));
    CHECK(contexts[i].sc_buf == reference[i] + 1);
  }
  CHECK(memcmp(messages, reference, sizeof messages) == 0);
  CHECK(memcmp(response, reference_response, sizeof response) == 0);
#endif
}

static void initialize(void)
{
  memset(messages, 0x79, sizeof messages);
  memset(response, 0xa5, sizeof response);
  memset(input, 0, sizeof input);
  initial = (ism_pulse_table){.count = 4, .capacity = 4};
  for (unsigned i = 0; i < 4; ++i) {
    initial.order[i] = i;
    initial.slots[i] = (ism_pulse_table_slot){.id = i * 4,
      .phase = {.tag = ISM_PULSE_LENGTH}, .message = messages[i] + 1,
      .message_capacity = ISM_PULSE_MESSAGE_CAPACITY};
  }
  initial.slots[1].phase = (ism_pulse_phase){.tag = ISM_PULSE_PROCESSING, .expected = 12};
}

static void begin(void)
{
  CHECK(ism_pulse_send_begin(session, response, sizeof response, 14, 4, 1, &descriptor) == ISM_PULSE_SEND_ACCEPTED);
#ifdef ISM_SEND_INGRESS_DIRECT_TEST
  FStar_Pervasives_Native_option__DNS_Migration_PulseSend_descriptor d =
    DNS_Migration_PulseSend_begin_send(control, &connection, reference_response, 14, 4, true);
  CHECK(d.tag == FStar_Pervasives_Native_Some && d.v.generation == descriptor.notification.generation);
#endif
}

static void start(void)
{
  session = ism_pulse_send_create(&initial, 0);
  CHECK(session != NULL);
#ifdef ISM_SEND_INGRESS_DIRECT_TEST
  memcpy(reference, messages, sizeof reference);
  memcpy(reference_response, response, sizeof reference_response);
  for (unsigned i = 0; i < 4; ++i) {
    contexts[i].sc_id = initial.slots[i].id;
    CHECK(ism_pulse_decode_phase(initial.slots[i].phase, &contexts[i].sc_phase));
    contexts[i].sc_buf = reference[i] + 1;
    order[i] = &contexts[initial.order[i]];
  }
  connection = (DNS_Migration_PulseMultiplexer_connection_context){order, initial.count, initial.capacity};
  control = DNS_Migration_PulseSend_create_slot(0);
  CHECK(control != NULL);
#endif
  begin();
  correspondence();
}

static ism_pulse_phase deliver(uint64_t id, uint32_t len, uint8_t fin, uint32_t expected)
{
  ism_pulse_table before = snapshot();
  unsigned selected = 4;
  for (unsigned i = 0; i < before.count; ++i)
    if (before.slots[before.order[i]].id == id) { selected = before.order[i]; break; }
  memcpy(saved_messages, messages, sizeof messages);
  memcpy(saved_input, input, sizeof input);
  ism_pulse_phase out = {.tag = 99, .expected = 123}, untouched = out;
  CHECK(ism_pulse_send_ingress(session, id, input, sizeof input, len, fin, &out) == expected);
  CHECK(memcmp(input, saved_input, sizeof input) == 0);
#ifdef ISM_SEND_INGRESS_DIRECT_TEST
  if (selected < 4) {
    DNS_Migration_PulseIngress_authenticated_stream_fragment fragment = {id, input, len, fin != 0};
    FStar_Pervasives_Native_option__DNS_QUIC_StreamModel_stream_phase result =
      DNS_Migration_PulseSend_ingress_while_pending(control, &connection, &contexts[selected],
                                                   contexts[selected].sc_buf, fragment);
    CHECK((result.tag == FStar_Pervasives_Native_Some) == (expected == ISM_PULSE_SEND_ACCEPTED));
    if (expected == ISM_PULSE_SEND_ACCEPTED) CHECK(generated_phase(out, result.v));
  }
#endif
  ism_pulse_table after = snapshot();
  if (expected == ISM_PULSE_SEND_ACCEPTED) {
    CHECK(selected < 4 && same_phase(after.slots[selected].phase, out));
    before.slots[selected].phase = out;
    for (unsigned i = 0; i < 4; ++i)
      if (i != selected) CHECK(memcmp(messages[i], saved_messages + i * sizeof messages[i], sizeof messages[i]) == 0);
  } else {
    CHECK(same_phase(out, untouched) && memcmp(messages, saved_messages, sizeof messages) == 0);
  }
  same_table(before, after);
  ism_pulse_send_descriptor view;
  CHECK(ism_pulse_send_inspect(session, &view) == ISM_PULSE_SEND_ACCEPTED);
  CHECK(view.notification.stream_id == descriptor.notification.stream_id &&
        view.notification.generation == descriptor.notification.generation && view.data == descriptor.data &&
        view.length == descriptor.length && view.fin == descriptor.fin && view.physical_slot == descriptor.physical_slot);
  correspondence();
  ++cases;
  return out;
}

static void table_apply(uint32_t operation, uint64_t id, uint32_t expected)
{
  CHECK(ism_pulse_send_table_apply(session, operation, id) == expected);
#ifdef ISM_SEND_INGRESS_DIRECT_TEST
  uint32_t result = operation == ISM_PULSE_TABLE_CLOSE ?
    DNS_Migration_PulseSend_close_other(control, &connection, id) :
    DNS_Migration_PulseSend_allocate_while_pending(control, &connection, id);
  CHECK(result == expected);
#endif
  correspondence();
}

static void finish(unsigned outcome)
{
  ism_pulse_table before = snapshot();
  memcpy(saved_messages, messages, sizeof messages);
  CHECK(ism_pulse_send_finish(session,
    (ism_pulse_send_notification){4, descriptor.notification.generation - 1}, outcome) == ISM_PULSE_SEND_REJECTED);
  same_table(before, snapshot());
  CHECK(ism_pulse_send_finish(session, descriptor.notification, outcome) == ISM_PULSE_SEND_ACCEPTED);
  ism_pulse_table after = snapshot();
  CHECK(after.count + 1 == before.count);
  for (unsigned i = 0; i < 4; ++i) CHECK(same_phase(before.slots[i].phase, after.slots[i].phase));
  CHECK(ism_pulse_send_finish(session, descriptor.notification, outcome) == ISM_PULSE_SEND_REJECTED);
  CHECK(memcmp(messages, saved_messages, sizeof messages) == 0);
#ifdef ISM_SEND_INGRESS_DIRECT_TEST
  DNS_Migration_PulseSend_notification n = {4, descriptor.notification.generation};
  CHECK(DNS_Migration_PulseSend_finish_send(control, &connection, n, outcome));
  CHECK(!DNS_Migration_PulseSend_reject_idle_notification(control, n, outcome));
#endif
  correspondence();
}

static void stop(void)
{
  CHECK(ism_pulse_send_destroy(session) == ISM_PULSE_SEND_ACCEPTED);
#ifdef ISM_SEND_INGRESS_DIRECT_TEST
  DNS_Migration_PulseSend_destroy_slot(control);
#endif
}

static void scenarios(void)
{
  const uint8_t query[14] = {0, 12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xa5};
  for (unsigned outcome = 0; outcome < 2; ++outcome)
    for (unsigned split = 0; split <= sizeof query; ++split) {
      initialize(); start();
      memcpy(input, query, sizeof query);
      (void)deliver(4, 14, 1, ISM_PULSE_SEND_REJECTED);
      (void)deliver(99, 14, 1, ISM_PULSE_SEND_REJECTED);
      (void)deliver(0, split, 0, ISM_PULSE_SEND_ACCEPTED);
      memcpy(input, query + split, sizeof query - split);
      ism_pulse_phase p = deliver(0, sizeof query - split, 1, ISM_PULSE_SEND_ACCEPTED);
      CHECK(p.tag == ISM_PULSE_PROCESSING && p.expected == 12);
      CHECK(memcmp(messages[0] + 1, query + 2, 12) == 0);
      for (unsigned i = 13; i <= ISM_PULSE_MESSAGE_CAPACITY; ++i) CHECK(messages[0][i] == 0x79);
      CHECK(deliver(0, 0, 1, ISM_PULSE_SEND_ACCEPTED).tag == ISM_PULSE_PROCESSING);
      finish(outcome); stop();
    }
  initialize(); start();
  memcpy(input, query, sizeof query);
  CHECK(deliver(0, 14, 0, ISM_PULSE_SEND_ACCEPTED).tag == ISM_PULSE_AWAITING_FIN);
  CHECK(deliver(0, 0, 1, ISM_PULSE_SEND_ACCEPTED).tag == ISM_PULSE_PROCESSING);
  finish(0); stop();
  for (unsigned length = 0; length < 12; ++length) {
    initialize(); start();
    memset(input, 0x65, sizeof input); input[0] = 0; input[1] = length;
    CHECK(deliver(0, length + 2, 1, ISM_PULSE_SEND_ACCEPTED).tag == ISM_PULSE_DONE);
    for (unsigned i = 0; i < length; ++i) CHECK(messages[0][i + 1] == 0x65);
    for (unsigned i = length + 1; i <= ISM_PULSE_MESSAGE_CAPACITY; ++i) CHECK(messages[0][i] == 0x79);
    finish(length % 2); stop();
  }
  for (unsigned outcome = 0; outcome < 2; ++outcome) {
    initialize(); initial.slots[0].id = 99; initial.slots[2].id = 4; start();
    table_apply(ISM_PULSE_TABLE_CLOSE, 99, 1);
    table_apply(ISM_PULSE_TABLE_CLOSE, 12, 1);
    CHECK(snapshot().order[0] == 2);
    (void)deliver(4, 0, 1, ISM_PULSE_SEND_REJECTED);
    table_apply(ISM_PULSE_TABLE_ALLOCATE, 12, 2);
    memcpy(input, query, sizeof query);
    CHECK(deliver(12, 14, 1, ISM_PULSE_SEND_ACCEPTED).tag == ISM_PULSE_PROCESSING);
    finish(outcome);
    CHECK(snapshot().slots[3].phase.tag == ISM_PULSE_PROCESSING);
    ism_pulse_send_notification old = descriptor.notification;
    begin();
    CHECK(descriptor.physical_slot == 2 && descriptor.notification.generation == old.generation + 1);
    CHECK(ism_pulse_send_finish(session, old, outcome) == ISM_PULSE_SEND_REJECTED);
    (void)deliver(12, 0, 1, ISM_PULSE_SEND_ACCEPTED);
    finish(outcome); stop();
  }
  initialize(); initial.slots[2].id = 0; initial.order[0] = 2; initial.order[2] = 0; start();
  memcpy(input, query, sizeof query);
  CHECK(deliver(0, 14, 1, ISM_PULSE_SEND_ACCEPTED).tag == ISM_PULSE_PROCESSING);
  CHECK(snapshot().slots[0].phase.tag == ISM_PULSE_LENGTH);
  finish(0); stop();
}

static void matrix(void)
{
  const ism_pulse_phase states[] = {
    {.tag = ISM_PULSE_LENGTH}, {.tag = ISM_PULSE_LENGTH_HIGH},
    {.tag = ISM_PULSE_LENGTH_HIGH, .high = 255},
    {.tag = ISM_PULSE_BODY, .expected = 12},
    {.tag = ISM_PULSE_BODY, .expected = 12, .current = 5},
    {.tag = ISM_PULSE_BODY, .expected = 12, .current = 12},
    {.tag = ISM_PULSE_BODY, .expected = 12, .current = 13},
    {.tag = ISM_PULSE_BODY, .expected = 11},
    {.tag = ISM_PULSE_BODY, .expected = 65535, .current = 65534},
    {.tag = ISM_PULSE_BODY, .expected = 65535, .current = UINT32_MAX},
    {.tag = ISM_PULSE_AWAITING_FIN, .expected = 12},
    {.tag = ISM_PULSE_AWAITING_FIN}, {.tag = ISM_PULSE_AWAITING_FIN, .expected = 65535},
    {.tag = ISM_PULSE_PROCESSING, .expected = 12}, {.tag = ISM_PULSE_PROCESSING},
    {.tag = ISM_PULSE_DONE}
  };
  const uint32_t lengths[] = {0, 1, 2, 5, 12, 14, 15, 65535, 65537, 65538};
  const uint8_t prefixes[][2] = {{0, 0}, {0, 11}, {0, 12}, {255, 255}};
  for (unsigned s = 0; s < sizeof states / sizeof states[0]; ++s)
    for (unsigned n = 0; n < sizeof lengths / sizeof lengths[0]; ++n)
      for (unsigned p = 0; p < sizeof prefixes / sizeof prefixes[0]; ++p)
        for (unsigned fin = 0; fin < 2; ++fin) {
          initialize(); initial.slots[0].phase = states[s];
          messages[0][1] = messages[0][2] = 0;
          input[0] = prefixes[p][0]; input[1] = prefixes[p][1];
          start();
          ism_pulse_phase result = deliver(0, lengths[n], fin, ISM_PULSE_SEND_ACCEPTED);
          if (states[s].tag == ISM_PULSE_BODY && states[s].expected == 12 &&
              states[s].current == 12 && lengths[n] == 0 && fin)
            CHECK(result.tag == ISM_PULSE_PROCESSING);
          finish(fin); stop();
        }
}

static void invalid(uint8_t *data, size_t capacity, uint32_t len, uint8_t fin, ism_pulse_phase *out)
{
  ism_pulse_table before = snapshot();
  memcpy(saved_messages, messages, sizeof messages);
  memcpy(saved_input, input, sizeof input);
  CHECK(ism_pulse_send_ingress(session, 0, data, capacity, len, fin, out) == ISM_PULSE_SEND_INVALID);
  same_table(before, snapshot());
  CHECK(memcmp(messages, saved_messages, sizeof messages) == 0 && memcmp(input, saved_input, sizeof input) == 0);
  correspondence();
  ++cases;
}

static void invalid_descriptors(void)
{
  initialize(); start();
  ism_pulse_phase out = {.tag = 99}, untouched = out;
  CHECK(ism_pulse_send_check_input(session, input, sizeof input) == ISM_PULSE_SEND_ACCEPTED);
  CHECK(ism_pulse_send_check_input(NULL, input, sizeof input) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_check_input(session, (uint8_t *)session, 1) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_check_input(session, response + 128, 1) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_check_input(session, messages[0], 2) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_check_input(session, input, SIZE_MAX) == ISM_PULSE_SEND_INVALID);
  invalid(NULL, 1, 1, 0, &out);
  invalid(input, 0, 1, 0, &out);
  invalid(input, SIZE_MAX, 1, 0, &out);
  invalid((uint8_t *)(UINTPTR_MAX - 1), 4, 1, 0, &out);
  invalid(input, sizeof input, 1, 2, &out);
  invalid(input, sizeof input, 1, 0, NULL);
  invalid(input, sizeof input, 1, 0, (ism_pulse_phase *)(input + 1));
  invalid(input, sizeof input, 1, 0, (ism_pulse_phase *)(UINTPTR_MAX - 3));
  invalid(input, sizeof input, 1, 0, (ism_pulse_phase *)input);
  invalid(input, sizeof input, 1, 0, (ism_pulse_phase *)(input + sizeof input - 16));
  invalid((uint8_t *)&out, sizeof out, 1, 0, &out);
  invalid(response + 128, 1, 1, 0, &out);
  invalid(messages[0], 2, 1, 0, &out);
  invalid(input, sizeof input, 1, 0, (ism_pulse_phase *)(response + 128));
  invalid((uint8_t *)session, 1, 1, 0, &out);
  invalid(input, sizeof input, 1, 0, (ism_pulse_phase *)session);
  for (unsigned i = 0; i < 4; ++i) {
    invalid(messages[i] + 100, 1, 1, 0, &out);
    uintptr_t aligned = ((uintptr_t)(messages[i] + 100) + _Alignof(ism_pulse_phase) - 1) &
      ~(uintptr_t)(_Alignof(ism_pulse_phase) - 1);
    invalid(input, sizeof input, 1, 0, (ism_pulse_phase *)aligned);
  }
  CHECK(same_phase(out, untouched));
  CHECK(ism_pulse_send_ingress(NULL, 0, input, sizeof input, 1, 0, &out) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_ingress(session, 4, NULL, SIZE_MAX, 0, 0, &out) == ISM_PULSE_SEND_REJECTED);
  CHECK(same_phase(out, untouched));
  CHECK(ism_pulse_send_ingress(session, 0, response, SIZE_MAX, 0, 0, &out) == ISM_PULSE_SEND_ACCEPTED);
  CHECK(out.tag == ISM_PULSE_LENGTH);
  correspondence();
  finish(0);
  CHECK(ism_pulse_send_check_input(session, input, sizeof input) == ISM_PULSE_SEND_REJECTED);
  CHECK(ism_pulse_send_ingress(session, 0, input, sizeof input, 1, 0, &out) == ISM_PULSE_SEND_REJECTED);
  stop();
}

int main(void)
{
  CHECK(ism_pulse_send_abi_version() == 3);
  scenarios(); matrix(); invalid_descriptors();
  printf("Pulse guarded ingress: %u fragment and descriptor checks passed\n", cases);
  return 0;
}
