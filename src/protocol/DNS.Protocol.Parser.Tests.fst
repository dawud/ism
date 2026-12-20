module DNS.Protocol.Parser.Tests

module L = FStar.List.Tot

open DNS.Protocol
open DNS.Protocol.ParserModel
open DNS.Protocol.Parser.EverParseBoundary
module OPT = DNS.Protocol.OPT
module RC = DNS.RCode
module SER = DNS.Protocol.Serializer

let valid_single_question_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let valid_single_question_dns_packet : dns_packet =
  {
    header = {
      id = 0x1234us;
      flags = uint16_to_flags 0x0100us;
      qdcount = 1us;
      ancount = 0us;
      nscount = 0us;
      arcount = 0us;
    };
    questions = [
      {
        qname = [];
        qtype = A;
        qclass = 1us;
      }
    ];
    answers = [];
    authorities = [];
    additionals = [];
  }

let valid_single_label_question_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x35uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x01uy; 0x61uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let valid_single_label_question_dns_packet : dns_packet =
  {
    header = {
      id = 0x1235us;
      flags = uint16_to_flags 0x0100us;
      qdcount = 1us;
      ancount = 0us;
      nscount = 0us;
      arcount = 0us;
    };
    questions = [
      {
        qname = [[0x61uy]];
        qtype = A;
        qclass = 1us;
      }
    ];
    answers = [];
    authorities = [];
    additionals = [];
  }

let valid_two_label_question_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x36uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x03uy; 0x77uy; 0x77uy; 0x77uy;
    0x07uy; 0x65uy; 0x78uy; 0x61uy; 0x6duy; 0x70uy; 0x6cuy; 0x65uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let valid_two_label_question_dns_packet : dns_packet =
  {
    header = {
      id = 0x1236us;
      flags = uint16_to_flags 0x0100us;
      qdcount = 1us;
      ancount = 0us;
      nscount = 0us;
      arcount = 0us;
    };
    questions = [
      {
        qname = [
          [0x77uy; 0x77uy; 0x77uy];
          [0x65uy; 0x78uy; 0x61uy; 0x6duy; 0x70uy; 0x6cuy; 0x65uy]
        ];
        qtype = A;
        qclass = 1us;
      }
    ];
    answers = [];
    authorities = [];
    additionals = [];
  }

let valid_three_label_question_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x37uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x03uy; 0x77uy; 0x77uy; 0x77uy;
    0x07uy; 0x65uy; 0x78uy; 0x61uy; 0x6duy; 0x70uy; 0x6cuy; 0x65uy;
    0x03uy; 0x63uy; 0x6fuy; 0x6duy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let valid_three_label_question_dns_packet : dns_packet =
  {
    header = {
      id = 0x1237us;
      flags = uint16_to_flags 0x0100us;
      qdcount = 1us;
      ancount = 0us;
      nscount = 0us;
      arcount = 0us;
    };
    questions = [
      {
        qname = [
          [0x77uy; 0x77uy; 0x77uy];
          [0x65uy; 0x78uy; 0x61uy; 0x6duy; 0x70uy; 0x6cuy; 0x65uy];
          [0x63uy; 0x6fuy; 0x6duy]
        ];
        qtype = A;
        qclass = 1us;
      }
    ];
    answers = [];
    authorities = [];
    additionals = [];
  }

let valid_single_question_dns_query_test =
  assert_norm (parse_dns_packet_bytes valid_single_question_dns_query ==
               Some valid_single_question_dns_packet)

let valid_single_label_question_dns_query_test =
  assert_norm (parse_dns_packet_bytes valid_single_label_question_dns_query ==
               Some valid_single_label_question_dns_packet)

let valid_two_label_question_dns_query_test =
  assert_norm (parse_dns_packet_bytes valid_two_label_question_dns_query ==
               Some valid_two_label_question_dns_packet)

let valid_three_label_question_dns_query_test =
  assert_norm (parse_dns_packet_bytes valid_three_label_question_dns_query ==
               Some valid_three_label_question_dns_packet)

let generated_uncompressed_question_gate_accepts_root_test =
  assert_norm (generated_uncompressed_question_subset_applicable valid_single_question_dns_query == true)

let generated_uncompressed_question_gate_accepts_single_label_test =
  assert_norm (generated_uncompressed_question_subset_applicable valid_single_label_question_dns_query == true)

let generated_uncompressed_question_gate_accepts_two_label_test =
  assert_norm (generated_uncompressed_question_subset_applicable valid_two_label_question_dns_query == true)

let generated_uncompressed_question_gate_accepts_three_label_test =
  assert_norm (generated_uncompressed_question_subset_applicable valid_three_label_question_dns_query == true)

let serialized_response_header : header =
  {
    id = 0x1234us;
    flags = uint16_to_flags 0x8180us;
    qdcount = 0us;
    ancount = 0us;
    nscount = 0us;
    arcount = 0us;
  }

let serialized_response_header_bytes_test =
  assert_norm (SER.serialize_header_bytes serialized_response_header ==
               [
                 0x12uy; 0x34uy;
                 0x81uy; 0x80uy;
                 0x00uy; 0x00uy;
                 0x00uy; 0x00uy;
                 0x00uy; 0x00uy;
                 0x00uy; 0x00uy
               ])

let serialized_empty_response_parse_packet_test =
  assert_norm (
    match parse_dns_packet_bytes (SER.serialize_header_bytes serialized_response_header) with
    | Some p ->
        p.header.id == 0x1234us /\
        p.header.flags.qr == true /\
        p.header.flags.rcode == 0us /\
        L.length p.questions == 0 /\
        L.length p.answers == 0 /\
        L.length p.additionals == 0
    | None -> false)

let minimal_noerror_response_builder_test =
  assert_norm (
    match SER.build_minimal_response_packet valid_single_question_dns_packet RC.NoError with
    | Some p ->
        p.header.id == 0x1234us /\
        p.header.flags.qr == true /\
        p.header.flags.opcode == valid_single_question_dns_packet.header.flags.opcode /\
        p.header.flags.rd == true /\
        p.header.flags.cd == false /\
        p.header.flags.rcode == 0us /\
        p.header.qdcount == 1us /\
        p.header.ancount == 0us /\
        p.header.nscount == 0us /\
        p.header.arcount == 0us /\
        p.questions == valid_single_question_dns_packet.questions /\
        p.answers == [] /\
        p.authorities == [] /\
        p.additionals == []
    | None -> false)

let minimal_servfail_response_parse_packet_test =
  assert_norm (
    match SER.serialize_minimal_response_bytes valid_single_question_dns_packet RC.ServFail with
    | Some bytes ->
        (match parse_dns_packet_bytes bytes with
         | Some p ->
             p.header.id == 0x1234us /\
             p.header.flags.qr == true /\
             p.header.flags.rcode == 2us /\
             p.header.qdcount == 1us /\
             p.header.ancount == 0us /\
             p.header.nscount == 0us /\
             p.header.arcount == 0us /\
             p.questions == valid_single_question_dns_packet.questions /\
             p.answers == [] /\
             p.authorities == [] /\
             p.additionals == []
         | None -> false)
    | None -> false)

let result_response_answer : resource_record =
  {
    name = [];
    rtype = HINFO;
    rclass = 1us;
    ttl = 60ul;
    rdlen = 0us;
    rdata = FStar.Bytes.empty_bytes;
  }

let result_success_response_builder_test =
  assert_norm (
    match SER.build_result_response_packet
            valid_single_question_dns_packet
            (RC.Success [result_response_answer]) with
    | Some p ->
        p.header.id == 0x1234us /\
        p.header.flags.qr == true /\
        p.header.flags.rcode == 0us /\
        p.header.qdcount == 1us /\
        p.header.ancount == 1us /\
        p.header.nscount == 0us /\
        p.header.arcount == 0us /\
        p.questions == valid_single_question_dns_packet.questions /\
        p.answers == [result_response_answer] /\
        p.authorities == [] /\
        p.additionals == []
    | None -> false)

let success_packet = { valid_single_question_dns_packet with
    header = { valid_single_question_dns_packet.header with
      flags = uint16_to_flags 0x8100us; ancount = 1us };
    answers = [result_response_answer] }

let success_questions = [0uy;0uy;1uy;0uy;1uy]

let success_answers = [0uy;0uy;13uy;0uy;1uy;0uy;0uy;0uy;60uy;0uy;0uy]

let result_success_response_serialize_test =
  SER.lemma_record_payload_serialization result_response_answer [];
  assert_norm (SER.serialize_resource_record_fields_bytes [] HINFO 1us 60ul [] == Some success_answers);
  assert (SER.serialize_resource_record_bytes result_response_answer == Some success_answers);
  assert (SER.serialize_resource_records_bytes success_packet.answers == Some success_answers);
  assert_norm (SER.serialize_questions_bytes success_packet.questions == Some success_questions);
  assert_norm (SER.build_result_response_packet valid_single_question_dns_packet
    (RC.Success [result_response_answer]) == Some success_packet);
  assert_norm (parse_dns_packet_bytes (L.append (SER.serialize_header_bytes success_packet.header)
    (L.append success_questions success_answers)) == Some success_packet);
  assert_norm (SER.header_counts_match success_packet);
  SER.lemma_checked_packet_serialization success_packet success_questions success_answers [] [];
  assert (Some? (SER.serialize_result_response_bytes
    valid_single_question_dns_packet (RC.Success [result_response_answer])))

let result_error_response_parse_packet_test =
  assert_norm (
    match SER.serialize_result_response_bytes
            valid_single_question_dns_packet
            (RC.Error RC.NXDomain) with
    | Some bytes ->
        (match parse_dns_packet_bytes bytes with
         | Some p ->
             p.header.id == 0x1234us /\
             p.header.flags.qr == true /\
             p.header.flags.rcode == 3us /\
             p.header.qdcount == 1us /\
             p.header.ancount == 0us /\
             p.header.nscount == 0us /\
             p.header.arcount == 0us /\
             p.questions == valid_single_question_dns_packet.questions /\
             p.answers == [] /\
             p.authorities == [] /\
             p.additionals == []
         | None -> false)
    | None -> false)

let serialized_root_question_bytes_test =
  assert_norm (
    SER.serialize_question_bytes {
      qname = [];
      qtype = A;
      qclass = 1us;
    } == Some [0x00uy; 0x00uy; 0x01uy; 0x00uy; 0x01uy])

let serialized_a_answer_bytes : list FStar.UInt8.t =
  match SER.serialize_resource_record_fields_bytes
          []
          A
          1us
          60ul
          [0x01uy; 0x02uy; 0x03uy; 0x04uy] with
  | Some bytes -> bytes
  | None -> []

let serialized_a_answer_bytes_test =
  assert_norm (serialized_a_answer_bytes ==
               [
                 0x00uy;
                 0x00uy; 0x01uy;
                 0x00uy; 0x01uy;
                 0x00uy; 0x00uy; 0x00uy; 0x3cuy;
                 0x00uy; 0x04uy;
                 0x01uy; 0x02uy; 0x03uy; 0x04uy
               ])

let serialized_a_answer_response : list FStar.UInt8.t =
  L.append
    (SER.serialize_header_bytes {
      id = 0x1234us;
      flags = uint16_to_flags 0x8180us;
      qdcount = 0us;
      ancount = 1us;
      nscount = 0us;
      arcount = 0us;
    })
    serialized_a_answer_bytes

module T = FStar.Tactics.V2
let check_payload () : T.Tac unit =
  T.compute ();
  T.l_to_r [`OPT.lemma_payload_length];
  T.trivial ()

let serialized_a_answer_parse_packet_test =
  assert (
    match parse_dns_packet_bytes serialized_a_answer_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == A /\
             rr.rdlen == 4us /\
             FStar.Bytes.length rr.rdata == 4
         | _ -> false)
    | None -> false) by (check_payload ())

let valid_two_question_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x38uy;
    0x01uy; 0x00uy;
    0x00uy; 0x02uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x1cuy;
    0x00uy; 0x01uy
  ]

let valid_two_question_parse_packet_test =
  assert_norm (
    match parse_dns_packet_bytes valid_two_question_dns_query with
    | Some p ->
        p.header.qdcount == 2us /\
        L.length p.questions == 2 /\
        L.length p.answers == 0 /\
        L.length p.authorities == 0 /\
        L.length p.additionals == 0
    | None -> false)

let valid_two_answer_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x01uy; 0x02uy; 0x03uy; 0x04uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x05uy; 0x06uy; 0x07uy; 0x08uy
  ]

let valid_two_answer_parse_packet_test =
  assert_norm (
    match parse_dns_packet_bytes valid_two_answer_dns_response with
    | Some p ->
        p.header.ancount == 2us /\
        L.length p.questions == 1 /\
        L.length p.answers == 2 /\
        L.length p.authorities == 0 /\
        L.length p.additionals == 0
    | None -> false)

let generated_two_a_answer_gate_accepts_valid_test =
  assert_norm (
    generated_uncompressed_question_two_a_answer_packet_subset_applicable
      valid_two_answer_dns_response == true)

let valid_authority_ns_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x02uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x02uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x01uy;
    0x00uy
  ]

let valid_authority_ns_parse_packet_test =
  assert_norm (
    match parse_dns_packet_bytes valid_authority_ns_dns_response with
    | Some p ->
        p.header.nscount == 1us /\
        L.length p.questions == 1 /\
        L.length p.answers == 0 /\
        L.length p.authorities == 1 /\
        L.length p.additionals == 0
    | None -> false)

let valid_nonopt_additional_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x01uy; 0x02uy; 0x03uy; 0x04uy
  ]

let valid_nonopt_additional_parse_packet_test =
  assert_norm (
    match parse_dns_packet_bytes valid_nonopt_additional_dns_response with
    | Some p ->
        p.header.arcount == 1us /\
        L.length p.questions == 1 /\
        L.length p.answers == 0 /\
        L.length p.authorities == 0 /\
        L.length p.additionals == 1
    | None -> false)

let serialized_padding_opt_response_header : header =
  {
    id = 0x1234us;
    flags = uint16_to_flags 0x8180us;
    qdcount = 0us;
    ancount = 0us;
    nscount = 0us;
    arcount = 1us;
  }

let serialized_padding_opt_response_bytes : list FStar.UInt8.t =
  let flags:OPT.opt_flags = { do_bit = false; z = 0us } in
  match SER.serialize_response_with_opt_payload
          serialized_padding_opt_response_header
          1232us
          0uy
          0uy
          flags
          (OPT.serialize_padding_option_bytes 4us) with
  | Some bytes -> bytes
  | None -> []

let serialized_padding_opt_response_bytes_test =
  assert_norm (serialized_padding_opt_response_bytes ==
               [
                 0x12uy; 0x34uy;
                 0x81uy; 0x80uy;
                 0x00uy; 0x00uy;
                 0x00uy; 0x00uy;
                 0x00uy; 0x00uy;
                 0x00uy; 0x01uy;
                 0x00uy;
                 0x00uy; 0x29uy;
                 0x04uy; 0xd0uy;
                 0x00uy; 0x00uy; 0x00uy; 0x00uy;
                 0x00uy; 0x08uy;
                 0x00uy; 0x0cuy;
                 0x00uy; 0x04uy;
                 0x00uy; 0x00uy; 0x00uy; 0x00uy
               ])

let serialized_padding_opt_response_parse_packet_test =
  assert (
    match parse_dns_packet_bytes serialized_padding_opt_response_bytes with
    | Some p ->
        L.length p.additionals == 1 /\
        (match p.additionals with
         | rr :: [] ->
             rr.rtype == OPT /\
             rr.rdlen == 8us /\
             FStar.Bytes.length rr.rdata == 8
         | _ -> false)
    | None -> false) by (check_payload ())

let serialized_single_question_packet_bytes : list FStar.UInt8.t =
  match SER.serialize_dns_packet_bytes valid_single_question_dns_packet with
  | Some bytes -> bytes
  | None -> []

let serialized_single_question_packet_bytes_test =
  assert_norm (serialized_single_question_packet_bytes == valid_single_question_dns_query)

let serialized_single_question_packet_roundtrip_test =
  assert_norm (parse_dns_packet_bytes serialized_single_question_packet_bytes ==
               Some valid_single_question_dns_packet)

let serialized_unknown_answer_packet : dns_packet =
  {
    header = {
      id = 0x1234us;
      flags = uint16_to_flags 0x8180us;
      qdcount = 0us;
      ancount = 1us;
      nscount = 0us;
      arcount = 0us;
    };
    questions = [];
    answers = [
      {
        name = [];
        rtype = UNKNOWN 65000us;
        rclass = 1us;
        ttl = 60ul;
        rdlen = 0us;
        rdata = FStar.Bytes.empty_bytes;
      }
    ];
    authorities = [];
    additionals = [];
  }

let unknown_answer_wire = [0uy;0xfduy;0xe8uy;0uy;1uy;0uy;0uy;0uy;60uy;0uy;0uy]

let serialized_unknown_answer_packet_serialize_test =
  let rr = L.hd serialized_unknown_answer_packet.answers in
  SER.lemma_record_payload_serialization rr [];
  assert_norm (SER.serialize_resource_record_fields_bytes [] (UNKNOWN 65000us) 1us 60ul [] == Some unknown_answer_wire);
  assert (SER.serialize_resource_record_bytes rr == Some unknown_answer_wire);
  assert_norm (L.append unknown_answer_wire [] == unknown_answer_wire);
  assert (SER.serialize_resource_records_bytes serialized_unknown_answer_packet.answers == Some unknown_answer_wire);
  assert_norm (parse_dns_packet_bytes (L.append (SER.serialize_header_bytes serialized_unknown_answer_packet.header) unknown_answer_wire) == Some serialized_unknown_answer_packet);
  assert_norm (SER.header_counts_match serialized_unknown_answer_packet);
  SER.lemma_checked_packet_serialization serialized_unknown_answer_packet [] unknown_answer_wire [] [];
  assert (Some? (SER.serialize_dns_packet_bytes serialized_unknown_answer_packet))

let serialized_padding_opt_packet : dns_packet =
  {
    header = serialized_padding_opt_response_header;
    questions = [];
    answers = [];
    authorities = [];
    additionals = [
      {
        name = [];
        rtype = OPT;
        rclass = 1232us;
        ttl = 0ul;
        rdlen = 0us;
        rdata = FStar.Bytes.empty_bytes;
      }
    ];
  }

let empty_opt_wire = [0uy;0uy;41uy;4uy;0xd0uy;0uy;0uy;0uy;0uy;0uy;0uy]

let serialized_empty_opt_packet_serialize_test =
  let rr = L.hd serialized_padding_opt_packet.additionals in
  SER.lemma_record_payload_serialization rr [];
  assert_norm (SER.serialize_resource_record_fields_bytes [] OPT 1232us 0ul [] == Some empty_opt_wire);
  assert (SER.serialize_resource_record_bytes rr == Some empty_opt_wire);
  assert_norm (L.append empty_opt_wire [] == empty_opt_wire);
  assert (SER.serialize_resource_records_bytes serialized_padding_opt_packet.additionals == Some empty_opt_wire);
  assert_norm (parse_dns_packet_bytes (L.append (SER.serialize_header_bytes serialized_padding_opt_packet.header) empty_opt_wire) == Some serialized_padding_opt_packet);
  assert_norm (SER.header_counts_match serialized_padding_opt_packet);
  SER.lemma_checked_packet_serialization serialized_padding_opt_packet [] [] [] empty_opt_wire;
  assert (Some? (SER.serialize_dns_packet_bytes serialized_padding_opt_packet))

let mismatched_count_packet : dns_packet =
  {
    header = {
      id = 0x1234us;
      flags = uint16_to_flags 0x8180us;
      qdcount = 1us;
      ancount = 0us;
      nscount = 0us;
      arcount = 0us;
    };
    questions = [];
    answers = [];
    authorities = [];
    additionals = [];
  }

let mismatched_count_packet_serialize_test =
  assert_norm (SER.serialize_dns_packet_bytes mismatched_count_packet == None)

let truncated_dns_header : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy
  ]

let truncated_dns_header_parse_header_test =
  assert_norm (parse_header_bytes truncated_dns_header == None)

let truncated_dns_header_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_dns_header == None)

let truncated_qname_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x03uy; 0x77uy; 0x77uy
  ]

let truncated_qname_parse_question_test =
  assert_norm (parse_question_bytes [0x03uy; 0x77uy; 0x77uy] == None)

let truncated_qname_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_qname_dns_query == None)

let invalid_label_length_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x40uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let invalid_label_length_parse_question_test =
  assert_norm (parse_question_bytes [0x40uy; 0x00uy; 0x01uy; 0x00uy; 0x01uy] == None)

let invalid_label_length_parse_packet_test =
  assert_norm (parse_dns_packet_bytes invalid_label_length_dns_query == None)

let trailing_bytes_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0xffuy
  ]

let trailing_bytes_parse_packet_test =
  assert_norm (parse_dns_packet_bytes trailing_bytes_dns_query == None)

let nonzero_answer_count_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let nonzero_answer_count_parse_packet_test =
  assert_norm (parse_dns_packet_bytes nonzero_answer_count_dns_query == None)

let nonzero_authority_count_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let nonzero_authority_count_parse_packet_test =
  assert_norm (parse_dns_packet_bytes nonzero_authority_count_dns_query == None)

let nonzero_additional_count_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let nonzero_additional_count_parse_packet_test =
  assert_norm (parse_dns_packet_bytes nonzero_additional_count_dns_query == None)

let unknown_qtype_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0xffuy; 0xfeuy;
    0x00uy; 0x01uy
  ]

let unknown_qtype_dns_packet : dns_packet =
  {
    header = {
      id = 0x1234us;
      flags = uint16_to_flags 0x0100us;
      qdcount = 1us;
      ancount = 0us;
      nscount = 0us;
      arcount = 0us;
    };
    questions = [
      {
        qname = [];
        qtype = UNKNOWN 0xfffeus;
        qclass = 1us;
      }
    ];
    answers = [];
    authorities = [];
    additionals = [];
  }

let unknown_qtype_parse_packet_test =
  assert_norm (parse_dns_packet_bytes unknown_qtype_dns_query ==
               Some unknown_qtype_dns_packet)

let malformed_compression_pointer_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0xc0uy; 0x0cuy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy
  ]

let malformed_compression_pointer_parse_question_test =
  assert_norm (parse_question_bytes [0xc0uy; 0x0cuy; 0x00uy; 0x01uy; 0x00uy; 0x01uy] == None)

let malformed_compression_pointer_parse_packet_test =
  assert_norm (parse_dns_packet_bytes malformed_compression_pointer_dns_query == None)

let valid_single_answer_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x01uy; 0x02uy; 0x03uy; 0x04uy
  ]

let valid_single_answer_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_single_answer_dns_response with
    | Some p ->
        p.header.ancount == 1us /\
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == A /\
             rr.rclass == 1us /\
             rr.ttl == 60ul /\
             rr.rdlen == 4us /\
             FStar.Bytes.length rr.rdata == 4
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_single_answer_rr_gate_accepts_valid_single_answer_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      valid_single_answer_dns_response == true)

let valid_compressed_answer_name_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0xc0uy; 0x0cuy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x01uy; 0x02uy; 0x03uy; 0x04uy
  ]

let valid_compressed_answer_name_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_compressed_answer_name_dns_response with
    | Some p ->
        p.header.ancount == 1us /\
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.name == [] /\
             rr.rtype == A /\
             rr.rdlen == 4us /\
             FStar.Bytes.length rr.rdata == 4
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_answer_name_gate_accepts_valid_test =
  assert_norm (
    generated_compressed_answer_name_packet_subset_applicable
      valid_compressed_answer_name_dns_response == true)

let valid_compressed_answer_name_suffix_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x01uy; 0x61uy;
    0x01uy; 0x62uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0xc0uy; 0x0euy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x01uy; 0x02uy; 0x03uy; 0x04uy
  ]

let valid_compressed_answer_name_suffix_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_compressed_answer_name_suffix_dns_response with
    | Some p ->
        p.header.ancount == 1us /\
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.name == [[0x62uy]] /\
             rr.rtype == A /\
             rr.rdlen == 4us /\
             FStar.Bytes.length rr.rdata == 4
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_answer_name_gate_accepts_suffix_pointer_test =
  assert_norm (
    generated_compressed_answer_name_packet_subset_applicable
      valid_compressed_answer_name_suffix_dns_response == true)

let self_loop_compressed_answer_name_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0xc0uy; 0x11uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x01uy; 0x02uy; 0x03uy; 0x04uy
  ]

let self_loop_compressed_answer_name_parse_packet_test =
  assert_norm (parse_dns_packet_bytes self_loop_compressed_answer_name_dns_response == None)

let generated_compressed_answer_name_gate_skips_self_loop_test =
  assert_norm (
    generated_compressed_answer_name_packet_subset_applicable
      self_loop_compressed_answer_name_dns_response == false)

let out_of_range_compressed_answer_name_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0xc0uy; 0xffuy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x01uy; 0x02uy; 0x03uy; 0x04uy
  ]

let out_of_range_compressed_answer_name_parse_packet_test =
  assert_norm (parse_dns_packet_bytes out_of_range_compressed_answer_name_dns_response == None)

let generated_compressed_answer_name_gate_skips_out_of_range_test =
  assert_norm (
    generated_compressed_answer_name_packet_subset_applicable
      out_of_range_compressed_answer_name_dns_response == false)

let valid_aaaa_answer_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x1cuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x1cuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x10uy;
    0x20uy; 0x01uy; 0x0duy; 0xb8uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy
  ]

let valid_aaaa_answer_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_aaaa_answer_dns_response with
    | Some p ->
        p.header.ancount == 1us /\
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == AAAA /\
             rr.rclass == 1us /\
             rr.ttl == 60ul /\
             rr.rdlen == 16us /\
             FStar.Bytes.length rr.rdata == 16
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_aaaa_answer_gate_accepts_valid_aaaa_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      valid_aaaa_answer_dns_response == true)

let truncated_rr_header_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy
  ]

let truncated_rr_header_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_rr_header_dns_response == None)

let truncated_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x01uy; 0x02uy
  ]

let truncated_rdata_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_rdata_dns_response == None)

let unknown_rr_type_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0xffuy; 0xfeuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0xabuy; 0xcduy
  ]

let unknown_rr_type_parse_packet_test =
  assert (
    match parse_dns_packet_bytes unknown_rr_type_dns_response with
    | Some p ->
        L.length p.questions == 0 /\
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == UNKNOWN 0xfffeus /\
             rr.rdlen == 2us /\
             FStar.Bytes.length rr.rdata == 2
         | _ -> false)
    | None -> false) by (check_payload ())

let invalid_a_rdata_length_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x03uy;
    0x01uy; 0x02uy; 0x03uy
  ]

let invalid_a_rdata_length_parse_packet_test =
  assert_norm (parse_dns_packet_bytes invalid_a_rdata_length_dns_response == None)

let invalid_aaaa_rdata_length_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x1cuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x1cuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x20uy; 0x01uy; 0x0duy; 0xb8uy
  ]

let invalid_aaaa_rdata_length_parse_packet_test =
  assert_norm (parse_dns_packet_bytes invalid_aaaa_rdata_length_dns_response == None)

let generated_a_answer_gate_covers_invalid_length_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      invalid_a_rdata_length_dns_response == true)

let generated_aaaa_answer_gate_covers_invalid_length_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      invalid_aaaa_rdata_length_dns_response == true)

let valid_edns0_opt_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x29uy;
    0x04uy; 0xd0uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy;
    0x00uy; 0x00uy
  ]

let valid_edns0_opt_parse_packet_test =
  assert_norm (
    match parse_dns_packet_bytes valid_edns0_opt_dns_query with
    | Some p ->
        p.header.arcount == 1us /\
        L.length p.additionals == 1 /\
        (match p.additionals with
         | rr :: [] ->
             rr.name == [] /\
             rr.rtype == OPT /\
             rr.rclass == 1232us /\
             rr.ttl == 0ul /\
             rr.rdlen == 0us /\
             FStar.Bytes.length rr.rdata == 0
         | _ -> false)
    | None -> false)

let generated_edns0_opt_gate_accepts_valid_opt_test =
  assert_norm (
    generated_edns0_opt_additional_packet_subset_applicable
      valid_edns0_opt_dns_query == true)

let nonroot_edns0_opt_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x01uy; 0x78uy; 0x00uy;
    0x00uy; 0x29uy;
    0x04uy; 0xd0uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy;
    0x00uy; 0x00uy
  ]

let nonroot_edns0_opt_parse_packet_test =
  assert_norm (parse_dns_packet_bytes nonroot_edns0_opt_dns_query == None)

let generated_edns0_opt_gate_covers_nonroot_opt_rejection_test =
  assert_norm (
    generated_edns0_opt_additional_packet_subset_applicable
      nonroot_edns0_opt_dns_query == true)

let unsupported_edns_version_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x29uy;
    0x04uy; 0xd0uy;
    0x00uy; 0x01uy; 0x00uy; 0x00uy;
    0x00uy; 0x00uy
  ]

let unsupported_edns_version_parse_packet_test =
  assert_norm (parse_dns_packet_bytes unsupported_edns_version_dns_query == None)

let generated_edns0_opt_gate_covers_unsupported_version_test =
  assert_norm (
    generated_edns0_opt_additional_packet_subset_applicable
      unsupported_edns_version_dns_query == true)

let edns0_padding_option_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x29uy;
    0x04uy; 0xd0uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy;
    0x00uy; 0x08uy;
    0x00uy; 0x0cuy;
    0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy
  ]

let edns0_padding_option_parse_packet_test =
  assert (
    match parse_dns_packet_bytes edns0_padding_option_dns_query with
    | Some p ->
        L.length p.additionals == 1 /\
        (match p.additionals with
         | rr :: [] ->
             rr.rtype == OPT /\
             rr.rdlen == 8us /\
             FStar.Bytes.length rr.rdata == 8
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_edns0_opt_gate_accepts_padding_option_test =
  assert_norm (
    generated_edns0_opt_additional_packet_subset_applicable
      edns0_padding_option_dns_query == true)

let edns0_unknown_option_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x29uy;
    0x04uy; 0xd0uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy;
    0x00uy; 0x06uy;
    0xfduy; 0xe8uy;
    0x00uy; 0x02uy;
    0xabuy; 0xcduy
  ]

let edns0_unknown_option_parse_packet_test =
  assert_norm (match parse_dns_packet_bytes edns0_unknown_option_dns_query with
               | Some _ -> true
               | None -> false)

let generated_edns0_opt_gate_accepts_unknown_option_test =
  assert_norm (
    generated_edns0_opt_additional_packet_subset_applicable
      edns0_unknown_option_dns_query == true)

let edns0_unknown_option_preserved_test =
  assert (
    match OPT.parse_edns_options_bytes 6 [0xfduy; 0xe8uy; 0x00uy; 0x02uy; 0xabuy; 0xcduy] with
    | Some (opt :: []) ->
        opt.code == 65000us /\
        opt.len == 2us /\
        FStar.Bytes.length opt.data == 2
    | _ -> false) by (check_payload ())

let serialized_unknown_edns_option_bytes : list FStar.UInt8.t =
  let opt:OPT.edns_option = {
    code = 65000us;
    len = 0us;
    data = FStar.Bytes.empty_bytes;
  } in
  OPT.serialize_edns_option_bytes opt

let serialized_unknown_edns_option_bytes_test =
  assert_norm (serialized_unknown_edns_option_bytes ==
               [0xfduy; 0xe8uy; 0x00uy; 0x00uy])

let serialized_unknown_edns_option_roundtrip_test =
  assert_norm (serialized_unknown_edns_option_bytes == [0xfduy; 0xe8uy; 0uy; 0uy]);
  assert (
    match OPT.parse_edns_options_bytes 4 [0xfduy; 0xe8uy; 0uy; 0uy] with
    | Some (opt :: []) ->
        opt.code == 65000us /\
        opt.len == 0us /\
        FStar.Bytes.length opt.data == 0
    | _ -> false) by (check_payload ());
  assert (OPT.parse_edns_options_bytes 4 serialized_unknown_edns_option_bytes ==
          OPT.parse_edns_options_bytes 4 [0xfduy; 0xe8uy; 0uy; 0uy])

let serialized_padding_option_for_block_bytes : list FStar.UInt8.t =
  match OPT.serialize_padding_option_for_block 10ul 16ul with
  | Some bytes -> bytes
  | None -> []

let serialized_padding_option_for_block_test =
  assert_norm (serialized_padding_option_for_block_bytes ==
               [0x00uy; 0x0cuy; 0x00uy; 0x02uy; 0x00uy; 0x00uy])

let serialized_padding_option_zero_block_test =
  assert_norm (OPT.serialize_padding_option_for_block 10ul 0ul == Some [])

let serialized_padding_opt_payload : list FStar.UInt8.t =
  OPT.serialize_padding_option_bytes 4us

let serialized_padding_opt_rr_bytes : list FStar.UInt8.t =
  let flags:OPT.opt_flags = { do_bit = false; z = 0us } in
  match OPT.serialize_opt_rr_bytes_with_payload
          1232us
          0uy
          0uy
          flags
          serialized_padding_opt_payload with
  | Some bytes -> bytes
  | None -> []

let serialized_padding_opt_rr_bytes_test =
  assert_norm (serialized_padding_opt_rr_bytes ==
               [
                 0x00uy;
                 0x00uy; 0x29uy;
                 0x04uy; 0xd0uy;
                 0x00uy; 0x00uy; 0x00uy; 0x00uy;
                 0x00uy; 0x08uy;
                 0x00uy; 0x0cuy;
                 0x00uy; 0x04uy;
                 0x00uy; 0x00uy; 0x00uy; 0x00uy
               ])

let serialized_padding_opt_dns_query : list FStar.UInt8.t =
  L.append [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy
  ] serialized_padding_opt_rr_bytes

let serialized_padding_opt_parse_packet_test =
  assert (
    match parse_dns_packet_bytes serialized_padding_opt_dns_query with
    | Some p ->
        L.length p.additionals == 1 /\
        (match p.additionals with
         | rr :: [] ->
             rr.rtype == OPT /\
             rr.rdlen == 8us /\
             FStar.Bytes.length rr.rdata == 8
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_edns0_opt_gate_accepts_serialized_padding_test =
  assert_norm (
    generated_edns0_opt_additional_packet_subset_applicable
      serialized_padding_opt_dns_query == true)

let truncated_edns_option_header_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x29uy;
    0x04uy; 0xd0uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy;
    0x00uy; 0x03uy;
    0x00uy; 0x0cuy; 0x00uy
  ]

let truncated_edns_option_header_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_edns_option_header_dns_query == None)

let generated_edns0_opt_gate_covers_truncated_option_header_test =
  assert_norm (
    generated_edns0_opt_additional_packet_subset_applicable
      truncated_edns_option_header_dns_query == true)

let truncated_edns_option_data_dns_query : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x01uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x29uy;
    0x04uy; 0xd0uy;
    0x00uy; 0x00uy; 0x00uy; 0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x0cuy;
    0x00uy; 0x04uy;
    0x00uy; 0x00uy
  ]

let truncated_edns_option_data_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_edns_option_data_dns_query == None)

let generated_edns0_opt_gate_covers_truncated_option_data_test =
  assert_norm (
    generated_edns0_opt_additional_packet_subset_applicable
      truncated_edns_option_data_dns_query == true)

let valid_cname_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x07uy;
    0x05uy; 0x61uy; 0x6cuy; 0x69uy; 0x61uy; 0x73uy; 0x00uy
  ]

let valid_cname_rdata_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_cname_rdata_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == CNAME /\
             rr.rdlen == 7us /\
             FStar.Bytes.length rr.rdata == 7
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_name_rdata_answer_gate_accepts_valid_cname_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      valid_cname_rdata_dns_response == true)

let truncated_name_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x03uy;
    0x05uy; 0x61uy; 0x6cuy
  ]

let truncated_name_rdata_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_name_rdata_dns_response == None)

let generated_name_rdata_answer_gate_skips_truncated_name_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      truncated_name_rdata_dns_response == false)

let trailing_name_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x02uy;
    0x00uy; 0xffuy
  ]

let trailing_name_rdata_parse_packet_test =
  assert_norm (parse_dns_packet_bytes trailing_name_rdata_dns_response == None)

let generated_name_rdata_answer_gate_covers_trailing_name_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      trailing_name_rdata_dns_response == true)

let compressed_name_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x02uy;
    0xc0uy; 0x0cuy
  ]

let compressed_name_rdata_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_name_rdata_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == CNAME /\
             rr.rdlen == 2us /\
             FStar.Bytes.length rr.rdata == 2
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_name_rdata_answer_gate_skips_compressed_name_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      compressed_name_rdata_dns_response == false)

let generated_compressed_name_rdata_gate_accepts_cname_test =
  assert_norm (
    generated_compressed_name_rdata_packet_subset_applicable
      compressed_name_rdata_dns_response == true)

let compressed_name_rdata_suffix_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x01uy; 0x61uy;
    0x01uy; 0x62uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x02uy;
    0xc0uy; 0x0euy
  ]

let compressed_name_rdata_suffix_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_name_rdata_suffix_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == CNAME /\
             rr.rdlen == 2us /\
             FStar.Bytes.length rr.rdata == 2
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_name_rdata_gate_accepts_suffix_pointer_test =
  assert_norm (
    generated_compressed_name_rdata_packet_subset_applicable
      compressed_name_rdata_suffix_dns_response == true)

let self_loop_compressed_name_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x02uy;
    0xc0uy; 0x1cuy
  ]

let self_loop_compressed_name_rdata_parse_packet_test =
  assert_norm (parse_dns_packet_bytes self_loop_compressed_name_rdata_dns_response == None)

let generated_compressed_name_rdata_gate_skips_self_loop_test =
  assert_norm (
    generated_compressed_name_rdata_packet_subset_applicable
      self_loop_compressed_name_rdata_dns_response == false)

let out_of_range_compressed_name_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x02uy;
    0xc0uy; 0xffuy
  ]

let out_of_range_compressed_name_rdata_parse_packet_test =
  assert_norm (parse_dns_packet_bytes out_of_range_compressed_name_rdata_dns_response == None)

let generated_compressed_name_rdata_gate_skips_out_of_range_test =
  assert_norm (
    generated_compressed_name_rdata_packet_subset_applicable
      out_of_range_compressed_name_rdata_dns_response == false)

let valid_mx_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x08uy;
    0x00uy; 0x0auy;
    0x04uy; 0x6duy; 0x61uy; 0x69uy; 0x6cuy; 0x00uy
  ]

let valid_mx_rdata_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_mx_rdata_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == MX /\
             rr.rdlen == 8us /\
             FStar.Bytes.length rr.rdata == 8
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_mx_answer_gate_accepts_valid_mx_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      valid_mx_rdata_dns_response == true)

let truncated_mx_preference_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x01uy;
    0x00uy
  ]

let truncated_mx_preference_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_mx_preference_dns_response == None)

let generated_mx_answer_gate_covers_truncated_preference_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      truncated_mx_preference_dns_response == true)

let truncated_mx_exchange_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x05uy;
    0x00uy; 0x0auy;
    0x04uy; 0x6duy; 0x61uy
  ]

let truncated_mx_exchange_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_mx_exchange_dns_response == None)

let generated_mx_answer_gate_covers_truncated_exchange_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      truncated_mx_exchange_dns_response == true)

let trailing_mx_exchange_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x00uy; 0x0auy;
    0x00uy; 0xffuy
  ]

let trailing_mx_exchange_parse_packet_test =
  assert_norm (parse_dns_packet_bytes trailing_mx_exchange_dns_response == None)

let generated_mx_answer_gate_covers_trailing_exchange_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      trailing_mx_exchange_dns_response == true)

let compressed_mx_exchange_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x00uy; 0x0auy;
    0xc0uy; 0x0cuy
  ]

let compressed_mx_exchange_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_mx_exchange_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == MX /\
             rr.rdlen == 4us /\
             FStar.Bytes.length rr.rdata == 4
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_mx_answer_gate_skips_compressed_exchange_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      compressed_mx_exchange_dns_response == false)

let generated_compressed_mx_gate_accepts_exchange_test =
  assert_norm (
    generated_compressed_mx_packet_subset_applicable
      compressed_mx_exchange_dns_response == true)

let compressed_mx_exchange_suffix_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x01uy; 0x61uy;
    0x01uy; 0x62uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x00uy; 0x0auy;
    0xc0uy; 0x0euy
  ]

let compressed_mx_exchange_suffix_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_mx_exchange_suffix_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == MX /\
             rr.rdlen == 4us /\
             FStar.Bytes.length rr.rdata == 4
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_mx_gate_accepts_suffix_pointer_test =
  assert_norm (
    generated_compressed_mx_packet_subset_applicable
      compressed_mx_exchange_suffix_dns_response == true)

let self_loop_compressed_mx_exchange_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x00uy; 0x0auy;
    0xc0uy; 0x1euy
  ]

let self_loop_compressed_mx_exchange_parse_packet_test =
  assert_norm (parse_dns_packet_bytes self_loop_compressed_mx_exchange_dns_response == None)

let generated_compressed_mx_gate_skips_self_loop_test =
  assert_norm (
    generated_compressed_mx_packet_subset_applicable
      self_loop_compressed_mx_exchange_dns_response == false)

let out_of_range_compressed_mx_exchange_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x0fuy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x00uy; 0x0auy;
    0xc0uy; 0xffuy
  ]

let out_of_range_compressed_mx_exchange_parse_packet_test =
  assert_norm (parse_dns_packet_bytes out_of_range_compressed_mx_exchange_dns_response == None)

let generated_compressed_mx_gate_skips_out_of_range_test =
  assert_norm (
    generated_compressed_mx_packet_subset_applicable
      out_of_range_compressed_mx_exchange_dns_response == false)

let valid_soa_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x1euy;
    0x02uy; 0x6euy; 0x73uy; 0x00uy;
    0x04uy; 0x68uy; 0x6fuy; 0x73uy; 0x74uy; 0x00uy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let valid_soa_rdata_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_soa_rdata_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SOA /\
             rr.rdlen == 30us /\
             FStar.Bytes.length rr.rdata == 30
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_soa_answer_gate_accepts_valid_soa_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      valid_soa_rdata_dns_response == true)

let truncated_soa_mname_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x03uy;
    0x02uy; 0x6euy; 0x73uy
  ]

let truncated_soa_mname_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_soa_mname_dns_response == None)

let generated_soa_answer_gate_covers_truncated_mname_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      truncated_soa_mname_dns_response == true)

let trailing_soa_timers_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x17uy;
    0x00uy;
    0x00uy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy;
    0xffuy
  ]

let trailing_soa_timers_parse_packet_test =
  assert_norm (parse_dns_packet_bytes trailing_soa_timers_dns_response == None)

let generated_soa_answer_gate_covers_trailing_timers_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      trailing_soa_timers_dns_response == true)

let compressed_soa_mname_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x17uy;
    0xc0uy; 0x0cuy;
    0x00uy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let compressed_soa_mname_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_soa_mname_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SOA /\
             rr.rdlen == 23us /\
             FStar.Bytes.length rr.rdata == 23
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_soa_answer_gate_skips_compressed_mname_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      compressed_soa_mname_dns_response == false)

let generated_compressed_soa_gate_accepts_mname_test =
  assert_norm (
    generated_compressed_soa_packet_subset_applicable
      compressed_soa_mname_dns_response == true)

let compressed_soa_rname_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x17uy;
    0x00uy;
    0xc0uy; 0x0cuy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let compressed_soa_rname_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_soa_rname_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SOA /\
             rr.rdlen == 23us /\
             FStar.Bytes.length rr.rdata == 23
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_soa_answer_gate_skips_compressed_rname_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      compressed_soa_rname_dns_response == false)

let generated_compressed_soa_gate_accepts_rname_test =
  assert_norm (
    generated_compressed_soa_packet_subset_applicable
      compressed_soa_rname_dns_response == true)

let compressed_soa_mname_suffix_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x01uy; 0x61uy;
    0x01uy; 0x62uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x17uy;
    0xc0uy; 0x0euy;
    0x00uy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let compressed_soa_mname_suffix_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_soa_mname_suffix_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SOA /\
             rr.rdlen == 23us /\
             FStar.Bytes.length rr.rdata == 23
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_soa_gate_accepts_mname_suffix_pointer_test =
  assert_norm (
    generated_compressed_soa_packet_subset_applicable
      compressed_soa_mname_suffix_dns_response == true)

let compressed_soa_rname_suffix_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x01uy; 0x61uy;
    0x01uy; 0x62uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x17uy;
    0x00uy;
    0xc0uy; 0x0euy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let compressed_soa_rname_suffix_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_soa_rname_suffix_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SOA /\
             rr.rdlen == 23us /\
             FStar.Bytes.length rr.rdata == 23
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_soa_gate_accepts_rname_suffix_pointer_test =
  assert_norm (
    generated_compressed_soa_packet_subset_applicable
      compressed_soa_rname_suffix_dns_response == true)

let compressed_both_soa_names_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x18uy;
    0xc0uy; 0x0cuy;
    0xc0uy; 0x0cuy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let compressed_both_soa_names_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_both_soa_names_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SOA /\
             rr.rdlen == 24us /\
             FStar.Bytes.length rr.rdata == 24
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_soa_gate_skips_both_names_test =
  assert_norm (
    generated_compressed_soa_packet_subset_applicable
      compressed_both_soa_names_dns_response == false)

let generated_compressed_both_soa_gate_accepts_names_test =
  assert_norm (
    generated_compressed_both_soa_packet_subset_applicable
      compressed_both_soa_names_dns_response == true)

let compressed_both_soa_names_suffix_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x01uy; 0x61uy;
    0x01uy; 0x62uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x18uy;
    0xc0uy; 0x0euy;
    0xc0uy; 0x0euy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let compressed_both_soa_names_suffix_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_both_soa_names_suffix_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SOA /\
             rr.rdlen == 24us /\
             FStar.Bytes.length rr.rdata == 24
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_both_soa_gate_accepts_suffix_pointers_test =
  assert_norm (
    generated_compressed_both_soa_packet_subset_applicable
      compressed_both_soa_names_suffix_dns_response == true)

let self_loop_compressed_soa_mname_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x17uy;
    0xc0uy; 0x1cuy;
    0x00uy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let self_loop_compressed_soa_mname_parse_packet_test =
  assert_norm (parse_dns_packet_bytes self_loop_compressed_soa_mname_dns_response == None)

let generated_compressed_soa_gate_skips_self_loop_mname_test =
  assert_norm (
    generated_compressed_soa_packet_subset_applicable
      self_loop_compressed_soa_mname_dns_response == false)

let self_loop_compressed_soa_rname_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x17uy;
    0x00uy;
    0xc0uy; 0x1duy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let self_loop_compressed_soa_rname_parse_packet_test =
  assert_norm (parse_dns_packet_bytes self_loop_compressed_soa_rname_dns_response == None)

let generated_compressed_soa_gate_skips_self_loop_rname_test =
  assert_norm (
    generated_compressed_soa_packet_subset_applicable
      self_loop_compressed_soa_rname_dns_response == false)

let out_of_range_compressed_soa_name_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x17uy;
    0xc0uy; 0xffuy;
    0x00uy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let out_of_range_compressed_soa_name_parse_packet_test =
  assert_norm (parse_dns_packet_bytes out_of_range_compressed_soa_name_dns_response == None)

let generated_compressed_soa_gate_skips_out_of_range_test =
  assert_norm (
    generated_compressed_soa_packet_subset_applicable
      out_of_range_compressed_soa_name_dns_response == false)

let out_of_range_compressed_both_soa_names_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x06uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x18uy;
    0xc0uy; 0x0cuy;
    0xc0uy; 0xffuy;
    0x00uy; 0x00uy; 0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x02uy;
    0x00uy; 0x00uy; 0x00uy; 0x03uy;
    0x00uy; 0x00uy; 0x00uy; 0x04uy;
    0x00uy; 0x00uy; 0x00uy; 0x05uy
  ]

let out_of_range_compressed_both_soa_names_parse_packet_test =
  assert_norm (parse_dns_packet_bytes out_of_range_compressed_both_soa_names_dns_response == None)

let generated_compressed_both_soa_gate_skips_out_of_range_test =
  assert_norm (
    generated_compressed_both_soa_packet_subset_applicable
      out_of_range_compressed_both_soa_names_dns_response == false)

let valid_txt_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x10uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x10uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x08uy;
    0x03uy; 0x66uy; 0x6fuy; 0x6fuy;
    0x03uy; 0x62uy; 0x61uy; 0x72uy
  ]

let valid_txt_rdata_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_txt_rdata_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == TXT /\
             rr.rdlen == 8us /\
             FStar.Bytes.length rr.rdata == 8
         | _ -> false)
    | None -> false) by (check_payload ())

let empty_txt_string_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x10uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x10uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x01uy;
    0x00uy
  ]

let empty_txt_string_rdata_parse_packet_test =
  assert (
    match parse_dns_packet_bytes empty_txt_string_rdata_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == TXT /\
             rr.rdlen == 1us /\
             FStar.Bytes.length rr.rdata == 1
         | _ -> false)
    | None -> false) by (check_payload ())

let zero_length_txt_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x10uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x10uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x00uy
  ]

let zero_length_txt_rdata_parse_packet_test =
  assert_norm (parse_dns_packet_bytes zero_length_txt_rdata_dns_response == None)

let truncated_txt_string_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x10uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x10uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x04uy;
    0x05uy; 0x66uy; 0x6fuy; 0x6fuy
  ]

let truncated_txt_string_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_txt_string_dns_response == None)

let generated_txt_answer_gate_accepts_valid_txt_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      valid_txt_rdata_dns_response == true)

let generated_txt_answer_gate_accepts_empty_string_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      empty_txt_string_rdata_dns_response == true)

let generated_txt_answer_gate_covers_zero_length_rdata_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      zero_length_txt_rdata_dns_response == true)

let generated_txt_answer_gate_covers_truncated_string_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      truncated_txt_string_dns_response == true)

let valid_srv_rdata_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x0buy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x01uy; 0xbbuy;
    0x03uy; 0x73uy; 0x76uy; 0x63uy; 0x00uy
  ]

let valid_srv_rdata_parse_packet_test =
  assert (
    match parse_dns_packet_bytes valid_srv_rdata_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SRV /\
             rr.rdlen == 11us /\
             FStar.Bytes.length rr.rdata == 11
         | _ -> false)
    | None -> false) by (check_payload ())

let truncated_srv_fixed_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x05uy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x01uy
  ]

let truncated_srv_fixed_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_srv_fixed_dns_response == None)

let truncated_srv_target_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x09uy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x01uy; 0xbbuy;
    0x03uy; 0x73uy; 0x76uy
  ]

let truncated_srv_target_parse_packet_test =
  assert_norm (parse_dns_packet_bytes truncated_srv_target_dns_response == None)

let trailing_srv_target_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x08uy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x01uy; 0xbbuy;
    0x00uy; 0xffuy
  ]

let trailing_srv_target_parse_packet_test =
  assert_norm (parse_dns_packet_bytes trailing_srv_target_dns_response == None)

let compressed_srv_target_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x08uy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x01uy; 0xbbuy;
    0xc0uy; 0x0cuy
  ]

let compressed_srv_target_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_srv_target_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SRV /\
             rr.rdlen == 8us /\
             FStar.Bytes.length rr.rdata == 8
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_srv_answer_gate_accepts_valid_srv_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      valid_srv_rdata_dns_response == true)

let generated_srv_answer_gate_covers_truncated_fixed_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      truncated_srv_fixed_dns_response == true)

let generated_srv_answer_gate_covers_truncated_target_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      truncated_srv_target_dns_response == true)

let generated_srv_answer_gate_covers_trailing_target_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      trailing_srv_target_dns_response == true)

let generated_srv_answer_gate_skips_compressed_target_test =
  assert_norm (
    generated_uncompressed_question_answer_packet_subset_applicable
      compressed_srv_target_dns_response == false)

let generated_compressed_srv_gate_accepts_target_test =
  assert_norm (
    generated_compressed_srv_packet_subset_applicable
      compressed_srv_target_dns_response == true)

let compressed_srv_target_suffix_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x01uy; 0x61uy;
    0x01uy; 0x62uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x08uy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x01uy; 0xbbuy;
    0xc0uy; 0x0euy
  ]

let compressed_srv_target_suffix_parse_packet_test =
  assert (
    match parse_dns_packet_bytes compressed_srv_target_suffix_dns_response with
    | Some p ->
        L.length p.answers == 1 /\
        (match p.answers with
         | rr :: [] ->
             rr.rtype == SRV /\
             rr.rdlen == 8us /\
             FStar.Bytes.length rr.rdata == 8
         | _ -> false)
    | None -> false) by (check_payload ())

let generated_compressed_srv_gate_accepts_suffix_pointer_test =
  assert_norm (
    generated_compressed_srv_packet_subset_applicable
      compressed_srv_target_suffix_dns_response == true)

let self_loop_compressed_srv_target_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x08uy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x01uy; 0xbbuy;
    0xc0uy; 0x22uy
  ]

let self_loop_compressed_srv_target_parse_packet_test =
  assert_norm (parse_dns_packet_bytes self_loop_compressed_srv_target_dns_response == None)

let generated_compressed_srv_gate_skips_self_loop_test =
  assert_norm (
    generated_compressed_srv_packet_subset_applicable
      self_loop_compressed_srv_target_dns_response == false)

let out_of_range_compressed_srv_target_dns_response : list FStar.UInt8.t =
  [
    0x12uy; 0x34uy;
    0x81uy; 0x80uy;
    0x00uy; 0x01uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy;
    0x00uy; 0x00uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy;
    0x00uy; 0x21uy;
    0x00uy; 0x01uy;
    0x00uy; 0x00uy; 0x00uy; 0x3cuy;
    0x00uy; 0x08uy;
    0x00uy; 0x01uy;
    0x00uy; 0x02uy;
    0x01uy; 0xbbuy;
    0xc0uy; 0xffuy
  ]

let out_of_range_compressed_srv_target_parse_packet_test =
  assert_norm (parse_dns_packet_bytes out_of_range_compressed_srv_target_dns_response == None)

let generated_compressed_srv_gate_skips_out_of_range_test =
  assert_norm (
    generated_compressed_srv_packet_subset_applicable
      out_of_range_compressed_srv_target_dns_response == false)

let boundary_valid_single_question_dns_query_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_single_question_dns_query ==
               parse_dns_packet_bytes valid_single_question_dns_query)

let boundary_valid_single_label_question_dns_query_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_single_label_question_dns_query ==
               parse_dns_packet_bytes valid_single_label_question_dns_query)

let boundary_valid_two_label_question_dns_query_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_two_label_question_dns_query ==
               parse_dns_packet_bytes valid_two_label_question_dns_query)

let boundary_valid_three_label_question_dns_query_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_three_label_question_dns_query ==
               parse_dns_packet_bytes valid_three_label_question_dns_query)

let boundary_truncated_dns_header_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_dns_header ==
               parse_dns_packet_bytes truncated_dns_header)

let boundary_truncated_qname_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_qname_dns_query ==
               parse_dns_packet_bytes truncated_qname_dns_query)

let boundary_invalid_label_length_test =
  assert_norm (parse_dns_packet_bytes_at_boundary invalid_label_length_dns_query ==
               parse_dns_packet_bytes invalid_label_length_dns_query)

let boundary_trailing_bytes_test =
  assert_norm (parse_dns_packet_bytes_at_boundary trailing_bytes_dns_query ==
               parse_dns_packet_bytes trailing_bytes_dns_query)

let boundary_rejects_malformed_answer_section_test =
  assert_norm (parse_dns_packet_bytes_at_boundary nonzero_answer_count_dns_query ==
               parse_dns_packet_bytes nonzero_answer_count_dns_query)

let boundary_rejects_malformed_authority_section_test =
  assert_norm (parse_dns_packet_bytes_at_boundary nonzero_authority_count_dns_query ==
               parse_dns_packet_bytes nonzero_authority_count_dns_query)

let boundary_rejects_malformed_additional_section_test =
  assert_norm (parse_dns_packet_bytes_at_boundary nonzero_additional_count_dns_query ==
               parse_dns_packet_bytes nonzero_additional_count_dns_query)

let boundary_accepts_unknown_qtype_test =
  assert_norm (parse_dns_packet_bytes_at_boundary unknown_qtype_dns_query ==
               parse_dns_packet_bytes unknown_qtype_dns_query)

let boundary_rejects_malformed_compression_pointer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary malformed_compression_pointer_dns_query ==
               parse_dns_packet_bytes malformed_compression_pointer_dns_query)

let boundary_accepts_single_answer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_single_answer_dns_response ==
               parse_dns_packet_bytes valid_single_answer_dns_response)

let boundary_generated_subset_covers_single_answer_test =
  assert_norm (everparse_boundary_generated_subset_applicable valid_single_answer_dns_response == true)

let boundary_generated_subset_classifies_single_answer_test =
  assert_norm (classify_generated_subset valid_single_answer_dns_response ==
               Some GeneratedUncompressedAnswer)

let boundary_accepts_compressed_answer_name_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_compressed_answer_name_dns_response ==
               parse_dns_packet_bytes valid_compressed_answer_name_dns_response)

let boundary_generated_subset_covers_compressed_answer_name_test =
  assert_norm (everparse_boundary_generated_subset_applicable valid_compressed_answer_name_dns_response == true)

let boundary_generated_subset_classifies_compressed_answer_name_test =
  assert_norm (classify_generated_subset valid_compressed_answer_name_dns_response ==
               Some GeneratedCompressedOwner)

let boundary_accepts_compressed_answer_name_suffix_pointer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_compressed_answer_name_suffix_dns_response ==
               parse_dns_packet_bytes valid_compressed_answer_name_suffix_dns_response)

let boundary_generated_subset_covers_compressed_answer_name_suffix_pointer_test =
  assert_norm (
    everparse_boundary_generated_subset_applicable
      valid_compressed_answer_name_suffix_dns_response == true)

let boundary_rejects_self_loop_compressed_answer_name_test =
  assert_norm (parse_dns_packet_bytes_at_boundary self_loop_compressed_answer_name_dns_response ==
               parse_dns_packet_bytes self_loop_compressed_answer_name_dns_response)

let boundary_rejects_out_of_range_compressed_answer_name_test =
  assert_norm (parse_dns_packet_bytes_at_boundary out_of_range_compressed_answer_name_dns_response ==
               parse_dns_packet_bytes out_of_range_compressed_answer_name_dns_response)

let boundary_accepts_aaaa_answer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_aaaa_answer_dns_response ==
               parse_dns_packet_bytes valid_aaaa_answer_dns_response)

let boundary_rejects_truncated_rr_header_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_rr_header_dns_response ==
               parse_dns_packet_bytes truncated_rr_header_dns_response)

let boundary_rejects_truncated_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_rdata_dns_response ==
               parse_dns_packet_bytes truncated_rdata_dns_response)

let boundary_rejects_reference_only_unknown_rr_type_test =
  assert_norm (parse_dns_packet_bytes unknown_rr_type_dns_response <>
               None);
  assert_norm (parse_dns_packet_bytes_at_boundary unknown_rr_type_dns_response ==
               None);
  assert_norm (everparse_boundary_generated_subset_applicable unknown_rr_type_dns_response == false);
  assert_norm (reference_only_acceptance_applicable unknown_rr_type_dns_response == true);
  assert_norm (classify_reference_only_acceptance unknown_rr_type_dns_response ==
               Some ReferenceOnlyAnswerWithoutQuestion)

let boundary_rejects_invalid_a_rdata_length_test =
  assert_norm (parse_dns_packet_bytes_at_boundary invalid_a_rdata_length_dns_response ==
               parse_dns_packet_bytes invalid_a_rdata_length_dns_response)

let boundary_rejects_invalid_aaaa_rdata_length_test =
  assert_norm (parse_dns_packet_bytes_at_boundary invalid_aaaa_rdata_length_dns_response ==
               parse_dns_packet_bytes invalid_aaaa_rdata_length_dns_response)

let boundary_rejects_reference_only_answer_without_question_test =
  assert_norm (parse_dns_packet_bytes serialized_a_answer_response <>
               None);
  assert_norm (parse_dns_packet_bytes_at_boundary serialized_a_answer_response ==
               None);
  assert_norm (everparse_boundary_generated_subset_applicable serialized_a_answer_response == false);
  assert_norm (reference_only_acceptance_applicable serialized_a_answer_response == true);
  assert_norm (classify_reference_only_acceptance serialized_a_answer_response ==
               Some ReferenceOnlyAnswerWithoutQuestion)

let boundary_rejects_reference_only_multiple_questions_test =
  assert_norm (parse_dns_packet_bytes valid_two_question_dns_query <>
               None);
  assert_norm (parse_dns_packet_bytes_at_boundary valid_two_question_dns_query ==
               None);
  assert_norm (everparse_boundary_generated_subset_applicable valid_two_question_dns_query == false);
  assert_norm (reference_only_acceptance_applicable valid_two_question_dns_query == true);
  assert_norm (classify_reference_only_acceptance valid_two_question_dns_query ==
               Some ReferenceOnlyMultipleQuestions)

let boundary_generated_subset_covers_multiple_answers_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_two_answer_dns_response ==
               parse_dns_packet_bytes valid_two_answer_dns_response);
  assert_norm (everparse_boundary_generated_subset_applicable valid_two_answer_dns_response == true);
  assert_norm (reference_only_acceptance_applicable valid_two_answer_dns_response == false);
  assert_norm (classify_generated_subset valid_two_answer_dns_response ==
               Some GeneratedUncompressedTwoAAnswers);
  assert_norm (classify_reference_only_acceptance valid_two_answer_dns_response == None)

let boundary_rejects_reference_only_authority_record_test =
  assert_norm (parse_dns_packet_bytes valid_authority_ns_dns_response <>
               None);
  assert_norm (parse_dns_packet_bytes_at_boundary valid_authority_ns_dns_response ==
               None);
  assert_norm (everparse_boundary_generated_subset_applicable valid_authority_ns_dns_response == false);
  assert_norm (reference_only_acceptance_applicable valid_authority_ns_dns_response == true);
  assert_norm (classify_reference_only_acceptance valid_authority_ns_dns_response ==
               Some ReferenceOnlyAuthorityRecords)

let boundary_rejects_reference_only_nonopt_additional_record_test =
  assert_norm (parse_dns_packet_bytes valid_nonopt_additional_dns_response <>
               None);
  assert_norm (parse_dns_packet_bytes_at_boundary valid_nonopt_additional_dns_response ==
               None);
  assert_norm (everparse_boundary_generated_subset_applicable valid_nonopt_additional_dns_response == false);
  assert_norm (reference_only_acceptance_applicable valid_nonopt_additional_dns_response == true);
  assert_norm (classify_reference_only_acceptance valid_nonopt_additional_dns_response ==
               Some ReferenceOnlyAdditionalRecords)

let boundary_accepts_edns0_opt_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_edns0_opt_dns_query ==
               parse_dns_packet_bytes valid_edns0_opt_dns_query)

let boundary_generated_subset_covers_edns0_opt_test =
  assert_norm (everparse_boundary_generated_subset_applicable valid_edns0_opt_dns_query == true)

let boundary_generated_subset_classifies_edns0_opt_test =
  assert_norm (classify_generated_subset valid_edns0_opt_dns_query ==
               Some GeneratedEdns0Opt)

let boundary_rejects_nonroot_edns0_opt_test =
  assert_norm (parse_dns_packet_bytes_at_boundary nonroot_edns0_opt_dns_query ==
               parse_dns_packet_bytes nonroot_edns0_opt_dns_query)

let boundary_rejects_unsupported_edns_version_test =
  assert_norm (parse_dns_packet_bytes_at_boundary unsupported_edns_version_dns_query ==
               parse_dns_packet_bytes unsupported_edns_version_dns_query)

let boundary_generated_subset_covers_unsupported_edns_version_test =
  assert_norm (everparse_boundary_generated_subset_applicable unsupported_edns_version_dns_query == true)

let boundary_accepts_edns0_padding_option_test =
  assert_norm (parse_dns_packet_bytes_at_boundary edns0_padding_option_dns_query ==
               parse_dns_packet_bytes edns0_padding_option_dns_query)

let boundary_generated_subset_covers_edns0_padding_option_test =
  assert_norm (everparse_boundary_generated_subset_applicable edns0_padding_option_dns_query == true)

let boundary_accepts_edns0_unknown_option_test =
  assert_norm (parse_dns_packet_bytes_at_boundary edns0_unknown_option_dns_query ==
               parse_dns_packet_bytes edns0_unknown_option_dns_query)

let boundary_generated_subset_covers_edns0_unknown_option_test =
  assert_norm (everparse_boundary_generated_subset_applicable edns0_unknown_option_dns_query == true)

let boundary_rejects_truncated_edns_option_header_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_edns_option_header_dns_query ==
               parse_dns_packet_bytes truncated_edns_option_header_dns_query)

let boundary_generated_subset_covers_truncated_edns_option_header_test =
  assert_norm (everparse_boundary_generated_subset_applicable truncated_edns_option_header_dns_query == true)

let boundary_rejects_truncated_edns_option_data_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_edns_option_data_dns_query ==
               parse_dns_packet_bytes truncated_edns_option_data_dns_query)

let boundary_generated_subset_covers_truncated_edns_option_data_test =
  assert_norm (everparse_boundary_generated_subset_applicable truncated_edns_option_data_dns_query == true)

let boundary_accepts_cname_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_cname_rdata_dns_response ==
               parse_dns_packet_bytes valid_cname_rdata_dns_response)

let boundary_rejects_truncated_name_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_name_rdata_dns_response ==
               parse_dns_packet_bytes truncated_name_rdata_dns_response)

let boundary_rejects_trailing_name_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary trailing_name_rdata_dns_response ==
               parse_dns_packet_bytes trailing_name_rdata_dns_response)

let boundary_accepts_compressed_name_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_name_rdata_dns_response ==
               parse_dns_packet_bytes compressed_name_rdata_dns_response)

let boundary_generated_subset_covers_compressed_name_rdata_test =
  assert_norm (everparse_boundary_generated_subset_applicable compressed_name_rdata_dns_response == true)

let boundary_generated_subset_classifies_compressed_name_rdata_test =
  assert_norm (classify_generated_subset compressed_name_rdata_dns_response ==
               Some GeneratedCompressedNameRdata)

let boundary_accepts_compressed_name_rdata_suffix_pointer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_name_rdata_suffix_dns_response ==
               parse_dns_packet_bytes compressed_name_rdata_suffix_dns_response)

let boundary_generated_subset_covers_compressed_name_rdata_suffix_pointer_test =
  assert_norm (
    everparse_boundary_generated_subset_applicable
      compressed_name_rdata_suffix_dns_response == true)

let boundary_rejects_self_loop_compressed_name_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary self_loop_compressed_name_rdata_dns_response ==
               parse_dns_packet_bytes self_loop_compressed_name_rdata_dns_response)

let boundary_rejects_out_of_range_compressed_name_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary out_of_range_compressed_name_rdata_dns_response ==
               parse_dns_packet_bytes out_of_range_compressed_name_rdata_dns_response)

let boundary_accepts_mx_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_mx_rdata_dns_response ==
               parse_dns_packet_bytes valid_mx_rdata_dns_response)

let boundary_rejects_truncated_mx_preference_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_mx_preference_dns_response ==
               parse_dns_packet_bytes truncated_mx_preference_dns_response)

let boundary_rejects_truncated_mx_exchange_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_mx_exchange_dns_response ==
               parse_dns_packet_bytes truncated_mx_exchange_dns_response)

let boundary_rejects_trailing_mx_exchange_test =
  assert_norm (parse_dns_packet_bytes_at_boundary trailing_mx_exchange_dns_response ==
               parse_dns_packet_bytes trailing_mx_exchange_dns_response)

let boundary_accepts_compressed_mx_exchange_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_mx_exchange_dns_response ==
               parse_dns_packet_bytes compressed_mx_exchange_dns_response)

let boundary_generated_subset_covers_compressed_mx_exchange_test =
  assert_norm (everparse_boundary_generated_subset_applicable compressed_mx_exchange_dns_response == true)

let boundary_generated_subset_classifies_compressed_mx_exchange_test =
  assert_norm (classify_generated_subset compressed_mx_exchange_dns_response ==
               Some GeneratedCompressedMx)

let boundary_accepts_compressed_mx_exchange_suffix_pointer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_mx_exchange_suffix_dns_response ==
               parse_dns_packet_bytes compressed_mx_exchange_suffix_dns_response)

let boundary_generated_subset_covers_compressed_mx_exchange_suffix_pointer_test =
  assert_norm (
    everparse_boundary_generated_subset_applicable
      compressed_mx_exchange_suffix_dns_response == true)

let boundary_rejects_self_loop_compressed_mx_exchange_test =
  assert_norm (parse_dns_packet_bytes_at_boundary self_loop_compressed_mx_exchange_dns_response ==
               parse_dns_packet_bytes self_loop_compressed_mx_exchange_dns_response)

let boundary_rejects_out_of_range_compressed_mx_exchange_test =
  assert_norm (parse_dns_packet_bytes_at_boundary out_of_range_compressed_mx_exchange_dns_response ==
               parse_dns_packet_bytes out_of_range_compressed_mx_exchange_dns_response)

let boundary_accepts_soa_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_soa_rdata_dns_response ==
               parse_dns_packet_bytes valid_soa_rdata_dns_response)

let boundary_rejects_truncated_soa_mname_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_soa_mname_dns_response ==
               parse_dns_packet_bytes truncated_soa_mname_dns_response)

let boundary_rejects_trailing_soa_timers_test =
  assert_norm (parse_dns_packet_bytes_at_boundary trailing_soa_timers_dns_response ==
               parse_dns_packet_bytes trailing_soa_timers_dns_response)

let boundary_accepts_compressed_soa_mname_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_soa_mname_dns_response ==
               parse_dns_packet_bytes compressed_soa_mname_dns_response)

let boundary_generated_subset_covers_compressed_soa_mname_test =
  assert_norm (everparse_boundary_generated_subset_applicable compressed_soa_mname_dns_response == true)

let boundary_generated_subset_classifies_compressed_soa_mname_test =
  assert_norm (classify_generated_subset compressed_soa_mname_dns_response ==
               Some GeneratedCompressedSoaOneName)

let boundary_accepts_compressed_soa_mname_suffix_pointer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_soa_mname_suffix_dns_response ==
               parse_dns_packet_bytes compressed_soa_mname_suffix_dns_response)

let boundary_generated_subset_covers_compressed_soa_mname_suffix_pointer_test =
  assert_norm (
    everparse_boundary_generated_subset_applicable
      compressed_soa_mname_suffix_dns_response == true)

let boundary_accepts_compressed_soa_rname_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_soa_rname_dns_response ==
               parse_dns_packet_bytes compressed_soa_rname_dns_response)

let boundary_generated_subset_covers_compressed_soa_rname_test =
  assert_norm (everparse_boundary_generated_subset_applicable compressed_soa_rname_dns_response == true)

let boundary_accepts_compressed_soa_rname_suffix_pointer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_soa_rname_suffix_dns_response ==
               parse_dns_packet_bytes compressed_soa_rname_suffix_dns_response)

let boundary_generated_subset_covers_compressed_soa_rname_suffix_pointer_test =
  assert_norm (
    everparse_boundary_generated_subset_applicable
      compressed_soa_rname_suffix_dns_response == true)

let boundary_accepts_compressed_both_soa_names_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_both_soa_names_dns_response ==
               parse_dns_packet_bytes compressed_both_soa_names_dns_response)

let boundary_generated_subset_covers_compressed_both_soa_names_test =
  assert_norm (everparse_boundary_generated_subset_applicable compressed_both_soa_names_dns_response == true)

let boundary_generated_subset_classifies_compressed_both_soa_names_test =
  assert_norm (classify_generated_subset compressed_both_soa_names_dns_response ==
               Some GeneratedCompressedSoaBothNames)

let boundary_accepts_compressed_both_soa_names_suffix_pointers_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_both_soa_names_suffix_dns_response ==
               parse_dns_packet_bytes compressed_both_soa_names_suffix_dns_response)

let boundary_generated_subset_covers_compressed_both_soa_names_suffix_pointers_test =
  assert_norm (
    everparse_boundary_generated_subset_applicable
      compressed_both_soa_names_suffix_dns_response == true)

let boundary_rejects_self_loop_compressed_soa_mname_test =
  assert_norm (parse_dns_packet_bytes_at_boundary self_loop_compressed_soa_mname_dns_response ==
               parse_dns_packet_bytes self_loop_compressed_soa_mname_dns_response)

let boundary_rejects_self_loop_compressed_soa_rname_test =
  assert_norm (parse_dns_packet_bytes_at_boundary self_loop_compressed_soa_rname_dns_response ==
               parse_dns_packet_bytes self_loop_compressed_soa_rname_dns_response)

let boundary_rejects_out_of_range_compressed_soa_name_test =
  assert_norm (parse_dns_packet_bytes_at_boundary out_of_range_compressed_soa_name_dns_response ==
               parse_dns_packet_bytes out_of_range_compressed_soa_name_dns_response)

let boundary_rejects_out_of_range_compressed_both_soa_names_test =
  assert_norm (parse_dns_packet_bytes_at_boundary out_of_range_compressed_both_soa_names_dns_response ==
               parse_dns_packet_bytes out_of_range_compressed_both_soa_names_dns_response)

let boundary_accepts_txt_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_txt_rdata_dns_response ==
               parse_dns_packet_bytes valid_txt_rdata_dns_response)

let boundary_accepts_empty_txt_string_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary empty_txt_string_rdata_dns_response ==
               parse_dns_packet_bytes empty_txt_string_rdata_dns_response)

let boundary_rejects_zero_length_txt_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary zero_length_txt_rdata_dns_response ==
               parse_dns_packet_bytes zero_length_txt_rdata_dns_response)

let boundary_rejects_truncated_txt_string_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_txt_string_dns_response ==
               parse_dns_packet_bytes truncated_txt_string_dns_response)

let boundary_accepts_srv_rdata_test =
  assert_norm (parse_dns_packet_bytes_at_boundary valid_srv_rdata_dns_response ==
               parse_dns_packet_bytes valid_srv_rdata_dns_response)

let boundary_rejects_truncated_srv_fixed_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_srv_fixed_dns_response ==
               parse_dns_packet_bytes truncated_srv_fixed_dns_response)

let boundary_rejects_truncated_srv_target_test =
  assert_norm (parse_dns_packet_bytes_at_boundary truncated_srv_target_dns_response ==
               parse_dns_packet_bytes truncated_srv_target_dns_response)

let boundary_rejects_trailing_srv_target_test =
  assert_norm (parse_dns_packet_bytes_at_boundary trailing_srv_target_dns_response ==
               parse_dns_packet_bytes trailing_srv_target_dns_response)

let boundary_accepts_compressed_srv_target_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_srv_target_dns_response ==
               parse_dns_packet_bytes compressed_srv_target_dns_response)

let boundary_generated_subset_covers_compressed_srv_target_test =
  assert_norm (everparse_boundary_generated_subset_applicable compressed_srv_target_dns_response == true)

let boundary_generated_subset_classifies_compressed_srv_target_test =
  assert_norm (classify_generated_subset compressed_srv_target_dns_response ==
               Some GeneratedCompressedSrv)

let boundary_accepts_compressed_srv_target_suffix_pointer_test =
  assert_norm (parse_dns_packet_bytes_at_boundary compressed_srv_target_suffix_dns_response ==
               parse_dns_packet_bytes compressed_srv_target_suffix_dns_response)

let boundary_generated_subset_covers_compressed_srv_target_suffix_pointer_test =
  assert_norm (
    everparse_boundary_generated_subset_applicable
      compressed_srv_target_suffix_dns_response == true)

let boundary_rejects_self_loop_compressed_srv_target_test =
  assert_norm (parse_dns_packet_bytes_at_boundary self_loop_compressed_srv_target_dns_response ==
               parse_dns_packet_bytes self_loop_compressed_srv_target_dns_response)

let boundary_rejects_out_of_range_compressed_srv_target_test =
  assert_norm (parse_dns_packet_bytes_at_boundary out_of_range_compressed_srv_target_dns_response ==
               parse_dns_packet_bytes out_of_range_compressed_srv_target_dns_response)

let boundary_backend_status_test =
  assert_norm (active_parser_backend == EverParseGeneratedSubset /\
               everparse_subset_boundary_available == true /\
               everparse_generated_parser_available == false /\
               everparse_3d_grammar_available_at_boundary == true /\
               everparse_generated_artifact_build_gate_available_at_boundary == true /\
               everparse_generated_artifact_linked_in_adapter_verification_at_boundary == true /\
               everparse_generated_artifact_wired_into_active_parser_at_boundary == true /\
               everparse_generated_subset_gate_active_at_boundary == true /\
               everparse_generated_single_label_question_gate_active_at_boundary == false /\
               everparse_generated_two_label_question_gate_active_at_boundary == false /\
               everparse_generated_uncompressed_question_gate_active_at_boundary == true /\
               everparse_generated_single_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_a_aaaa_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_two_a_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_name_rdata_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_compressed_name_rdata_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_mx_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_compressed_mx_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_soa_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_compressed_soa_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_compressed_both_soa_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_srv_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_compressed_srv_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_txt_answer_rr_gate_active_at_boundary == true /\
               everparse_generated_compressed_answer_name_rr_gate_active_at_boundary == true /\
               everparse_generated_edns0_opt_additional_rr_gate_active_at_boundary == true)

let boundary_equivalence_acceptance_lemma_smoke_test =
  assert_norm (everparse_boundary_generated_subset_applicable
                 valid_single_question_dns_query == true);
  assert_norm (parse_dns_packet_bytes valid_single_question_dns_query ==
               Some valid_single_question_dns_packet);
  lemma_boundary_accepts_reference_result
    valid_single_question_dns_query
    valid_single_question_dns_packet

let generated_subset_equivalence_acceptance_lemma_smoke_test =
  assert_norm (everparse_boundary_generated_subset_applicable
                 valid_compressed_answer_name_dns_response == true);
  assert_norm (match parse_dns_packet_bytes valid_compressed_answer_name_dns_response with
               | Some _ -> true
               | None -> false);
  match parse_dns_packet_bytes valid_compressed_answer_name_dns_response with
  | Some p ->
      lemma_generated_subset_accepts_reference_result
        valid_compressed_answer_name_dns_response
        p
  | None -> ()

let generated_subset_equivalence_rejection_lemma_smoke_test =
  assert_norm (everparse_boundary_generated_subset_applicable
                 truncated_edns_option_header_dns_query == true);
  assert_norm (classify_generated_subset truncated_edns_option_header_dns_query ==
               Some GeneratedEdns0Opt);
  assert_norm (parse_dns_packet_bytes truncated_edns_option_header_dns_query == None);
  lemma_generated_subset_rejects_reference_rejection
    truncated_edns_option_header_dns_query

let boundary_equivalence_rejection_lemma_smoke_test =
  assert_norm (parse_dns_packet_bytes truncated_dns_header == None);
  lemma_boundary_rejects_reference_rejection truncated_dns_header

private let scan_cname_then_a (size:FStar.UInt8.t) (data:list FStar.UInt8.t) : option (list nat) =
  let next = [0uy; 0uy; 1uy; 0uy; 1uy; 0uy; 0uy; 0uy; 0uy; 0uy; 4uy; 1uy; 2uy; 3uy; 4uy] in
  DNS.Name.scan_wire_records 2 12
    (L.append [0uy; 0uy; 5uy; 0uy; 1uy; 0uy; 0uy; 0uy; 0uy; 0uy; size] (L.append data next))

let wire_scan_rdata_boundary_test =
  assert_norm (scan_cname_then_a 1uy [0xc0uy] == Some [12; 24]);
  assert_norm (scan_cname_then_a 2uy [1uy; 0x61uy] == Some [12; 25]);
  assert_norm (scan_cname_then_a 3uy [1uy; 0x61uy; 0uy] == Some [12; 23; 25; 26])

let txt_prefix_boundary_test =
  assert_norm (valid_txt_rdata_payload 2us [1uy; 65uy; 255uy] == true);
  assert_norm (valid_txt_rdata_payload 2us [2uy; 65uy; 66uy] == false);
  assert_norm (valid_txt_strings 1 [0uy; 0uy] == false);
  assert_norm (valid_txt_strings 2 [0uy; 0uy] == true)

let opt_prefix_boundary_test =
  assert_norm (valid_opt_options_payload 4us [0uy; 1uy; 0uy; 0uy; 255uy] == true);
  assert_norm (valid_opt_options_payload 3us [0uy; 1uy; 0uy; 0uy] == false);
  assert_norm (valid_opt_options_payload 4us [0uy; 1uy; 0uy; 1uy; 65uy] == false);
  assert_norm (OPT.valid_options_prefix 0 4 [0uy; 1uy; 0uy; 0uy] == false)

let rdata_prefix_boundary_test =
  assert_norm (parse_rdata_bytes 2us [1uy; 2uy; 3uy] ==
               Some (OPT.bytes_of_payload 2ul [1uy; 2uy], [3uy]));
  assert_norm (parse_rdata_bytes 2us [1uy] == None);
  assert_norm (parse_rdata_bytes 0us [3uy] == Some (FStar.Bytes.empty_bytes, [3uy]))
