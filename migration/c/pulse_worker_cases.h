#ifndef ISM_PULSE_WORKER_CASES_H
#define ISM_PULSE_WORKER_CASES_H

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Worker smoke failure at line %d: %s\n", __LINE__, #x); exit(1); } } while (0)
#define WORKER_STORAGE 304U

typedef void (*worker_case)(uint8_t *, uint32_t, uint32_t);

static uint32_t question(uint8_t *request, uint32_t name_length)
{
  memset(request, 0, WORKER_STORAGE);
  request[2] = 0x79U;
  request[3] = 0xffU;
  request[5] = 1U;
  uint32_t remaining = name_length - 1, pos = 12;
  while (remaining != 0) {
    uint32_t step = remaining > 64 ? 64 : remaining;
    if (remaining - step == 1) --step;
    CHECK(step >= 2);
    request[pos] = (uint8_t)(step - 1);
    memset(request + pos + 1, 'a', step - 1);
    pos += step;
    remaining -= step;
  }
  request[pos + 2] = 1U;
  request[pos + 4] = 1U;
  return name_length + 16;
}

static uint32_t eligible_name(const uint8_t *request, uint32_t length)
{
  if (length < 17 || length > 271 || request[0] || request[1] ||
      request[4] || request[5] != 1) return 0;
  for (unsigned i = 6; i < 12; ++i) if (request[i]) return 0;
  uint32_t pos = 12;
  while (pos < length) {
    uint32_t label = request[pos++];
    if (label == 0) return pos - 12 <= 255 && pos + 4 == length ? pos - 12 : 0;
    if (label > 63 || label > length - pos) return 0;
    pos += label;
  }
  return 0;
}

static uint32_t expected_response(const uint8_t *request, uint32_t length,
  uint32_t capacity, int accepted, uint8_t *expected)
{
  if (length < 12 || request[0] || request[1]) return 0;
  uint32_t result = accepted ? length : 12;
  if (capacity < result) return 0;
  memset(expected, 0, 12);
  expected[2] = accepted ? (uint8_t)(0x80U | (request[2] & 0x79U)) : 0x81U;
  expected[3] = accepted ? (uint8_t)(request[3] & 0x10U) : 1U;
  if (accepted) {
    expected[5] = 1;
    memcpy(expected + 12, request + 12, length - 12);
  }
  return result;
}

static void capacities(worker_case run, uint8_t *request, uint32_t length)
{
  uint32_t values[] = {0, 11, 12, 16, length ? length - 1 : 0, length, WORKER_STORAGE};
  for (unsigned i = 0; i < sizeof values / sizeof values[0]; ++i)
    run(request, length, values[i]);
}

static inline uint32_t expected_header(const uint8_t *request, uint32_t length,
  uint32_t capacity, int formerr, uint8_t *expected)
{
  if (length < 12 || capacity < 12) return 0;
  memset(expected, 0, 12);
  expected[0] = request[0];
  expected[1] = request[1];
  expected[2] = formerr ? 0x81U : (uint8_t)(0x80U | (request[2] & 0x79U));
  expected[3] = formerr ? 1U : (uint8_t)(request[3] & 0x10U);
  return 12;
}

static void corpus(worker_case run)
{
  uint8_t request[WORKER_STORAGE];
  for (uint32_t n = 1; n <= 255; ++n) {
    if (n == 2) continue;
    uint32_t length = question(request, n);
    capacities(run, request, length);
    for (unsigned b = 0; b < 12; ++b) {
      request[b] ^= 0xffU;
      capacities(run, request, length);
      request[b] ^= 0xffU;
    }
  }
  for (uint32_t length = 0; length <= WORKER_STORAGE; ++length) {
    question(request, 3);
    capacities(run, request, length);
    request[12] = 0xc0U;
    capacities(run, request, length);
    request[12] = 64U;
    capacities(run, request, length);
  }
  question(request, 255);
  request[266] = 1U;
  capacities(run, request, 272);
  for (unsigned hi = 0; hi <= 255; ++hi) {
    question(request, 1);
    request[2] = (uint8_t)hi;
    request[3] = (uint8_t)(255 - hi);
    request[13] = (uint8_t)hi;
    request[15] = (uint8_t)(255 - hi);
    capacities(run, request, 17);
  }
  for (unsigned id = 0; id <= 255; ++id) {
    question(request, 1);
    request[0] = (uint8_t)id;
    request[1] = (uint8_t)(255 - id);
    capacities(run, request, 12);
  }
}

#endif
