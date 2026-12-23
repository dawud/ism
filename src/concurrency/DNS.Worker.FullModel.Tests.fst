module DNS.Worker.FullModel.Tests

open DNS.Protocol
module SER = DNS.Protocol.Serializer
module L = FStar.List.Tot
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module P = DNS.Protocol.ParserModel
module Z = DNS.Zone.RadixTree
module H = DNS.Worker.FullModel

let query = [0uy;0uy;1uy;0uy;0uy;1uy;0uy;0uy;0uy;0uy;0uy;0uy;0uy;0uy;1uy;0uy;1uy]
let answer = [0uy;0uy;0x81uy;0uy;0uy;1uy;0uy;0uy;0uy;0uy;0uy;0uy;0uy;0uy;1uy;0uy;1uy]

let selected (input:S.seq U8.t) (len:U32.t) (bytes response:list U8.t)
  : Lemma
    (requires (U32.v len <= S.length input /\ P.sequence_bytes input 0 (U32.v len) == bytes /\
      P.generated_subset_applicable bytes /\
      H.from_packet Z.wildcard_test_root (P.parse_dns_packet_bytes bytes) == Some response))
    (ensures (H.from_input Z.wildcard_test_root input len true == Some response /\
      H.from_input Z.wildcard_test_root input len false == None)) = ()

let root_query (input:S.seq U8.t) : Lemma
  (requires (17 <= S.length input /\ P.sequence_bytes input 0 17 == query))
  (ensures (P.generated_subset_applicable query /\
    H.from_input Z.wildcard_test_root input 17ul true == Some answer /\
    H.from_input Z.wildcard_test_root input 17ul false == None)) =
  assert_norm (P.generated_subset_applicable query);
  assert_norm (H.from_packet Z.wildcard_test_root (P.parse_dns_packet_bytes query) == Some answer);
  selected input 17ul query answer

let exact_capacity (before after:S.seq U8.t) (n:U32.t)
  : Lemma
    (requires (H.written (Some answer) before after 17ul (Some n)))
    (ensures (n == 17ul /\ 17 <= S.length after /\ P.sequence_bytes after 0 17 == answer /\
      (forall (i:nat). 17 <= i /\ i < S.length before ==> S.index after i == S.index before i))) =
  assert_norm (FStar.List.Tot.length answer == 17)

let short_capacity (before after:S.seq U8.t) (n:option U32.t)
  : Lemma
    (requires (H.written (Some answer) before after 16ul n))
    (ensures (n == None /\ before == after)) =
  assert_norm (FStar.List.Tot.length answer == 17)

#push-options "--fuel 8 --ifuel 4 --z3rlimit 40"
private let exact_request = { Z.exact_question_request with
  header = { Z.exact_question_request.header with id = 0us } }
private let exact_response_packet = { exact_request with
  header = { exact_request.header with
    flags = P.uint16_to_flags 0x8100us; ancount = 1us };
  answers = [Z.exact_record] }

private let exact_name_bytes = SER.serialize_qname_labels Z.exact_record.name
private let exact_question_bytes = L.append exact_name_bytes [0uy;1uy;0uy;1uy]
private let exact_record_bytes =
  L.append exact_name_bytes [0uy;1uy;0uy;1uy;0uy;0uy;0uy;60uy;0uy;4uy;127uy;0uy;0uy;1uy]

let exact_query = L.append (SER.serialize_header_bytes exact_request.header) exact_question_bytes
let exact_answer = L.append (SER.serialize_header_bytes exact_response_packet.header)
  (L.append exact_question_bytes exact_record_bytes)

private let packet_bytes () : Lemma
  (H.build Z.wildcard_test_root exact_request == Some exact_answer) =
  assert_norm (DNS.Protocol.OPT.bytes_to_list Z.exact_record.rdata == [127uy;0uy;0uy;1uy]);
  SER.lemma_record_payload_serialization Z.exact_record [127uy;0uy;0uy;1uy];
  assert_norm (SER.serialize_resource_record_fields_bytes Z.exact_record.name A 1us 60ul [127uy;0uy;0uy;1uy] == Some exact_record_bytes);
  assert (SER.serialize_resource_record_bytes Z.exact_record == Some exact_record_bytes);
  assert_norm (L.append exact_record_bytes [] == exact_record_bytes);
  assert (SER.serialize_resource_records_bytes exact_response_packet.answers == Some exact_record_bytes);
  assert_norm (SER.serialize_questions_bytes exact_response_packet.questions == Some exact_question_bytes);
  assert_norm (Z.build_authoritative_response_packet Z.wildcard_test_root
    exact_request == Some exact_response_packet);
  DNS.Protocol.OPT.lemma_payload_init 4ul [127uy;0uy;0uy;1uy];
  assert (DNS.Protocol.OPT.bytes_of_payload 4ul [127uy;0uy;0uy;1uy] == Z.loopback_a_rdata);
  assert_norm (P.parse_dns_packet_bytes (L.append (SER.serialize_header_bytes exact_response_packet.header)
    (L.append exact_question_bytes exact_record_bytes)) ==
      Some { exact_response_packet with
        answers = [{Z.exact_record with rdata = DNS.Protocol.OPT.bytes_of_payload 4ul [127uy;0uy;0uy;1uy]}] });
  SER.lemma_checked_packet_serialization exact_response_packet exact_question_bytes exact_record_bytes [] [];
  assert (H.build Z.wildcard_test_root exact_request == Some exact_answer)

let exact_lookup () : Lemma
  (P.generated_subset_applicable exact_query /\ L.length exact_query == 33 /\ L.length exact_answer == 64 /\
   H.from_packet Z.wildcard_test_root (P.parse_dns_packet_bytes exact_query) == Some exact_answer) =
  assert_norm (P.generated_subset_applicable exact_query);
  assert_norm (P.parse_dns_packet_bytes exact_query == Some exact_request);
  assert_norm (L.length exact_query == 33 /\ L.length exact_answer == 64);
  packet_bytes ()
#pop-options

let exact_input (input:S.seq U8.t) : Lemma
  (requires (33 <= S.length input /\ P.sequence_bytes input 0 33 == exact_query))
  (ensures (P.generated_subset_applicable exact_query /\ L.length exact_answer == 64 /\
    H.from_input Z.wildcard_test_root input 33ul true == Some exact_answer)) =
  exact_lookup ();
  selected input 33ul exact_query exact_answer
