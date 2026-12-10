module DNS.Protocol.Parser

open FStar.UInt16
open FStar.HyperStack.ST
open DNS.Protocol
open DNS.Constants
module L = FStar.List.Tot
module LPP = FStar.List.Pure.Properties
module OPT = DNS.Protocol.OPT
module EPR = DNS.Protocol.Parser.EverParseRuntime

include DNS.Protocol.ParserModel

val validate_generated_uncompressed_question_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_uncompressed_question_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_uncompressed_question_subset_buffer buffer len bytes =
  assert (L.length bytes >= 17);
  assert (FStar.UInt32.v len >= 17);
  assert (12 <= LowStar.Buffer.length buffer);
  let qname_length_nat = generated_uncompressed_question_qname_length bytes in
  assert (qname_length_nat > 0);
  assert (qname_length_nat <= 255);
  let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
  assert (FStar.UInt32.v qname_length == qname_length_nat);
  let question_len_nat = FStar.UInt32.v len - 12 in
  let question_len = FStar.UInt32.uint_to_t question_len_nat in
  assert (FStar.UInt32.v question_len == question_len_nat);
  let question = LowStar.Buffer.offset buffer 12ul in
  EPR.check_dns_uncompressed_question qname_length question question_len

val validate_generated_uncompressed_question_answer_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_uncompressed_question_answer_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_uncompressed_question_answer_packet_subset_buffer buffer len bytes =
  match generated_uncompressed_question_answer_packet_fields bytes with
  | Some (qname_length_nat, rr_name_length_nat, rdata_length_nat, rr_type_nat, _, rdata_name_length_opt, soa_rname_length_opt) ->
      assert (qname_length_nat > 0);
      assert (qname_length_nat <= 255);
      assert (rr_name_length_nat > 0);
      assert (rr_name_length_nat <= 255);
      assert (rdata_length_nat <= 65535);
      let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
      assert (FStar.UInt32.v qname_length == qname_length_nat);
      let rr_name_length = FStar.UInt32.uint_to_t rr_name_length_nat in
      assert (FStar.UInt32.v rr_name_length == rr_name_length_nat);
      let rdata_length = FStar.UInt32.uint_to_t rdata_length_nat in
      assert (FStar.UInt32.v rdata_length == rdata_length_nat);
      if rr_type_nat = 1 then
        EPR.check_dns_uncompressed_question_a_answer_packet
          qname_length
          rr_name_length
          buffer
          len
      else if rr_type_nat = 28 then
        EPR.check_dns_uncompressed_question_aaaa_answer_packet
          qname_length
          rr_name_length
          buffer
          len
      else if rr_type_nat = 2 || rr_type_nat = 5 || rr_type_nat = 12 then
        match rdata_name_length_opt with
        | Some rdata_name_length_nat ->
            assert (rdata_name_length_nat > 0);
            assert (rdata_name_length_nat <= 255);
            let rdata_name_length = FStar.UInt32.uint_to_t rdata_name_length_nat in
            assert (FStar.UInt32.v rdata_name_length == rdata_name_length_nat);
            let expected_rtype = FStar.UInt32.uint_to_t rr_type_nat in
            assert (FStar.UInt32.v expected_rtype == rr_type_nat);
            EPR.check_dns_uncompressed_question_name_rdata_answer_packet
              qname_length
              rr_name_length
              rdata_name_length
              expected_rtype
              buffer
              len
        | None ->
            false
      else if rr_type_nat = 15 then
        match rdata_name_length_opt with
        | Some exchange_name_length_nat ->
            assert (exchange_name_length_nat > 0);
            assert (exchange_name_length_nat <= 255);
            let exchange_name_length = FStar.UInt32.uint_to_t exchange_name_length_nat in
            assert (FStar.UInt32.v exchange_name_length == exchange_name_length_nat);
            EPR.check_dns_uncompressed_question_mx_answer_packet
              qname_length
              rr_name_length
              exchange_name_length
              buffer
              len
        | None ->
            false
      else if rr_type_nat = 6 then
        match rdata_name_length_opt, soa_rname_length_opt with
        | Some mname_length_nat, Some rname_length_nat ->
            assert (mname_length_nat > 0);
            assert (mname_length_nat <= 255);
            assert (rname_length_nat > 0);
            assert (rname_length_nat <= 255);
            let mname_length = FStar.UInt32.uint_to_t mname_length_nat in
            assert (FStar.UInt32.v mname_length == mname_length_nat);
            let rname_length = FStar.UInt32.uint_to_t rname_length_nat in
            assert (FStar.UInt32.v rname_length == rname_length_nat);
            EPR.check_dns_uncompressed_question_soa_answer_packet
              qname_length
              rr_name_length
              mname_length
              rname_length
              buffer
              len
        | _, _ ->
            false
      else if rr_type_nat = 33 then
        match rdata_name_length_opt with
        | Some target_name_length_nat ->
            assert (target_name_length_nat > 0);
            assert (target_name_length_nat <= 255);
            let target_name_length = FStar.UInt32.uint_to_t target_name_length_nat in
            assert (FStar.UInt32.v target_name_length == target_name_length_nat);
            EPR.check_dns_uncompressed_question_srv_answer_packet
              qname_length
              rr_name_length
              target_name_length
              buffer
              len
        | None ->
            false
      else if rr_type_nat = 16 then
        EPR.check_dns_uncompressed_question_txt_answer_packet
          qname_length
          rr_name_length
          rdata_length
          buffer
          len
      else
        EPR.check_dns_uncompressed_question_answer_packet
          qname_length
          rr_name_length
          rdata_length
          buffer
          len
  | None ->
      false

val validate_generated_uncompressed_question_two_a_answer_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_uncompressed_question_two_a_answer_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_uncompressed_question_two_a_answer_packet_subset_buffer buffer len bytes =
  match generated_uncompressed_question_two_a_answer_packet_fields bytes with
  | Some (qname_length_nat, first_rr_name_length_nat, second_rr_name_length_nat) ->
      assert (qname_length_nat > 0);
      assert (qname_length_nat <= 255);
      assert (first_rr_name_length_nat > 0);
      assert (first_rr_name_length_nat <= 255);
      assert (second_rr_name_length_nat > 0);
      assert (second_rr_name_length_nat <= 255);
      let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
      assert (FStar.UInt32.v qname_length == qname_length_nat);
      let first_rr_name_length =
        FStar.UInt32.uint_to_t first_rr_name_length_nat in
      assert (FStar.UInt32.v first_rr_name_length == first_rr_name_length_nat);
      let second_rr_name_length =
        FStar.UInt32.uint_to_t second_rr_name_length_nat in
      assert (FStar.UInt32.v second_rr_name_length == second_rr_name_length_nat);
      EPR.check_dns_uncompressed_question_two_a_answer_packet
        qname_length
        first_rr_name_length
        second_rr_name_length
        buffer
        len
  | None ->
      false

val validate_generated_compressed_answer_name_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_compressed_answer_name_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_compressed_answer_name_packet_subset_buffer buffer len bytes =
  match generated_compressed_answer_name_packet_fields bytes with
  | Some (qname_length_nat, rdata_length_nat, _, ptr_hi_nat, ptr_lo_nat) ->
      assert (qname_length_nat > 0);
      assert (qname_length_nat <= 255);
      assert (rdata_length_nat <= 65535);
      assert (ptr_hi_nat >= 192);
      assert (ptr_hi_nat <= 255);
      assert (ptr_lo_nat <= 255);
      let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
      assert (FStar.UInt32.v qname_length == qname_length_nat);
      let rdata_length = FStar.UInt32.uint_to_t rdata_length_nat in
      assert (FStar.UInt32.v rdata_length == rdata_length_nat);
      let rr_name_ptr_hi_value = FStar.UInt32.uint_to_t ptr_hi_nat in
      assert (FStar.UInt32.v rr_name_ptr_hi_value == ptr_hi_nat);
      let rr_name_ptr_lo_value = FStar.UInt32.uint_to_t ptr_lo_nat in
      assert (FStar.UInt32.v rr_name_ptr_lo_value == ptr_lo_nat);
      EPR.check_dns_uncompressed_question_compressed_answer_name_packet
        qname_length
        rdata_length
        rr_name_ptr_hi_value
        rr_name_ptr_lo_value
        buffer
        len
  | None ->
      false

val validate_generated_compressed_name_rdata_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_compressed_name_rdata_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_compressed_name_rdata_packet_subset_buffer buffer len bytes =
  match generated_compressed_name_rdata_packet_fields bytes with
  | Some (qname_length_nat, rr_name_length_nat, rr_type_nat, ptr_hi_nat, ptr_lo_nat) ->
      assert (qname_length_nat > 0);
      assert (qname_length_nat <= 255);
      assert (rr_name_length_nat > 0);
      assert (rr_name_length_nat <= 255);
      assert (ptr_hi_nat >= 192);
      assert (ptr_hi_nat <= 255);
      assert (ptr_lo_nat <= 255);
      let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
      assert (FStar.UInt32.v qname_length == qname_length_nat);
      let rr_name_length = FStar.UInt32.uint_to_t rr_name_length_nat in
      assert (FStar.UInt32.v rr_name_length == rr_name_length_nat);
      let expected_rtype = FStar.UInt32.uint_to_t rr_type_nat in
      assert (FStar.UInt32.v expected_rtype == rr_type_nat);
      let rdata_name_ptr_hi_value = FStar.UInt32.uint_to_t ptr_hi_nat in
      assert (FStar.UInt32.v rdata_name_ptr_hi_value == ptr_hi_nat);
      let rdata_name_ptr_lo_value = FStar.UInt32.uint_to_t ptr_lo_nat in
      assert (FStar.UInt32.v rdata_name_ptr_lo_value == ptr_lo_nat);
      EPR.check_dns_uncompressed_question_compressed_name_rdata_answer_packet
        qname_length
        rr_name_length
        expected_rtype
        rdata_name_ptr_hi_value
        rdata_name_ptr_lo_value
        buffer
        len
  | None ->
      false

val validate_generated_compressed_mx_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_compressed_mx_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_compressed_mx_packet_subset_buffer buffer len bytes =
  match generated_compressed_mx_packet_fields bytes with
  | Some (qname_length_nat, rr_name_length_nat, ptr_hi_nat, ptr_lo_nat) ->
      assert (qname_length_nat > 0);
      assert (qname_length_nat <= 255);
      assert (rr_name_length_nat > 0);
      assert (rr_name_length_nat <= 255);
      assert (ptr_hi_nat >= 192);
      assert (ptr_hi_nat <= 255);
      assert (ptr_lo_nat <= 255);
      let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
      assert (FStar.UInt32.v qname_length == qname_length_nat);
      let rr_name_length = FStar.UInt32.uint_to_t rr_name_length_nat in
      assert (FStar.UInt32.v rr_name_length == rr_name_length_nat);
      let exchange_name_ptr_hi_value = FStar.UInt32.uint_to_t ptr_hi_nat in
      assert (FStar.UInt32.v exchange_name_ptr_hi_value == ptr_hi_nat);
      let exchange_name_ptr_lo_value = FStar.UInt32.uint_to_t ptr_lo_nat in
      assert (FStar.UInt32.v exchange_name_ptr_lo_value == ptr_lo_nat);
      EPR.check_dns_uncompressed_question_compressed_mx_answer_packet
        qname_length
        rr_name_length
        exchange_name_ptr_hi_value
        exchange_name_ptr_lo_value
        buffer
        len
  | None ->
      false

val validate_generated_compressed_soa_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_compressed_soa_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_compressed_soa_packet_subset_buffer buffer len bytes =
  match generated_compressed_soa_packet_fields bytes with
  | Some (mname_compressed, qname_length_nat, rr_name_length_nat, other_name_length_nat, ptr_hi_nat, ptr_lo_nat) ->
      assert (qname_length_nat > 0);
      assert (qname_length_nat <= 255);
      assert (rr_name_length_nat > 0);
      assert (rr_name_length_nat <= 255);
      assert (other_name_length_nat > 0);
      assert (other_name_length_nat <= 255);
      assert (ptr_hi_nat >= 192);
      assert (ptr_hi_nat <= 255);
      assert (ptr_lo_nat <= 255);
      let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
      assert (FStar.UInt32.v qname_length == qname_length_nat);
      let rr_name_length = FStar.UInt32.uint_to_t rr_name_length_nat in
      assert (FStar.UInt32.v rr_name_length == rr_name_length_nat);
      let other_name_length = FStar.UInt32.uint_to_t other_name_length_nat in
      assert (FStar.UInt32.v other_name_length == other_name_length_nat);
      let ptr_hi_value = FStar.UInt32.uint_to_t ptr_hi_nat in
      assert (FStar.UInt32.v ptr_hi_value == ptr_hi_nat);
      let ptr_lo_value = FStar.UInt32.uint_to_t ptr_lo_nat in
      assert (FStar.UInt32.v ptr_lo_value == ptr_lo_nat);
      if mname_compressed then
        EPR.check_dns_uncompressed_question_compressed_soa_mname_answer_packet
          qname_length
          rr_name_length
          other_name_length
          ptr_hi_value
          ptr_lo_value
          buffer
          len
      else
        EPR.check_dns_uncompressed_question_compressed_soa_rname_answer_packet
          qname_length
          rr_name_length
          other_name_length
          ptr_hi_value
          ptr_lo_value
          buffer
          len
  | None ->
      false

val validate_generated_compressed_both_soa_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_compressed_both_soa_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_compressed_both_soa_packet_subset_buffer buffer len bytes =
  match generated_compressed_both_soa_packet_fields bytes with
  | Some (qname_length_nat, rr_name_length_nat, m_ptr_hi_nat, m_ptr_lo_nat, r_ptr_hi_nat, r_ptr_lo_nat) ->
      assert (qname_length_nat > 0);
      assert (qname_length_nat <= 255);
      assert (rr_name_length_nat > 0);
      assert (rr_name_length_nat <= 255);
      assert (m_ptr_hi_nat >= 192);
      assert (m_ptr_hi_nat <= 255);
      assert (m_ptr_lo_nat <= 255);
      assert (r_ptr_hi_nat >= 192);
      assert (r_ptr_hi_nat <= 255);
      assert (r_ptr_lo_nat <= 255);
      let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
      assert (FStar.UInt32.v qname_length == qname_length_nat);
      let rr_name_length = FStar.UInt32.uint_to_t rr_name_length_nat in
      assert (FStar.UInt32.v rr_name_length == rr_name_length_nat);
      let mname_ptr_hi_value = FStar.UInt32.uint_to_t m_ptr_hi_nat in
      assert (FStar.UInt32.v mname_ptr_hi_value == m_ptr_hi_nat);
      let mname_ptr_lo_value = FStar.UInt32.uint_to_t m_ptr_lo_nat in
      assert (FStar.UInt32.v mname_ptr_lo_value == m_ptr_lo_nat);
      let rname_ptr_hi_value = FStar.UInt32.uint_to_t r_ptr_hi_nat in
      assert (FStar.UInt32.v rname_ptr_hi_value == r_ptr_hi_nat);
      let rname_ptr_lo_value = FStar.UInt32.uint_to_t r_ptr_lo_nat in
      assert (FStar.UInt32.v rname_ptr_lo_value == r_ptr_lo_nat);
      EPR.check_dns_uncompressed_question_compressed_soa_answer_packet
        qname_length
        rr_name_length
        mname_ptr_hi_value
        mname_ptr_lo_value
        rname_ptr_hi_value
        rname_ptr_lo_value
        buffer
        len
  | None ->
      false

val validate_generated_compressed_srv_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_compressed_srv_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_compressed_srv_packet_subset_buffer buffer len bytes =
  match generated_compressed_srv_packet_fields bytes with
  | Some (qname_length_nat, rr_name_length_nat, ptr_hi_nat, ptr_lo_nat) ->
      assert (qname_length_nat > 0);
      assert (qname_length_nat <= 255);
      assert (rr_name_length_nat > 0);
      assert (rr_name_length_nat <= 255);
      assert (ptr_hi_nat >= 192);
      assert (ptr_hi_nat <= 255);
      assert (ptr_lo_nat <= 255);
      let qname_length = FStar.UInt32.uint_to_t qname_length_nat in
      assert (FStar.UInt32.v qname_length == qname_length_nat);
      let rr_name_length = FStar.UInt32.uint_to_t rr_name_length_nat in
      assert (FStar.UInt32.v rr_name_length == rr_name_length_nat);
      let target_name_ptr_hi_value = FStar.UInt32.uint_to_t ptr_hi_nat in
      assert (FStar.UInt32.v target_name_ptr_hi_value == ptr_hi_nat);
      let target_name_ptr_lo_value = FStar.UInt32.uint_to_t ptr_lo_nat in
      assert (FStar.UInt32.v target_name_ptr_lo_value == ptr_lo_nat);
      EPR.check_dns_uncompressed_question_compressed_srv_answer_packet
        qname_length
        rr_name_length
        target_name_ptr_hi_value
        target_name_ptr_lo_value
        buffer
        len
  | None ->
      false

val validate_generated_edns0_opt_additional_packet_subset_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{
    L.length bytes == FStar.UInt32.v len /\
    generated_edns0_opt_additional_packet_subset_applicable bytes == true
  } ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let validate_generated_edns0_opt_additional_packet_subset_buffer buffer len bytes =
  match generated_edns0_opt_additional_packet_fields bytes with
  | Some (question_qname_length_opt, _, option_payload_length_nat) ->
      assert (option_payload_length_nat <= 65535);
      let option_payload_length = FStar.UInt32.uint_to_t option_payload_length_nat in
      assert (FStar.UInt32.v option_payload_length == option_payload_length_nat);
      begin match question_qname_length_opt with
      | Some question_qname_length_nat ->
          assert (question_qname_length_nat > 0);
          assert (question_qname_length_nat <= 255);
          let question_qname_length = FStar.UInt32.uint_to_t question_qname_length_nat in
          assert (FStar.UInt32.v question_qname_length == question_qname_length_nat);
          EPR.check_dns_uncompressed_question_opt_additional_packet
            question_qname_length
            option_payload_length
            buffer
            len
      | None ->
          EPR.check_dns_opt_additional_packet
            option_payload_length
            buffer
            len
      end
  | None ->
      false

val validate_generated_subset_gate_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  bytes:list FStar.UInt8.t{L.length bytes == FStar.UInt32.v len} ->
  Stack bool
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 result h1 -> modifies_none h0 h1 /\
      (result ==> generated_subset_applicable bytes)))

let validate_generated_subset_gate_buffer buffer len bytes =
  match select_validator bytes with
  | Some Edns0OptAdditionalPacket -> validate_generated_edns0_opt_additional_packet_subset_buffer buffer len bytes
  | Some CompressedAnswerNamePacket -> validate_generated_compressed_answer_name_packet_subset_buffer buffer len bytes
  | Some CompressedNameRdataPacket -> validate_generated_compressed_name_rdata_packet_subset_buffer buffer len bytes
  | Some CompressedMxPacket -> validate_generated_compressed_mx_packet_subset_buffer buffer len bytes
  | Some CompressedBothSoaPacket -> validate_generated_compressed_both_soa_packet_subset_buffer buffer len bytes
  | Some CompressedSoaPacket -> validate_generated_compressed_soa_packet_subset_buffer buffer len bytes
  | Some CompressedSrvPacket -> validate_generated_compressed_srv_packet_subset_buffer buffer len bytes
  | Some UncompressedQuestionTwoAAnswerPacket -> validate_generated_uncompressed_question_two_a_answer_packet_subset_buffer buffer len bytes
  | Some UncompressedQuestionAnswerPacket -> validate_generated_uncompressed_question_answer_packet_subset_buffer buffer len bytes
  | Some UncompressedQuestion -> validate_generated_uncompressed_question_subset_buffer buffer len bytes
  | None -> false

val read_buffer_range :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  pos:nat ->
  remaining:nat ->
  Stack (bytes:list FStar.UInt8.t{L.length bytes == remaining})
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      pos + remaining <= LowStar.Buffer.length buffer /\
      pos + remaining <= 4294967295))
    (ensures (fun h0 bytes h1 -> modifies_none h0 h1 /\
      bytes == sequence_bytes (LowStar.Buffer.as_seq h0 buffer) pos remaining))
    (decreases remaining)

let rec read_buffer_range buffer pos remaining =
  if remaining = 0 then
    []
  else
    let idx = FStar.UInt32.uint_to_t pos in
    assert (FStar.UInt32.v idx == pos);
    let b = LowStar.Buffer.index buffer idx in
    let rest = read_buffer_range buffer (pos + 1) (remaining - 1) in
    b :: rest

val parse_dns_packet_buffer :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  Stack (option dns_packet)
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 result h1 -> modifies_none h0 h1 /\
      (let bytes = sequence_bytes (LowStar.Buffer.as_seq h0 buffer) 0 (FStar.UInt32.v len) in
       match result with
       | Some packet -> generated_subset_applicable bytes /\
                        parse_dns_packet_bytes bytes == Some packet
       | None -> True)))

let parse_dns_packet_buffer buffer len =
  let bytes = read_buffer_range buffer 0 (FStar.UInt32.v len) in
  let generated_subset_ok = validate_generated_subset_gate_buffer buffer len bytes in
  if generated_subset_ok then
    parse_dns_packet_bytes bytes
  else
    None

val lemma_read_buffer_range_length :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  pos:nat ->
  remaining:nat ->
  Stack unit
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      pos + remaining <= LowStar.Buffer.length buffer /\
      pos + remaining <= 4294967295))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let lemma_read_buffer_range_length buffer pos remaining =
  let _bytes = read_buffer_range buffer pos remaining in
  ()

val lemma_parse_dns_packet_buffer_reads_len :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  Stack unit
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let lemma_parse_dns_packet_buffer_reads_len buffer len =
  let bytes = read_buffer_range buffer 0 (FStar.UInt32.v len) in
  assert (L.length bytes == FStar.UInt32.v len);
  ()

val lemma_parse_dns_packet_buffer_safe_prefix :
  buffer:LowStar.Buffer.buffer FStar.UInt8.t ->
  len:FStar.UInt32.t ->
  Stack unit
    (requires (fun h0 ->
      LowStar.Buffer.live h0 buffer /\
      FStar.UInt32.v len <= LowStar.Buffer.length buffer))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

let lemma_parse_dns_packet_buffer_safe_prefix buffer len =
  let _res = parse_dns_packet_buffer buffer len in
  ()
