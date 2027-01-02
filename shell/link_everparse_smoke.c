#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "DNSProtocol.h"
#include "DNSProtocolWrapper.h"

static void validator_error(EVERPARSE_STRING type, EVERPARSE_STRING field, EVERPARSE_STRING reason,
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
      uint64_t result = DnsprotocolValidateDnsHeader((uint8_t *)&frame, validator_error, bytes, end, start);
      if (result != expected || memcmp(bytes, original, sizeof bytes) != 0) return false;
      if ((DnsprotocolCheckDnsHeader(bytes + start, available) != 0) != (available >= 12) ||
          memcmp(bytes, original, sizeof bytes) != 0) return false;
    }
  }
  return true;
}

static bool question_result(const uint8_t *question, uint32_t name_len, uint32_t len, bool accept)
{
  uint8_t packet[12 + 255 + 4 + 1] = {0};
  uint8_t saved[sizeof packet];
  if (len > sizeof packet - 12) return false;
  memcpy(packet + 12, question, len);
  memcpy(saved, packet, sizeof packet);
  EVERPARSE_ERROR_FRAME frame = {0};
  uint64_t result = DnsprotocolValidateDnsUncompressedQuestion(
    name_len, (uint8_t *)&frame, validator_error, packet, 12 + len, 12);
  if (accept ? result != 12 + name_len + 4 : !EverParseIsError(result)) return false;
  if (memcmp(packet, saved, sizeof packet) != 0) return false;
  return (DnsprotocolCheckDnsUncompressedQuestion(name_len, packet + 12, len) != 0) == accept &&
         memcmp(packet, saved, sizeof packet) == 0;
}

static bool check_question_prefix(void)
{
  uint8_t question[255 + 4 + 1];
  for (uint32_t count = 0; count <= 127; ++count) {
    uint32_t name_len = 2 * count + 1;
    for (uint32_t i = 0; i < count; ++i) {
      question[2 * i] = 1;
      question[2 * i + 1] = (uint8_t)(2 * i);
    }
    const uint8_t tail[] = {0, 0xab, 0xcd, 0x80, 0x01, 0xee};
    memcpy(question + name_len - 1, tail, sizeof tail);
    for (uint32_t extra = 0; extra <= 5; ++extra) {
      if (!question_result(question, name_len, name_len + extra, extra >= 4)) return false;
    }
    question[name_len - 1] = 1;
    if (!question_result(question, name_len, name_len + 4, false)) return false;
  }
  memset(question, 0xc0, sizeof question);
  question[0] = 63;
  question[64] = 0;
  if (!question_result(question, 65, 69, true) ||
      !question_result(question, 64, 69, false) ||
      !question_result(question, 66, 70, false)) return false;
  question[0] = 64;
  question[65] = 0;
  if (!question_result(question, 66, 70, false)) return false;
  question[0] = 0xc0;
  return question_result(question, 3, 7, false);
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
    check_question_prefix() &&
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
