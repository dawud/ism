#include "parser_everparse.h"
/* EverParse defines its own size check below. */
#undef KRML_CHECK_SIZE
#include "DNSProtocolWrapper.h"

bool ism_parser_validate(uint8_t *input, uint32_t length,
                         DNS_Protocol_ParserModel_validator_kind kind, Prims_list__uint8_t *bytes)
{
  FStar_Pervasives_Native_option__DNS_Migration_ParserCall_call selected =
    DNS_Migration_ParserCall_for_subset(kind, bytes);
  if (selected.tag != FStar_Pervasives_Native_Some) return false;
  DNS_Migration_ParserCall_call call = selected.v;
  switch (call.target) {
    case DNS_Migration_ParserCall_Question:
      if (length < 12) return false;
      return DnsprotocolCheckDnsUncompressedQuestion(
        call.args0, input + 12, length - 12) != 0;
    case DNS_Migration_ParserCall_Answer:
      return DnsprotocolCheckDnsUncompressedQuestionAnswerPacket(
        call.args0, call.args1, call.args2, input, length) != 0;
    case DNS_Migration_ParserCall_A:
      return DnsprotocolCheckDnsUncompressedQuestionAAnswerPacket(
        call.args0, call.args1, input, length) != 0;
    case DNS_Migration_ParserCall_Aaaa:
      return DnsprotocolCheckDnsUncompressedQuestionAaaaAnswerPacket(
        call.args0, call.args1, input, length) != 0;
    case DNS_Migration_ParserCall_TwoA:
      return DnsprotocolCheckDnsUncompressedQuestionTwoAAnswerPacket(
        call.args0, call.args1, call.args2, input, length) != 0;
    case DNS_Migration_ParserCall_Name:
      return DnsprotocolCheckDnsUncompressedQuestionNameRdataAnswerPacket(
        call.args0, call.args1, call.args2, call.args3, input, length) != 0;
    case DNS_Migration_ParserCall_Mx:
      return DnsprotocolCheckDnsUncompressedQuestionMxAnswerPacket(
        call.args0, call.args1, call.args2, input, length) != 0;
    case DNS_Migration_ParserCall_Soa:
      return DnsprotocolCheckDnsUncompressedQuestionSoaAnswerPacket(
        call.args0, call.args1, call.args2, call.args3, input, length) != 0;
    case DNS_Migration_ParserCall_Srv:
      return DnsprotocolCheckDnsUncompressedQuestionSrvAnswerPacket(
        call.args0, call.args1, call.args2, input, length) != 0;
    case DNS_Migration_ParserCall_Txt:
      return DnsprotocolCheckDnsUncompressedQuestionTxtAnswerPacket(
        call.args0, call.args1, call.args2, input, length) != 0;
    case DNS_Migration_ParserCall_PointerOwner:
      return DnsprotocolCheckDnsUncompressedQuestionCompressedAnswerNamePacket(
        call.args0, call.args1, call.args2, call.args3, input, length) != 0;
    case DNS_Migration_ParserCall_PointerName:
      return DnsprotocolCheckDnsUncompressedQuestionCompressedNameRdataAnswerPacket(
        call.args0, call.args1, call.args2, call.args3, call.args4, input, length) != 0;
    case DNS_Migration_ParserCall_PointerMx:
      return DnsprotocolCheckDnsUncompressedQuestionCompressedMxAnswerPacket(
        call.args0, call.args1, call.args2, call.args3, input, length) != 0;
    case DNS_Migration_ParserCall_PointerMname:
      return DnsprotocolCheckDnsUncompressedQuestionCompressedSoaMnameAnswerPacket(
        call.args0, call.args1, call.args2, call.args3, call.args4, input, length) != 0;
    case DNS_Migration_ParserCall_PointerRname:
      return DnsprotocolCheckDnsUncompressedQuestionCompressedSoaRnameAnswerPacket(
        call.args0, call.args1, call.args2, call.args3, call.args4, input, length) != 0;
    case DNS_Migration_ParserCall_PointerBoth:
      return DnsprotocolCheckDnsUncompressedQuestionCompressedSoaAnswerPacket(
        call.args0, call.args1, call.args2, call.args3, call.args4, call.args5, input, length) != 0;
    case DNS_Migration_ParserCall_PointerSrv:
      return DnsprotocolCheckDnsUncompressedQuestionCompressedSrvAnswerPacket(
        call.args0, call.args1, call.args2, call.args3, input, length) != 0;
    case DNS_Migration_ParserCall_Opt:
      return DnsprotocolCheckDnsOptAdditionalPacket(
        call.args0, input, length) != 0;
    case DNS_Migration_ParserCall_QuestionOpt:
      return DnsprotocolCheckDnsUncompressedQuestionOptAdditionalPacket(
        call.args0, call.args1, input, length) != 0;
    default:
      return false;
  }
}
