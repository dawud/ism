#include "ism_pulse_ingress.h"

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(ISM_INGRESS_DIRECT_TEST)
#include "DNS_Migration_PulseIngress.h"
#define O(name) DNS_QUIC_StreamModel_##name
typedef DNS_Migration_PulseStream_stream_context oracle_context;
typedef DNS_Migration_PulseIngress_authenticated_stream_fragment oracle_fragment;
#define oracle_call DNS_Migration_PulseIngress_handle_authenticated_stream_fragment
#elif defined(ISM_INGRESS_LEGACY_TEST)
/* This test includes the stable bundle to call its private combined wrapper.
   No candidate generated header enters the stable translation unit. */
#include "DNS_ShellBoundary.c"
#define O(name) DNS_QUIC_StreamMapping_##name
typedef DNS_QUIC_StreamMapping_stream_context oracle_context;
typedef authenticated_stream_fragment oracle_fragment;
#define oracle_call handle_authenticated_stream_fragment
#endif

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "Pulse ingress checks failed at line %d.\n", __LINE__); exit(1); } } while (0)
#define CAP ISM_PULSE_MESSAGE_CAPACITY

static uint8_t storage[CAP + 2U], reference[CAP + 2U], saved_storage[CAP + 2U];
static uint8_t input[CAP + 3U], saved_input[CAP + 3U];
static unsigned cases;

#if defined(ISM_INGRESS_DIRECT_TEST) || defined(ISM_INGRESS_LEGACY_TEST)
static bool equal_result(ism_pulse_result a, ism_pulse_result b)
{
  return a.code == b.code && a.phase.tag == b.phase.tag && a.phase.high == b.phase.high &&
    a.phase.expected == b.phase.expected && a.phase.current == b.phase.current;
}

static ism_pulse_result oracle_encode(O(stream_phase) p)
{
  ism_pulse_result r = { .phase = { .tag = ISM_PULSE_DONE }, .code = 3U };
  switch (p.tag) {
    case O(ReadingLength): r.phase.tag = ISM_PULSE_LENGTH; r.code = 0U; break;
    case O(ReadingLengthHigh):
      r.phase.tag = ISM_PULSE_LENGTH_HIGH; r.phase.high = p.case_ReadingLengthHigh; r.code = 0U; break;
    case O(ReadingMessage):
      r.phase.tag = ISM_PULSE_BODY; r.code = 1U;
#if defined(ISM_INGRESS_DIRECT_TEST)
      r.phase.expected = p.case_ReadingMessage.expected;
      r.phase.current = p.case_ReadingMessage.current;
#else
      r.phase.expected = p.case_ReadingMessage.fst;
      r.phase.current = p.case_ReadingMessage.snd;
#endif
      break;
    case O(AwaitingFin):
      r.phase.tag = ISM_PULSE_AWAITING_FIN; r.phase.expected = p.case_AwaitingFin; r.code = 4U; break;
    case O(Processing):
      r.phase.tag = ISM_PULSE_PROCESSING; r.phase.expected = p.case_Processing; r.code = 2U; break;
    default: CHECK(p.tag == O(Done)); break;
  }
  return r;
}

static ism_pulse_result oracle(ism_pulse_phase p, uint32_t len, uint8_t fin)
{
  O(stream_phase) decoded = { .tag = O(Done) };
  switch (p.tag) {
    case ISM_PULSE_LENGTH: decoded.tag = O(ReadingLength); break;
    case ISM_PULSE_LENGTH_HIGH:
      decoded.tag = O(ReadingLengthHigh); decoded.case_ReadingLengthHigh = p.high; break;
    case ISM_PULSE_BODY:
      decoded.tag = O(ReadingMessage);
#if defined(ISM_INGRESS_DIRECT_TEST)
      decoded.case_ReadingMessage.expected = p.expected;
      decoded.case_ReadingMessage.current = p.current;
#else
      decoded.case_ReadingMessage.fst = p.expected;
      decoded.case_ReadingMessage.snd = p.current;
#endif
      break;
    case ISM_PULSE_AWAITING_FIN: decoded.tag = O(AwaitingFin); decoded.case_AwaitingFin = p.expected; break;
    case ISM_PULSE_PROCESSING: decoded.tag = O(Processing); decoded.case_Processing = p.expected; break;
    default: CHECK(p.tag == ISM_PULSE_DONE); break;
  }
  oracle_context context = { .sc_id = UINT64_MAX, .sc_phase = decoded, .sc_buf = reference + 1 };
  oracle_fragment fragment = {
    .msif_stream_id = UINT64_MAX, .msif_data = input, .msif_len = len, .msif_fin = fin != 0U
  };
  ism_pulse_result result = oracle_encode(oracle_call(&context, fragment));
  CHECK(context.sc_id == UINT64_MAX && context.sc_buf == reference + 1);
  CHECK(equal_result(result, oracle_encode(context.sc_phase)));
#if defined(ISM_INGRESS_LEGACY_TEST)
  CHECK(result.code == DNS_ShellBoundary_shell_phase_code(context.sc_phase));
  CHECK(ism_pulse_ingress_phase_code(p) == DNS_ShellBoundary_shell_phase_code(decoded));
#endif
  return result;
}
#endif

/* The oracle receives only descriptors that satisfy its storage requirements. */
static ism_pulse_result run(ism_pulse_phase phase, uint32_t len, uint8_t fin)
{
  memcpy(saved_input, input, sizeof input);
  memcpy(reference, storage, sizeof storage);
  ism_pulse_result result = ism_pulse_ingress_fragment(phase, UINT64_MAX, UINT64_MAX,
    storage + 1, CAP, input, sizeof input, len, fin);
  CHECK(memcmp(input, saved_input, sizeof input) == 0);
  CHECK(storage[0] == reference[0] && storage[CAP + 1U] == reference[CAP + 1U]);
  CHECK(ism_pulse_ingress_phase_code(result.phase) == result.code);
  CHECK(ism_pulse_ingress_reject_empty_fin(phase) ==
        (phase.tag == ISM_PULSE_BODY && phase.current == phase.expected));
#if defined(ISM_INGRESS_DIRECT_TEST) || defined(ISM_INGRESS_LEGACY_TEST)
  CHECK(equal_result(result, oracle(phase, len, fin)));
  CHECK(memcmp(reference, storage, sizeof storage) == 0);
  CHECK(memcmp(input, saved_input, sizeof input) == 0);
#endif
  ++cases;
  return result;
}

static void scenarios(void)
{
  ism_pulse_phase initial = { .tag = ISM_PULSE_LENGTH };
  uint8_t query[14] = {0, 12, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xa5};
  for (uint32_t split = 0; split <= sizeof query; ++split) {
    memset(storage, 0xff, sizeof storage);
    memcpy(input, query, sizeof query);
    ism_pulse_result a = run(initial, split, 0);
    memcpy(input, query + split, sizeof query - split);
    ism_pulse_result b = run(a.phase, sizeof query - split, 1);
    CHECK(b.code == 2U && b.phase.tag == ISM_PULSE_PROCESSING && b.phase.expected == 12U);
    CHECK(memcmp(storage + 1, query + 2, 12) == 0 && storage[13] == 0xff);
    CHECK(run(b.phase, 0, 1).code == 2U);
  }
  for (uint32_t cut = 0; cut < sizeof query; ++cut) {
    memset(storage, 0, sizeof storage);
    memcpy(input, query, sizeof query);
    CHECK(run(initial, cut, 1).code == 3U);
  }
  for (unsigned id = 0; id < 2; ++id) {
    memset(storage, 0, sizeof storage);
    memcpy(input, query, sizeof query);
    input[2U + id] = 1;
    CHECK(run(initial, 14, 1).code == 3U && storage[1U + id] == 1);
  }
  memset(storage, 0xff, sizeof storage);
  memcpy(input, query, sizeof query);
  ism_pulse_result awaiting = run(initial, 14, 0);
  CHECK(awaiting.code == 4U && run(awaiting.phase, 0, 1).code == 2U);
  for (uint8_t length = 0; length < 12; ++length) {
    memset(storage, 0xff, sizeof storage);
    memset(input, 0x65, sizeof input);
    input[0] = 0; input[1] = length;
    CHECK(run(initial, length + 2U, 1).code == 3U);
    for (unsigned i = 0; i < length; ++i) CHECK(storage[1U + i] == 0x65);
    CHECK(storage[1U + length] == 0xff);
  }
  memset(storage, 0xff, sizeof storage);
  memcpy(input, query, sizeof query);
  input[14] = 0x69;
  CHECK(run(initial, 15, 1).code == 3U);
  CHECK(memcmp(storage + 1, query + 2, 12) == 0 && storage[13] == 0xff);
  uint32_t splits[] = {0, 1, 2, 32768, 65536, 65537};
  static uint8_t maximum[65537];
  maximum[0] = maximum[1] = 255;
  maximum[65536] = 0xa5;
  for (size_t i = 0; i < sizeof splits / sizeof splits[0]; ++i) {
    memset(storage, 0x79, sizeof storage);
    memcpy(input, maximum, sizeof maximum);
    ism_pulse_result a = run(initial, splits[i], 0);
    memcpy(input, maximum + splits[i], sizeof maximum - splits[i]);
    ism_pulse_result b = run(a.phase, sizeof maximum - splits[i], 1);
    CHECK(b.code == 2U && b.phase.expected == CAP);
    CHECK(memcmp(storage + 1, maximum + 2, CAP) == 0);
  }
}

static void matrix(void)
{
  ism_pulse_phase states[] = {
    {.tag = ISM_PULSE_LENGTH}, {.tag = ISM_PULSE_LENGTH_HIGH},
    {.tag = ISM_PULSE_LENGTH_HIGH, .high = 255},
    {.tag = ISM_PULSE_BODY, .expected = 12},
    {.tag = ISM_PULSE_BODY, .expected = 12, .current = 5},
    {.tag = ISM_PULSE_BODY, .expected = 12, .current = 11},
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
  uint32_t lengths[] = {0, 1, 2, 5, 7, 12, 13, 14, 15, 65535, 65537, 65538};
  uint8_t prefixes[][2] = {{0, 0}, {0, 11}, {0, 12}, {0, 255}, {255, 255}};
  for (size_t s = 0; s < sizeof states / sizeof states[0]; ++s)
    for (size_t p = 0; p < sizeof prefixes / sizeof prefixes[0]; ++p)
      for (size_t n = 0; n < sizeof lengths / sizeof lengths[0]; ++n)
        for (uint8_t fin = 0; fin < 2; ++fin)
          for (unsigned id = 0; id < 3; ++id) {
            memset(storage, 0, sizeof storage);
            memset(input, 0xa5, sizeof input);
            if (id != 0) storage[id] = 1;
            input[0] = prefixes[p][0]; input[1] = prefixes[p][1];
            input[2] = id == 1; input[3] = id == 2;
            (void)run(states[s], lengths[n], fin);
          }
}

static void rejected_descriptors(void)
{
  ism_pulse_phase initial = { .tag = ISM_PULSE_LENGTH };
  memset(storage, 0x71, sizeof storage);
  memset(input, 0x53, sizeof input);
  memcpy(saved_storage, storage, sizeof storage);
  memcpy(saved_input, input, sizeof input);
  /* Invalid descriptors must return before any byte access. */
#define REJECT(p, sid, msg, mc, in, ic, len, fin) do { \
  ism_pulse_result r = ism_pulse_ingress_fragment(p, 7, sid, msg, mc, in, ic, len, fin); \
  CHECK(r.code == 3U && r.phase.tag == ISM_PULSE_DONE && r.phase.high == 0U && \
        r.phase.expected == 0U && r.phase.current == 0U); \
  CHECK(memcmp(storage, saved_storage, sizeof storage) == 0); \
  CHECK(memcmp(input, saved_input, sizeof input) == 0); \
} while (0)
  for (unsigned fin = 0; fin < 2; ++fin) {
    REJECT(initial, 8, storage + 1, CAP, input, sizeof input, 14, fin);
    REJECT(initial, 7, storage + 1, CAP - 1, input, sizeof input, 14, fin);
    REJECT(initial, 7, NULL, CAP, input, sizeof input, 14, fin);
    REJECT(initial, 7, storage + 1, CAP, NULL, 14, 14, fin);
    REJECT(initial, 7, storage + 1, CAP, input, 13, 14, fin);
    REJECT(initial, 7, storage + 1, CAP, input, sizeof input, UINT32_MAX, fin);
    REJECT(initial, 7, storage + 1, CAP, storage + 1, 14, 14, fin);
    REJECT(initial, 7, storage + 1, CAP, storage + 2, 14, 14, fin);
    REJECT(initial, 7, storage + 1, CAP, storage, 2, 1, fin);
    REJECT(initial, 7, storage + 1, CAP, storage + CAP, 2, 1, fin);
    REJECT(initial, 7, storage + 1, SIZE_MAX, input, sizeof input, 14, fin);
    REJECT(initial, 7, storage + 1, CAP, input, SIZE_MAX, 14, fin);
    REJECT(initial, 7, (uint8_t *)(uintptr_t)(UINTPTR_MAX - 1U), CAP, input, sizeof input, 14, fin);
    REJECT(initial, 7, storage + 1, CAP, (uint8_t *)(uintptr_t)(UINTPTR_MAX - 1U), 14, 14, fin);
    ism_pulse_phase invalid = { .tag = 99 };
    CHECK(ism_pulse_ingress_phase_code(invalid) == 3 && ism_pulse_ingress_reject_empty_fin(invalid));
    REJECT(invalid, 7, storage + 1, CAP, input, sizeof input, 14, fin);
    for (uint8_t tag = ISM_PULSE_BODY; tag <= ISM_PULSE_PROCESSING; ++tag) {
      invalid = (ism_pulse_phase){ .tag = tag, .expected = 65536 };
      CHECK(ism_pulse_ingress_phase_code(invalid) == 3 && ism_pulse_ingress_reject_empty_fin(invalid));
      REJECT(invalid, 7, storage + 1, CAP, input, sizeof input, 14, fin);
    }
  }
  REJECT(initial, 7, storage + 1, CAP, input, sizeof input, 14, 2);
  REJECT(initial, 7, storage + 1, CAP, input, sizeof input, 14, 255);
  REJECT(initial, 8, storage + 1, CAP, NULL, 0, 0, 1);
  REJECT(initial, 7, storage + 1, 2, NULL, 0, 0, 1);
#undef REJECT
  CHECK(ism_pulse_ingress_fragment(initial, 7, 7, storage + 1, CAP, NULL, 0, 0, 0).phase.tag == ISM_PULSE_LENGTH);
  CHECK(ism_pulse_ingress_fragment(initial, 7, 7, storage + 1, CAP, storage + 1, SIZE_MAX, 0, 0).phase.tag == ISM_PULSE_LENGTH);
  CHECK(memcmp(storage, saved_storage, sizeof storage) == 0);
  memset(storage, 0, sizeof storage);
  CHECK(ism_pulse_ingress_fragment((ism_pulse_phase){.tag = ISM_PULSE_AWAITING_FIN, .expected = 12},
    7, 7, storage + 1, CAP, NULL, 0, 0, 1).code == 2U);
  static uint8_t adjacent[CAP + 16U];
  memset(adjacent, 0xff, sizeof adjacent);
  uint8_t *message = adjacent + 1, *query = message + CAP;
  memset(query, 0, 14); query[1] = 12;
  CHECK(ism_pulse_ingress_fragment(initial, 0, 0, message, CAP, query, 14, 14, 1).code == 2U);
  CHECK(adjacent[0] == 0xff && adjacent[sizeof adjacent - 1U] == 0xff);
  CHECK(memcmp(message, query + 2, 12) == 0 && query[1] == 12);
}

int main(void)
{
  CHECK(ISM_PULSE_INGRESS_ABI_VERSION == 2U && ism_pulse_ingress_abi_version() == ISM_PULSE_INGRESS_ABI_VERSION);
  scenarios();
  matrix();
  rejected_descriptors();
  printf("Pulse ingress checks passed: %u cases.\n", cases);
  return 0;
}
