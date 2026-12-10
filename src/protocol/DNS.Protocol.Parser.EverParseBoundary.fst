module DNS.Protocol.Parser.EverParseBoundary

open DNS.Protocol
open DNS.Protocol.ParserModel
open DNS.Protocol.Parser.EverParseGenerated

type parser_backend =
  | ReferenceBootstrap
  | EverParseGeneratedSubset
  | EverParseGenerated

let active_parser_backend : parser_backend = EverParseGeneratedSubset

let everparse_generated_parser_available : bool = false

let everparse_subset_boundary_available : bool = true

let everparse_3d_grammar_available_at_boundary : bool =
  everparse_3d_grammar_available

let everparse_generated_artifact_build_gate_available_at_boundary : bool =
  everparse_generated_artifact_build_gate_available

let everparse_generated_artifact_linked_in_adapter_verification_at_boundary : bool =
  everparse_generated_artifact_linked_in_adapter_verification

let everparse_generated_artifact_wired_into_active_parser_at_boundary : bool =
  everparse_generated_artifact_wired_into_active_parser

let everparse_generated_subset_gate_active_at_boundary : bool =
  everparse_generated_subset_gate_active

let everparse_generated_single_label_question_gate_active_at_boundary : bool =
  everparse_generated_single_label_question_gate_active

let everparse_generated_two_label_question_gate_active_at_boundary : bool =
  everparse_generated_two_label_question_gate_active

let everparse_generated_uncompressed_question_gate_active_at_boundary : bool =
  everparse_generated_uncompressed_question_gate_active

let everparse_generated_single_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_single_answer_rr_gate_active

let everparse_generated_a_aaaa_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_a_aaaa_answer_rr_gate_active

let everparse_generated_two_a_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_two_a_answer_rr_gate_active

let everparse_generated_name_rdata_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_name_rdata_answer_rr_gate_active

let everparse_generated_compressed_name_rdata_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_compressed_name_rdata_answer_rr_gate_active

let everparse_generated_mx_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_mx_answer_rr_gate_active

let everparse_generated_compressed_mx_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_compressed_mx_answer_rr_gate_active

let everparse_generated_soa_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_soa_answer_rr_gate_active

let everparse_generated_compressed_soa_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_compressed_soa_answer_rr_gate_active

let everparse_generated_compressed_both_soa_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_compressed_both_soa_answer_rr_gate_active

let everparse_generated_srv_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_srv_answer_rr_gate_active

let everparse_generated_compressed_srv_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_compressed_srv_answer_rr_gate_active

let everparse_generated_txt_answer_rr_gate_active_at_boundary : bool =
  everparse_generated_txt_answer_rr_gate_active

let everparse_generated_compressed_answer_name_rr_gate_active_at_boundary : bool =
  everparse_generated_compressed_answer_name_rr_gate_active

let everparse_generated_edns0_opt_additional_rr_gate_active_at_boundary : bool =
  everparse_generated_edns0_opt_additional_rr_gate_active

type generated_subset_case =
  | GeneratedQuestionOnly
  | GeneratedUncompressedAnswer
  | GeneratedUncompressedTwoAAnswers
  | GeneratedCompressedOwner
  | GeneratedCompressedNameRdata
  | GeneratedCompressedMx
  | GeneratedCompressedSoaBothNames
  | GeneratedCompressedSoaOneName
  | GeneratedCompressedSrv
  | GeneratedEdns0Opt

val classify_generated_subset :
  input:list FStar.UInt8.t ->
  Tot (option generated_subset_case)

let classify_generated_subset input =
  if generated_uncompressed_question_subset_applicable input then
    Some GeneratedQuestionOnly
  else if generated_uncompressed_question_two_a_answer_packet_subset_applicable input then
    Some GeneratedUncompressedTwoAAnswers
  else if generated_uncompressed_question_answer_packet_subset_applicable input then
    Some GeneratedUncompressedAnswer
  else if generated_compressed_answer_name_packet_subset_applicable input then
    Some GeneratedCompressedOwner
  else if generated_compressed_name_rdata_packet_subset_applicable input then
    Some GeneratedCompressedNameRdata
  else if generated_compressed_mx_packet_subset_applicable input then
    Some GeneratedCompressedMx
  else if generated_compressed_both_soa_packet_subset_applicable input then
    Some GeneratedCompressedSoaBothNames
  else if generated_compressed_soa_packet_subset_applicable input then
    Some GeneratedCompressedSoaOneName
  else if generated_compressed_srv_packet_subset_applicable input then
    Some GeneratedCompressedSrv
  else if generated_edns0_opt_additional_packet_subset_applicable input then
    Some GeneratedEdns0Opt
  else
    None

let everparse_boundary_generated_subset_applicable (input:list FStar.UInt8.t) : bool =
  match classify_generated_subset input with
  | Some _ -> true
  | None -> false

type reference_only_acceptance_case =
  | ReferenceOnlyAnswerWithoutQuestion
  | ReferenceOnlyMultipleQuestions
  | ReferenceOnlyMultipleAnswers
  | ReferenceOnlyAuthorityRecords
  | ReferenceOnlyAdditionalRecords
  | ReferenceOnlyOtherAcceptedShape

val classify_reference_only_acceptance :
  input:list FStar.UInt8.t ->
  Tot (option reference_only_acceptance_case)

let classify_reference_only_acceptance input =
  match parse_dns_packet_bytes input with
  | None -> None
  | Some p ->
      if everparse_boundary_generated_subset_applicable input then
        None
      else if FStar.UInt16.v p.header.qdcount = 0 &&
              FStar.UInt16.v p.header.ancount > 0 then
        Some ReferenceOnlyAnswerWithoutQuestion
      else if FStar.UInt16.v p.header.qdcount > 1 then
        Some ReferenceOnlyMultipleQuestions
      else if FStar.UInt16.v p.header.ancount > 1 then
        Some ReferenceOnlyMultipleAnswers
      else if FStar.UInt16.v p.header.nscount > 0 then
        Some ReferenceOnlyAuthorityRecords
      else if FStar.UInt16.v p.header.arcount > 0 then
        Some ReferenceOnlyAdditionalRecords
      else
        Some ReferenceOnlyOtherAcceptedShape

let reference_only_acceptance_applicable (input:list FStar.UInt8.t) : bool =
  match classify_reference_only_acceptance input with
  | Some _ -> true
  | None -> false

val parse_dns_packet_bytes_at_boundary :
  input:list FStar.UInt8.t ->
  Tot (option dns_packet)

let parse_dns_packet_bytes_at_boundary input =
  if everparse_boundary_generated_subset_applicable input then
    parse_dns_packet_bytes_generated input
  else
    None

val validate_dns_packet_bytes_at_boundary :
  input:list FStar.UInt8.t ->
  Tot bool

let validate_dns_packet_bytes_at_boundary input =
  match parse_dns_packet_bytes_at_boundary input with
  | Some _ -> true
  | None -> false

val lemma_boundary_matches_reference_on_generated_subset :
  input:list FStar.UInt8.t{everparse_boundary_generated_subset_applicable input == true} ->
  Lemma (ensures (parse_dns_packet_bytes_at_boundary input ==
                  parse_dns_packet_bytes input))

let lemma_boundary_matches_reference_on_generated_subset input =
  lemma_generated_matches_reference input

val lemma_boundary_rejects_outside_generated_subset :
  input:list FStar.UInt8.t{everparse_boundary_generated_subset_applicable input == false} ->
  Lemma (ensures (parse_dns_packet_bytes_at_boundary input == None))

let lemma_boundary_rejects_outside_generated_subset input =
  ()

val lemma_generated_subset_accepts_reference_result :
  input:list FStar.UInt8.t{everparse_boundary_generated_subset_applicable input == true} ->
  p:dns_packet ->
  Lemma (requires (parse_dns_packet_bytes input == Some p))
        (ensures (parse_dns_packet_bytes_at_boundary input == Some p))

let lemma_generated_subset_accepts_reference_result input p =
  lemma_boundary_matches_reference_on_generated_subset input

val lemma_generated_subset_rejects_reference_rejection :
  input:list FStar.UInt8.t{everparse_boundary_generated_subset_applicable input == true} ->
  Lemma (requires (parse_dns_packet_bytes input == None))
        (ensures (parse_dns_packet_bytes_at_boundary input == None))

let lemma_generated_subset_rejects_reference_rejection input =
  lemma_boundary_matches_reference_on_generated_subset input

val lemma_boundary_accepts_reference_result :
  input:list FStar.UInt8.t{everparse_boundary_generated_subset_applicable input == true} ->
  p:dns_packet ->
  Lemma (requires (parse_dns_packet_bytes input == Some p))
        (ensures (parse_dns_packet_bytes_at_boundary input == Some p))

let lemma_boundary_accepts_reference_result input p =
  lemma_boundary_matches_reference_on_generated_subset input

val lemma_boundary_rejects_reference_rejection :
  input:list FStar.UInt8.t ->
  Lemma (requires (parse_dns_packet_bytes input == None))
        (ensures (parse_dns_packet_bytes_at_boundary input == None))

let lemma_boundary_rejects_reference_rejection input =
  if everparse_boundary_generated_subset_applicable input then
    lemma_generated_matches_reference input
  else
    ()
