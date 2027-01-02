#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "DNSProtocol.h"
#include "DNSProtocolWrapper.h"

static void header_error(EVERPARSE_STRING type, EVERPARSE_STRING field, EVERPARSE_STRING reason,
                         uint64_t code, uint8_t *context, uint8_t *input, uint64_t start)
{
  EverParseDefaultErrorHandler(type, field, reason, code, (EVERPARSE_ERROR_FRAME *)context, input, start);
}

static bool check_header_prefix(void)
{
  const uint8_t original[] = {
    0xa5U, 0x5aU, 0x77U,
    0x12U, 0x34U, 0xffU, 0xffU, 0x00U, 0x01U,
    0x00U, 0x02U, 0x00U, 0x03U, 0x80U, 0x04U,
    0xdeU, 0xadU
  };
  uint8_t bytes[sizeof original];
  memcpy(bytes, original, sizeof bytes);
  for (uint32_t start = 0; start <= 3; ++start) {
    for (uint32_t end = start; end <= sizeof bytes; ++end) {
      uint32_t available = end - start;
      uint64_t expected = available < 12
        ? EverParseSetValidatorErrorPos(EVERPARSE_VALIDATOR_ERROR_NOT_ENOUGH_DATA, start)
        : start + 12U;
      EVERPARSE_ERROR_FRAME frame = {0};
      uint64_t result = DnsprotocolValidateDnsHeader((uint8_t *)&frame, header_error, bytes, end, start);
      if (result != expected || memcmp(bytes, original, sizeof bytes) != 0) return false;
      if ((DnsprotocolCheckDnsHeader(bytes + start, available) != 0) != (available >= 12) ||
          memcmp(bytes, original, sizeof bytes) != 0) return false;
    }
  }
  return true;
}

bool ism_smoke_everparse_header(void)
{
  uint8_t header[12] = {0};
  uint8_t valid_single_answer[] = {
    0x12U, 0x34U,
    0x81U, 0x80U,
    0x00U, 0x01U,
    0x00U, 0x01U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U,
    0x00U, 0x01U,
    0x00U, 0x01U,
    0x00U,
    0x00U, 0x01U,
    0x00U, 0x01U,
    0x00U, 0x00U, 0x00U, 0x3cU,
    0x00U, 0x04U,
    0x01U, 0x02U, 0x03U, 0x04U
  };
  uint8_t answer_without_question[] = {
    0x12U, 0x34U,
    0x81U, 0x80U,
    0x00U, 0x00U,
    0x00U, 0x01U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U,
    0x00U, 0x01U,
    0x00U, 0x01U,
    0x00U, 0x00U, 0x00U, 0x3cU,
    0x00U, 0x04U,
    0x01U, 0x02U, 0x03U, 0x04U
  };
  uint8_t two_questions[] = {
    0x12U, 0x38U,
    0x01U, 0x00U,
    0x00U, 0x02U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U, 0x00U,
    0x00U,
    0x00U, 0x01U,
    0x00U, 0x01U,
    0x00U,
    0x00U, 0x1cU,
    0x00U, 0x01U
  };

  return
    check_header_prefix() &&
    DnsprotocolCheckDnsHeader(header, sizeof header) != 0 &&
    DnsprotocolCheckDnsUncompressedQuestionAAnswerPacket(
      1U,
      1U,
      valid_single_answer,
      (uint32_t)sizeof valid_single_answer
    ) != 0 &&
    DnsprotocolCheckDnsUncompressedQuestionAAnswerPacket(
      1U,
      1U,
      answer_without_question,
      (uint32_t)sizeof answer_without_question
    ) == 0 &&
    DnsprotocolCheckDnsUncompressedQuestionAAnswerPacket(
      1U,
      1U,
      two_questions,
      (uint32_t)sizeof two_questions
    ) == 0;
}
