#include "ism_pulse_stream.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define COUNT(a) (sizeof(a) / sizeof((a)[0]))

static uint8_t message[ISM_PULSE_MESSAGE_CAPACITY], input[65538], saved[65538];

static void emit(ism_pulse_phase initial, uint32_t len, uint8_t hi, uint8_t lo,
                 ism_pulse_result result)
{
  const uint32_t header[] = {
    initial.tag, initial.high, initial.expected, initial.current, len, hi, lo,
    result.phase.tag, result.phase.high, result.phase.expected, result.phase.current, result.code
  };
  if (fwrite(header, sizeof(header), 1, stdout) != 1 ||
      fwrite(message, sizeof(message), 1, stdout) != 1) exit(EXIT_FAILURE);
}

int main(void)
{
  const ism_pulse_phase states[] = {
    {.tag = ISM_PULSE_LENGTH},
    {.tag = ISM_PULSE_LENGTH_HIGH},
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
    {.tag = ISM_PULSE_AWAITING_FIN},
    {.tag = ISM_PULSE_AWAITING_FIN, .expected = 65535},
    {.tag = ISM_PULSE_PROCESSING, .expected = 12},
    {.tag = ISM_PULSE_PROCESSING},
    {.tag = ISM_PULSE_DONE}
  };
  const uint32_t lengths[] = {0, 1, 2, 5, 7, 12, 13, 14, 15, 65535, 65537, 65538};
  const uint8_t prefixes[][2] = {{0, 0}, {0, 11}, {0, 12}, {0, 255}, {255, 255}};
  if (ism_pulse_stream_abi_version() != ISM_PULSE_STREAM_ABI_VERSION) return EXIT_FAILURE;
  for (size_t i = 0; i < sizeof(input); ++i) input[i] = (uint8_t)(i % 251);
  for (size_t s = 0; s < COUNT(states); ++s) {
    for (size_t p = 0; p < COUNT(prefixes); ++p) {
      memcpy(input, prefixes[p], 2);
      memcpy(saved, input, sizeof(input));
      for (size_t n = 0; n < COUNT(lengths); ++n) {
        memset(message, 0x79, sizeof(message));
        ism_pulse_result result = ism_pulse_stream_data(
          states[s], 7, message, sizeof(message), input, sizeof(input), lengths[n]);
        if (memcmp(input, saved, sizeof(input)) != 0) return EXIT_FAILURE;
        emit(states[s], lengths[n], input[0], input[1], result);
      }
    }
    for (unsigned id = 0; id < 3; ++id) {
      memset(message, 0, sizeof(message));
      if (id) message[id - 1] = 1;
      uint8_t hi = message[0], lo = message[1];
      ism_pulse_result result = ism_pulse_stream_fin(states[s], 7, message, sizeof(message));
      emit(states[s], UINT32_MAX, hi, lo, result);
    }
  }
  return fflush(stdout) == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
