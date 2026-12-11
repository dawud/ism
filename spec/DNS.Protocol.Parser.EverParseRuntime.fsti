module DNS.Protocol.Parser.EverParseRuntime

open LowStar.Buffer
open FStar.HyperStack.ST

(* Trusted C adapter for the EverParse-generated DNSProtocolWrapper entry
   points. The C symbols are produced by make everparse-generate and verified
   by make everparse-verify; this interface only exposes the narrow calls
   needed by the active Low* parser boundary. *)

effect ValidatorResult (result:Type) (base:buffer FStar.UInt8.t) (len:FStar.UInt32.t) =
  Stack result
    (requires (fun h0 ->
      live h0 base /\
      FStar.UInt32.v len <= length base))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_header_code DnsprotocolCheckDnsHeader\n")]
val check_dns_header_code :
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_header :
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun base len -> check_dns_header_code base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_root_question_code DnsprotocolCheckDnsRootQuestion\n")]
val check_dns_root_question_code :
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_root_question :
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun base len -> check_dns_root_question_code base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_single_label_question_code DnsprotocolCheckDnsSingleLabelQuestion\n")]
val check_dns_single_label_question_code :
  label_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_single_label_question :
  label_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun label_length base len -> check_dns_single_label_question_code label_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_two_label_question_code DnsprotocolCheckDnsTwoLabelQuestion\n")]
val check_dns_two_label_question_code :
  first_label_length:FStar.UInt32.t ->
  second_label_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_two_label_question :
  first_label_length:FStar.UInt32.t ->
  second_label_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun first_label_length second_label_length base len -> check_dns_two_label_question_code first_label_length second_label_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_code DnsprotocolCheckDnsUncompressedQuestion\n")]
val check_dns_uncompressed_question_code :
  qname_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question :
  qname_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length base len -> check_dns_uncompressed_question_code qname_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionAnswerPacket\n")]
val check_dns_uncompressed_question_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  rdata_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  rdata_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length rdata_length base len -> check_dns_uncompressed_question_answer_packet_code qname_length rr_name_length rdata_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_a_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionAAnswerPacket\n")]
val check_dns_uncompressed_question_a_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_a_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length base len -> check_dns_uncompressed_question_a_answer_packet_code qname_length rr_name_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_aaaa_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionAaaaAnswerPacket\n")]
val check_dns_uncompressed_question_aaaa_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_aaaa_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length base len -> check_dns_uncompressed_question_aaaa_answer_packet_code qname_length rr_name_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_two_a_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionTwoAAnswerPacket\n")]
val check_dns_uncompressed_question_two_a_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  first_rr_name_length:FStar.UInt32.t ->
  second_rr_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_two_a_answer_packet :
  qname_length:FStar.UInt32.t ->
  first_rr_name_length:FStar.UInt32.t ->
  second_rr_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length first_rr_name_length second_rr_name_length base len -> check_dns_uncompressed_question_two_a_answer_packet_code qname_length first_rr_name_length second_rr_name_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_name_rdata_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionNameRdataAnswerPacket\n")]
val check_dns_uncompressed_question_name_rdata_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  rdata_name_length:FStar.UInt32.t ->
  expected_rtype:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_name_rdata_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  rdata_name_length:FStar.UInt32.t ->
  expected_rtype:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length rdata_name_length expected_rtype base len -> check_dns_uncompressed_question_name_rdata_answer_packet_code qname_length rr_name_length rdata_name_length expected_rtype base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_compressed_name_rdata_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionCompressedNameRdataAnswerPacket\n")]
val check_dns_uncompressed_question_compressed_name_rdata_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  expected_rtype:FStar.UInt32.t ->
  rdata_name_ptr_hi_value:FStar.UInt32.t ->
  rdata_name_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_compressed_name_rdata_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  expected_rtype:FStar.UInt32.t ->
  rdata_name_ptr_hi_value:FStar.UInt32.t ->
  rdata_name_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length expected_rtype rdata_name_ptr_hi_value rdata_name_ptr_lo_value base len -> check_dns_uncompressed_question_compressed_name_rdata_answer_packet_code qname_length rr_name_length expected_rtype rdata_name_ptr_hi_value rdata_name_ptr_lo_value base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_mx_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionMxAnswerPacket\n")]
val check_dns_uncompressed_question_mx_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  exchange_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_mx_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  exchange_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length exchange_name_length base len -> check_dns_uncompressed_question_mx_answer_packet_code qname_length rr_name_length exchange_name_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_compressed_mx_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionCompressedMxAnswerPacket\n")]
val check_dns_uncompressed_question_compressed_mx_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  exchange_name_ptr_hi_value:FStar.UInt32.t ->
  exchange_name_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_compressed_mx_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  exchange_name_ptr_hi_value:FStar.UInt32.t ->
  exchange_name_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length exchange_name_ptr_hi_value exchange_name_ptr_lo_value base len -> check_dns_uncompressed_question_compressed_mx_answer_packet_code qname_length rr_name_length exchange_name_ptr_hi_value exchange_name_ptr_lo_value base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_soa_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionSoaAnswerPacket\n")]
val check_dns_uncompressed_question_soa_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  mname_length:FStar.UInt32.t ->
  rname_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_soa_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  mname_length:FStar.UInt32.t ->
  rname_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length mname_length rname_length base len -> check_dns_uncompressed_question_soa_answer_packet_code qname_length rr_name_length mname_length rname_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_compressed_soa_mname_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionCompressedSoaMnameAnswerPacket\n")]
val check_dns_uncompressed_question_compressed_soa_mname_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  rname_length:FStar.UInt32.t ->
  mname_ptr_hi_value:FStar.UInt32.t ->
  mname_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_compressed_soa_mname_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  rname_length:FStar.UInt32.t ->
  mname_ptr_hi_value:FStar.UInt32.t ->
  mname_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length rname_length mname_ptr_hi_value mname_ptr_lo_value base len -> check_dns_uncompressed_question_compressed_soa_mname_answer_packet_code qname_length rr_name_length rname_length mname_ptr_hi_value mname_ptr_lo_value base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_compressed_soa_rname_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionCompressedSoaRnameAnswerPacket\n")]
val check_dns_uncompressed_question_compressed_soa_rname_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  mname_length:FStar.UInt32.t ->
  rname_ptr_hi_value:FStar.UInt32.t ->
  rname_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_compressed_soa_rname_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  mname_length:FStar.UInt32.t ->
  rname_ptr_hi_value:FStar.UInt32.t ->
  rname_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length mname_length rname_ptr_hi_value rname_ptr_lo_value base len -> check_dns_uncompressed_question_compressed_soa_rname_answer_packet_code qname_length rr_name_length mname_length rname_ptr_hi_value rname_ptr_lo_value base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_compressed_soa_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionCompressedSoaAnswerPacket\n")]
val check_dns_uncompressed_question_compressed_soa_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  mname_ptr_hi_value:FStar.UInt32.t ->
  mname_ptr_lo_value:FStar.UInt32.t ->
  rname_ptr_hi_value:FStar.UInt32.t ->
  rname_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_compressed_soa_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  mname_ptr_hi_value:FStar.UInt32.t ->
  mname_ptr_lo_value:FStar.UInt32.t ->
  rname_ptr_hi_value:FStar.UInt32.t ->
  rname_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length mname_ptr_hi_value mname_ptr_lo_value rname_ptr_hi_value rname_ptr_lo_value base len -> check_dns_uncompressed_question_compressed_soa_answer_packet_code qname_length rr_name_length mname_ptr_hi_value mname_ptr_lo_value rname_ptr_hi_value rname_ptr_lo_value base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_srv_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionSrvAnswerPacket\n")]
val check_dns_uncompressed_question_srv_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  target_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_srv_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  target_name_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length target_name_length base len -> check_dns_uncompressed_question_srv_answer_packet_code qname_length rr_name_length target_name_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_compressed_srv_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionCompressedSrvAnswerPacket\n")]
val check_dns_uncompressed_question_compressed_srv_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  target_name_ptr_hi_value:FStar.UInt32.t ->
  target_name_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_compressed_srv_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  target_name_ptr_hi_value:FStar.UInt32.t ->
  target_name_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length target_name_ptr_hi_value target_name_ptr_lo_value base len -> check_dns_uncompressed_question_compressed_srv_answer_packet_code qname_length rr_name_length target_name_ptr_hi_value target_name_ptr_lo_value base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_txt_answer_packet_code DnsprotocolCheckDnsUncompressedQuestionTxtAnswerPacket\n")]
val check_dns_uncompressed_question_txt_answer_packet_code :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  rdata_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_txt_answer_packet :
  qname_length:FStar.UInt32.t ->
  rr_name_length:FStar.UInt32.t ->
  rdata_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rr_name_length rdata_length base len -> check_dns_uncompressed_question_txt_answer_packet_code qname_length rr_name_length rdata_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_compressed_answer_name_packet_code DnsprotocolCheckDnsUncompressedQuestionCompressedAnswerNamePacket\n")]
val check_dns_uncompressed_question_compressed_answer_name_packet_code :
  qname_length:FStar.UInt32.t ->
  rdata_length:FStar.UInt32.t ->
  rr_name_ptr_hi_value:FStar.UInt32.t ->
  rr_name_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_compressed_answer_name_packet :
  qname_length:FStar.UInt32.t ->
  rdata_length:FStar.UInt32.t ->
  rr_name_ptr_hi_value:FStar.UInt32.t ->
  rr_name_ptr_lo_value:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length rdata_length rr_name_ptr_hi_value rr_name_ptr_lo_value base len -> check_dns_uncompressed_question_compressed_answer_name_packet_code qname_length rdata_length rr_name_ptr_hi_value rr_name_ptr_lo_value base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_opt_additional_packet_code DnsprotocolCheckDnsOptAdditionalPacket\n")]
val check_dns_opt_additional_packet_code :
  option_payload_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_opt_additional_packet :
  option_payload_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun option_payload_length base len -> check_dns_opt_additional_packet_code option_payload_length base len <> 0uy

[@ (CPrologue "\
#include \"DNSProtocolWrapper.h\"\n\
#define DNS_Protocol_Parser_EverParseRuntime_check_dns_uncompressed_question_opt_additional_packet_code DnsprotocolCheckDnsUncompressedQuestionOptAdditionalPacket\n")]
val check_dns_uncompressed_question_opt_additional_packet_code :
  qname_length:FStar.UInt32.t ->
  option_payload_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult FStar.UInt8.t base len

inline_for_extraction
let check_dns_uncompressed_question_opt_additional_packet :
  qname_length:FStar.UInt32.t ->
  option_payload_length:FStar.UInt32.t ->
  base:buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  ValidatorResult bool base len =
  fun qname_length option_payload_length base len -> check_dns_uncompressed_question_opt_additional_packet_code qname_length option_payload_length base len <> 0uy
