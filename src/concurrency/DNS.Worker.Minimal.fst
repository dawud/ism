module DNS.Worker.Minimal

open FStar.HyperStack.ST
open LowStar.Buffer
open LowStar.Modifies
open Steel.Memory
open Steel.ST.Util
open DNS.QUIC.StreamMapping
module EPR = DNS.Protocol.Parser.EverParseRuntime
module CAST = FStar.Int.Cast
module MODEL = DNS.Worker.MinimalModel
module QMODEL = DNS.Worker.QuestionModel
module BYTES = DNS.QUIC.StreamModel

let noerror_response_flags_hi (request_flags_hi:FStar.UInt8.t) : FStar.UInt8.t =
  FStar.UInt8.logor 0x80uy (FStar.UInt8.logand request_flags_hi 0x79uy)

let noerror_response_flags_lo (request_flags_lo:FStar.UInt8.t) : FStar.UInt8.t =
  FStar.UInt8.logand request_flags_lo 0x10uy

val scan_uncompressed_qname_length :
  request_buffer:buffer FStar.UInt8.t ->
  request_len:FStar.UInt32.t ->
  pos:FStar.UInt32.t ->
  consumed:FStar.UInt32.t ->
  Stack (n:FStar.UInt32.t{FStar.UInt32.v n <= 255})
    (requires (fun h0 ->
      live h0 request_buffer /\
      FStar.UInt32.v request_len <= LowStar.Buffer.length request_buffer /\
      FStar.UInt32.v request_len <= 271 /\
      FStar.UInt32.v pos <= FStar.UInt32.v request_len /\
      FStar.UInt32.v consumed <= 255))
    (ensures (fun h0 n h1 -> modifies_none h0 h1 /\
      FStar.UInt32.v n == QMODEL.scan (as_seq h0 request_buffer)
        (FStar.UInt32.v request_len) (FStar.UInt32.v pos) (FStar.UInt32.v consumed)))
    (decreases (FStar.UInt32.v request_len - FStar.UInt32.v pos))

let rec scan_uncompressed_qname_length request_buffer request_len pos consumed =
  if FStar.UInt32.gte pos request_len then
    0ul
  else
    begin
      assert (FStar.UInt32.v pos < LowStar.Buffer.length request_buffer);
      let label_len_byte = LowStar.Buffer.index request_buffer pos in
      let label_len = CAST.uint8_to_uint32 label_len_byte in
      if FStar.UInt32.eq label_len 0ul then
        if FStar.UInt32.lt consumed 255ul then
          begin
            assert (FStar.UInt32.v consumed + 1 < 4294967296);
            FStar.UInt32.add consumed 1ul
          end
        else
          0ul
      else if FStar.UInt32.gt label_len 63ul then
        0ul
      else
        begin
          assert (FStar.UInt32.v label_len <= 63);
          assert (FStar.UInt32.v pos <= FStar.UInt32.v request_len);
          assert (FStar.UInt32.v request_len <= 271);
          assert (FStar.UInt32.v pos + 1 + FStar.UInt32.v label_len < 4294967296);
          assert (FStar.UInt32.v consumed + 1 + FStar.UInt32.v label_len < 4294967296);
          let step = FStar.UInt32.add 1ul label_len in
          let next_pos = FStar.UInt32.add pos step in
          let next_consumed = FStar.UInt32.add consumed step in
          if FStar.UInt32.gt next_pos request_len ||
             FStar.UInt32.gt next_consumed 255ul then
            0ul
          else
            begin
              assert (FStar.UInt32.v next_pos <= FStar.UInt32.v request_len);
              assert (FStar.UInt32.v next_pos > FStar.UInt32.v pos);
              assert (FStar.UInt32.v next_consumed <= 255);
              scan_uncompressed_qname_length
                request_buffer
                request_len
                next_pos
                next_consumed
            end
        end
    end

(* This is the application-level DoQ ID rule, independent of the trusted
   generated validator. A protocol violation must not receive a DNS reply. *)
val valid_doq_request_id :
  request_buffer:buffer FStar.UInt8.t -> request_len:FStar.UInt32.t ->
  Stack bool
    (requires (fun h -> live h request_buffer /\
      FStar.UInt32.v request_len <= LowStar.Buffer.length request_buffer))
    (ensures (fun h0 valid h1 -> modifies_none h0 h1 /\
      (valid <==> (FStar.UInt32.v request_len >= 12 /\
        FStar.Seq.index (as_seq h0 request_buffer) 0 == 0uy /\
        FStar.Seq.index (as_seq h0 request_buffer) 1 == 0uy))))
let valid_doq_request_id request_buffer request_len =
  if FStar.UInt32.lt request_len 12ul then false else
  let hi = LowStar.Buffer.index request_buffer 0ul in
  let lo = LowStar.Buffer.index request_buffer 1ul in
  FStar.UInt8.eq hi 0uy && FStar.UInt8.eq lo 0uy

val validate_minimal_uncompressed_question_request :
  request_buffer:buffer FStar.UInt8.t ->
  request_len:FStar.UInt32.t ->
  Stack bool
    (requires (fun h0 ->
      live h0 request_buffer /\
      FStar.UInt32.v request_len <= LowStar.Buffer.length request_buffer))
    (ensures (fun h0 valid h1 -> modifies_none h0 h1 /\
      (valid ==> QMODEL.eligible (as_seq h0 request_buffer) request_len)))

let validate_minimal_uncompressed_question_request request_buffer request_len =
  let id_valid = valid_doq_request_id request_buffer request_len in
  if not id_valid || FStar.UInt32.lt request_len 17ul ||
     FStar.UInt32.lt 271ul request_len then
    false
  else
    begin
      assert (FStar.UInt32.v request_len >= 17);
      assert (11 < LowStar.Buffer.length request_buffer);
      let qd_hi = LowStar.Buffer.index request_buffer 4ul in
      let qd_lo = LowStar.Buffer.index request_buffer 5ul in
      let an_hi = LowStar.Buffer.index request_buffer 6ul in
      let an_lo = LowStar.Buffer.index request_buffer 7ul in
      let ns_hi = LowStar.Buffer.index request_buffer 8ul in
      let ns_lo = LowStar.Buffer.index request_buffer 9ul in
      let ar_hi = LowStar.Buffer.index request_buffer 10ul in
      let ar_lo = LowStar.Buffer.index request_buffer 11ul in
      if FStar.UInt8.eq qd_hi 0x00uy &&
         FStar.UInt8.eq qd_lo 0x01uy &&
         FStar.UInt8.eq an_hi 0x00uy &&
         FStar.UInt8.eq an_lo 0x00uy &&
         FStar.UInt8.eq ns_hi 0x00uy &&
         FStar.UInt8.eq ns_lo 0x00uy &&
         FStar.UInt8.eq ar_hi 0x00uy &&
         FStar.UInt8.eq ar_lo 0x00uy then
        let qname_length =
          scan_uncompressed_qname_length request_buffer request_len 12ul 0ul in
        assert (FStar.UInt32.v qname_length <= 255);
        assert (FStar.UInt32.v qname_length + 16 < 4294967296);
        let expected_request_len = FStar.UInt32.add qname_length 16ul in
        if FStar.UInt32.eq qname_length 0ul ||
           not (FStar.UInt32.eq expected_request_len request_len) then
          false
        else
          begin
            assert (FStar.UInt32.v qname_length > 0);
            assert (FStar.UInt32.v qname_length <= 255);
            assert (12 <= LowStar.Buffer.length request_buffer);
            assert (12 <= FStar.UInt32.v request_len);
            let question_len = FStar.UInt32.sub request_len 12ul in
            let question = LowStar.Buffer.offset request_buffer 12ul in
            let validation_code =
              EPR.check_dns_uncompressed_question_code
                qname_length
                question
                question_len in
            not (FStar.UInt8.eq validation_code 0uy)
          end
      else
        false
    end

(* Keep the original write order. Ghost snapshots prove exact bytes and
   preserve the existing aliasing domain. *)
#push-options "--fuel 4 --z3rlimit 30 --split_queries always"

val prepare_worker_minimal_error_response_send :
  ctx_ptr:buffer stream_context ->
  response_buffer:buffer FStar.UInt8.t ->
  response_capacity:FStar.UInt32.t ->
  request_len:FStar.UInt32.t ->
  ST FStar.UInt32.t
    (requires (fun h0 ->
      live h0 ctx_ptr /\
      LowStar.Buffer.length ctx_ptr >= 1 /\
      live h0 response_buffer /\
      FStar.UInt32.v response_capacity <= LowStar.Buffer.length response_buffer /\
      (let ctx = FStar.Seq.index (LowStar.Buffer.as_seq h0 ctx_ptr) 0 in
       live h0 ctx.sc_buf /\
       FStar.UInt32.v request_len <= LowStar.Buffer.length ctx.sc_buf)))
    (ensures (fun h0 len h1 ->
      modifies (loc_buffer response_buffer) h0 h1 /\
      live h1 response_buffer /\
      MODEL.response_result true (as_seq h0 response_buffer)
        (as_seq h0 (FStar.Seq.index (as_seq h0 ctx_ptr) 0).sc_buf)
        (as_seq h1 response_buffer) request_len response_capacity len /\
      (FStar.UInt32.v len = 0 ==> modifies_none h0 h1) /\
      (FStar.UInt32.v len > 0 ==>
        len == 12ul /\ LowStar.Buffer.length response_buffer >= 12 /\
        FStar.Seq.index (as_seq h1 response_buffer) 3 == 0x01uy)))

let prepare_worker_minimal_error_response_send
  ctx_ptr
  response_buffer
  response_capacity
  request_len =
  let h0 = FStar.HyperStack.ST.get () in
  let s = LowStar.Buffer.index ctx_ptr 0ul in
  if FStar.UInt32.lt request_len 12ul ||
     FStar.UInt32.lt response_capacity 12ul then
    0ul
  else
    begin
      assert (FStar.UInt32.v request_len <= LowStar.Buffer.length s.sc_buf);
      assert (12 <= LowStar.Buffer.length response_buffer);
      assert (1 < LowStar.Buffer.length s.sc_buf);
      assert (0 < LowStar.Buffer.length response_buffer);
      assert (1 < LowStar.Buffer.length response_buffer);
      assert (2 < LowStar.Buffer.length response_buffer);
      assert (3 < LowStar.Buffer.length response_buffer);
      assert (4 < LowStar.Buffer.length response_buffer);
      assert (5 < LowStar.Buffer.length response_buffer);
      assert (6 < LowStar.Buffer.length response_buffer);
      assert (7 < LowStar.Buffer.length response_buffer);
      assert (8 < LowStar.Buffer.length response_buffer);
      assert (9 < LowStar.Buffer.length response_buffer);
      assert (10 < LowStar.Buffer.length response_buffer);
      assert (11 < LowStar.Buffer.length response_buffer);
      let id_hi = LowStar.Buffer.index s.sc_buf 0ul in
      let id_lo = LowStar.Buffer.index s.sc_buf 1ul in
      assert (id_hi == FStar.Seq.index (as_seq h0 s.sc_buf) 0 /\
              id_lo == FStar.Seq.index (as_seq h0 s.sc_buf) 1);
      LowStar.Buffer.upd response_buffer 0ul id_hi;
      LowStar.Buffer.upd response_buffer 1ul id_lo;
      LowStar.Buffer.upd response_buffer 2ul 0x81uy;
      LowStar.Buffer.upd response_buffer 4ul 0x00uy;
      LowStar.Buffer.upd response_buffer 5ul 0x00uy;
      LowStar.Buffer.upd response_buffer 6ul 0x00uy;
      LowStar.Buffer.upd response_buffer 7ul 0x00uy;
      LowStar.Buffer.upd response_buffer 8ul 0x00uy;
      LowStar.Buffer.upd response_buffer 9ul 0x00uy;
      LowStar.Buffer.upd response_buffer 10ul 0x00uy;
      LowStar.Buffer.upd response_buffer 11ul 0x00uy;
      LowStar.Buffer.upd response_buffer 3ul 0x01uy;
      let h1 = FStar.HyperStack.ST.get () in
      assert (MODEL.response_bytes true (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h1 response_buffer));
      12ul
    end

val prepare_worker_empty_noerror_response_send :
  ctx_ptr:buffer stream_context ->
  response_buffer:buffer FStar.UInt8.t ->
  response_capacity:FStar.UInt32.t ->
  request_len:FStar.UInt32.t ->
  ST FStar.UInt32.t
    (requires (fun h0 ->
      live h0 ctx_ptr /\
      LowStar.Buffer.length ctx_ptr >= 1 /\
      live h0 response_buffer /\
      FStar.UInt32.v response_capacity <= LowStar.Buffer.length response_buffer /\
      (let ctx = FStar.Seq.index (LowStar.Buffer.as_seq h0 ctx_ptr) 0 in
       live h0 ctx.sc_buf /\
       FStar.UInt32.v request_len <= LowStar.Buffer.length ctx.sc_buf)))
    (ensures (fun h0 len h1 ->
      modifies (loc_buffer response_buffer) h0 h1 /\
      live h1 response_buffer /\
      MODEL.response_result false (as_seq h0 response_buffer)
        (as_seq h0 (FStar.Seq.index (as_seq h0 ctx_ptr) 0).sc_buf)
        (as_seq h1 response_buffer) request_len response_capacity len /\
      (FStar.UInt32.v len = 0 ==> modifies_none h0 h1)))

let prepare_worker_empty_noerror_response_send
  ctx_ptr
  response_buffer
  response_capacity
  request_len =
  let h0 = FStar.HyperStack.ST.get () in
  let s = LowStar.Buffer.index ctx_ptr 0ul in
  if FStar.UInt32.lt request_len 12ul ||
     FStar.UInt32.lt response_capacity 12ul then
    0ul
  else
    begin
      assert (FStar.UInt32.v request_len <= LowStar.Buffer.length s.sc_buf);
      assert (12 <= LowStar.Buffer.length response_buffer);
      assert (3 < LowStar.Buffer.length s.sc_buf);
      assert (0 < LowStar.Buffer.length response_buffer);
      assert (1 < LowStar.Buffer.length response_buffer);
      assert (2 < LowStar.Buffer.length response_buffer);
      assert (3 < LowStar.Buffer.length response_buffer);
      assert (4 < LowStar.Buffer.length response_buffer);
      assert (5 < LowStar.Buffer.length response_buffer);
      assert (6 < LowStar.Buffer.length response_buffer);
      assert (7 < LowStar.Buffer.length response_buffer);
      assert (8 < LowStar.Buffer.length response_buffer);
      assert (9 < LowStar.Buffer.length response_buffer);
      assert (10 < LowStar.Buffer.length response_buffer);
      assert (11 < LowStar.Buffer.length response_buffer);
      let id_hi = LowStar.Buffer.index s.sc_buf 0ul in
      let id_lo = LowStar.Buffer.index s.sc_buf 1ul in
      let request_flags_hi = LowStar.Buffer.index s.sc_buf 2ul in
      let request_flags_lo = LowStar.Buffer.index s.sc_buf 3ul in
      assert (noerror_response_flags_hi request_flags_hi ==
        MODEL.header_byte false (as_seq h0 s.sc_buf) 2);
      assert (noerror_response_flags_lo request_flags_lo ==
        MODEL.header_byte false (as_seq h0 s.sc_buf) 3);
      LowStar.Buffer.upd response_buffer 0ul id_hi;
      LowStar.Buffer.upd response_buffer 1ul id_lo;
      LowStar.Buffer.upd response_buffer 2ul (noerror_response_flags_hi request_flags_hi);
      LowStar.Buffer.upd response_buffer 3ul (noerror_response_flags_lo request_flags_lo);
      let h4 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h4);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h4 response_buffer) 4);
      MODEL.prefix_step false (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h4 response_buffer) 4 0x00uy;
      LowStar.Buffer.upd response_buffer 4ul 0x00uy;
      let h5 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h5);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h5 response_buffer) 5);
      MODEL.prefix_step false (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h5 response_buffer) 5 0x00uy;
      LowStar.Buffer.upd response_buffer 5ul 0x00uy;
      let h6 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h6);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h6 response_buffer) 6);
      MODEL.prefix_step false (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h6 response_buffer) 6 0x00uy;
      LowStar.Buffer.upd response_buffer 6ul 0x00uy;
      let h7 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h7);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h7 response_buffer) 7);
      MODEL.prefix_step false (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h7 response_buffer) 7 0x00uy;
      LowStar.Buffer.upd response_buffer 7ul 0x00uy;
      let h8 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h8);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h8 response_buffer) 8);
      MODEL.prefix_step false (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h8 response_buffer) 8 0x00uy;
      LowStar.Buffer.upd response_buffer 8ul 0x00uy;
      let h9 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h9);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h9 response_buffer) 9);
      MODEL.prefix_step false (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h9 response_buffer) 9 0x00uy;
      LowStar.Buffer.upd response_buffer 9ul 0x00uy;
      let h10 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h10);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h10 response_buffer) 10);
      MODEL.prefix_step false (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h10 response_buffer) 10 0x00uy;
      LowStar.Buffer.upd response_buffer 10ul 0x00uy;
      let h11 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h11);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h11 response_buffer) 11);
      MODEL.prefix_step false (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h11 response_buffer) 11 0x00uy;
      LowStar.Buffer.upd response_buffer 11ul 0x00uy;
      let h12 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h12);
      assert (MODEL.response_prefix false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h12 response_buffer) 12);
      let h1 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h1);
      assert (MODEL.response_bytes false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h1 response_buffer));
      MODEL.success_result false (as_seq h0 response_buffer)
        (as_seq h0 s.sc_buf) (as_seq h1 response_buffer) request_len response_capacity;
      12ul
    end

#pop-options

val copy_question_bytes :
  request_buffer:buffer FStar.UInt8.t ->
  response_buffer:buffer FStar.UInt8.t ->
  question_len:FStar.UInt32.t ->
  idx:FStar.UInt32.t{FStar.UInt32.v idx <= FStar.UInt32.v question_len} ->
  ST unit
    (requires (fun h0 ->
      live h0 request_buffer /\
      live h0 response_buffer /\
      FStar.UInt32.v question_len <= 259 /\
      FStar.UInt32.v question_len <= LowStar.Buffer.length request_buffer - 12 /\
      FStar.UInt32.v question_len <= LowStar.Buffer.length response_buffer - 12))
    (ensures (fun h0 _ h1 ->
      modifies (loc_buffer response_buffer) h0 h1 /\
      live h1 response_buffer /\
      (loc_disjoint (loc_buffer request_buffer) (loc_buffer response_buffer) ==>
        live h1 request_buffer /\ as_seq h1 request_buffer == as_seq h0 request_buffer /\
        (12 <= LowStar.Buffer.length request_buffer /\
         12 <= LowStar.Buffer.length response_buffer ==>
          BYTES.copied_bytes (as_seq h0 response_buffer) (as_seq h0 request_buffer)
            (as_seq h1 response_buffer) (12 + FStar.UInt32.v idx) (12 + FStar.UInt32.v idx)
            (FStar.UInt32.v question_len - FStar.UInt32.v idx)))))
    (decreases (FStar.UInt32.v question_len - FStar.UInt32.v idx))

let rec copy_question_bytes request_buffer response_buffer question_len idx =
  if FStar.UInt32.eq idx question_len then
    ()
  else
    begin
      assert (FStar.UInt32.v idx < FStar.UInt32.v question_len);
      assert (FStar.UInt32.v idx < 259);
      assert (12 + FStar.UInt32.v idx < 4294967296);
      let src_idx = FStar.UInt32.add 12ul idx in
      let dst_idx = FStar.UInt32.add 12ul idx in
      assert (FStar.UInt32.v src_idx < LowStar.Buffer.length request_buffer);
      assert (FStar.UInt32.v dst_idx < LowStar.Buffer.length response_buffer);
      let byte = LowStar.Buffer.index request_buffer src_idx in
      LowStar.Buffer.upd response_buffer dst_idx byte;
      assert (FStar.UInt32.v idx + 1 <= FStar.UInt32.v question_len);
      assert (FStar.UInt32.v idx + 1 < 4294967296);
      let next_idx = FStar.UInt32.add idx 1ul in
      assert (FStar.UInt32.v next_idx = FStar.UInt32.v idx + 1);
      copy_question_bytes request_buffer response_buffer question_len next_idx
    end

#push-options "--fuel 4 --z3rlimit 60 --split_queries always"

let question_prefix_step_if (condition:Type0)
  (before input current:FStar.Seq.seq FStar.UInt8.t) (len count:nat) (byte:FStar.UInt8.t) : Lemma
  (requires (count < 12 /\ 12 <= FStar.Seq.length current /\
    (condition ==> QMODEL.response_prefix before input current len count /\ byte == QMODEL.header_byte input count)))
  (ensures (condition ==> QMODEL.response_prefix before input (FStar.Seq.upd current count byte) len (count + 1))) = ()

let question_success_result_if (condition:Type0)
  (before input after:FStar.Seq.seq FStar.UInt8.t) (request_len capacity:FStar.UInt32.t) : Lemma
  (requires (17 <= FStar.UInt32.v request_len /\ FStar.UInt32.v request_len <= 271 /\
    FStar.UInt32.v request_len <= FStar.UInt32.v capacity /\
    (condition ==> QMODEL.response_prefix before input after (FStar.UInt32.v request_len) 12)))
  (ensures (condition ==> QMODEL.response_result before input after request_len capacity request_len)) = ()

val prepare_worker_question_noerror_response_send :
  ctx_ptr:buffer stream_context ->
  response_buffer:buffer FStar.UInt8.t ->
  response_capacity:FStar.UInt32.t ->
  request_len:FStar.UInt32.t ->
  ST FStar.UInt32.t
    (requires (fun h0 ->
      live h0 ctx_ptr /\
      LowStar.Buffer.length ctx_ptr >= 1 /\
      live h0 response_buffer /\
      FStar.UInt32.v response_capacity <= LowStar.Buffer.length response_buffer /\
      (let ctx = FStar.Seq.index (LowStar.Buffer.as_seq h0 ctx_ptr) 0 in
       live h0 ctx.sc_buf /\
       FStar.UInt32.v request_len <= LowStar.Buffer.length ctx.sc_buf)))
    (ensures (fun h0 len h1 ->
      modifies (loc_buffer response_buffer) h0 h1 /\
      live h1 response_buffer /\
      len == QMODEL.response_length request_len response_capacity /\
      (FStar.UInt32.v len = 0 ==> modifies_none h0 h1) /\
      (let request = (FStar.Seq.index (as_seq h0 ctx_ptr) 0).sc_buf in
       loc_disjoint (loc_buffer request) (loc_buffer response_buffer) ==>
        live h1 request /\ as_seq h1 request == as_seq h0 request /\
        QMODEL.response_result (as_seq h0 response_buffer) (as_seq h0 request)
          (as_seq h1 response_buffer) request_len response_capacity len)))

let prepare_worker_question_noerror_response_send
  ctx_ptr
  response_buffer
  response_capacity
  request_len =
  let h0 = FStar.HyperStack.ST.get () in
  let s = LowStar.Buffer.index ctx_ptr 0ul in
  assert (s == FStar.Seq.index (as_seq h0 ctx_ptr) 0);
  if FStar.UInt32.lt request_len 17ul ||
     FStar.UInt32.lt 271ul request_len ||
     FStar.UInt32.lt response_capacity request_len then
    begin
      let h1 = FStar.HyperStack.ST.get () in
      assert (modifies_none h0 h1);
      assert (QMODEL.response_length request_len response_capacity == 0ul);
      assert (QMODEL.response_result (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
        (as_seq h1 response_buffer) request_len response_capacity 0ul);
      0ul
    end
  else
    begin
      assert (FStar.UInt32.v request_len <= LowStar.Buffer.length s.sc_buf);
      assert (FStar.UInt32.v request_len <= LowStar.Buffer.length response_buffer);
      assert (FStar.UInt32.v request_len >= 12);
      assert (FStar.UInt32.v request_len <= 271);
      assert (FStar.UInt32.v request_len - 12 < 4294967296);
      let question_len = FStar.UInt32.sub request_len 12ul in
      assert (FStar.UInt32.v question_len <= 259);
      assert (FStar.UInt32.v question_len <= LowStar.Buffer.length s.sc_buf - 12);
      assert (FStar.UInt32.v question_len <= LowStar.Buffer.length response_buffer - 12);
      assert (12 <= LowStar.Buffer.length response_buffer);
      assert (3 < LowStar.Buffer.length s.sc_buf);
      assert (0 < LowStar.Buffer.length response_buffer);
      assert (1 < LowStar.Buffer.length response_buffer);
      assert (2 < LowStar.Buffer.length response_buffer);
      assert (3 < LowStar.Buffer.length response_buffer);
      assert (4 < LowStar.Buffer.length response_buffer);
      assert (5 < LowStar.Buffer.length response_buffer);
      assert (6 < LowStar.Buffer.length response_buffer);
      assert (7 < LowStar.Buffer.length response_buffer);
      assert (8 < LowStar.Buffer.length response_buffer);
      assert (9 < LowStar.Buffer.length response_buffer);
      assert (10 < LowStar.Buffer.length response_buffer);
      assert (11 < LowStar.Buffer.length response_buffer);
      let id_hi = LowStar.Buffer.index s.sc_buf 0ul in
      let id_lo = LowStar.Buffer.index s.sc_buf 1ul in
      let request_flags_hi = LowStar.Buffer.index s.sc_buf 2ul in
      let request_flags_lo = LowStar.Buffer.index s.sc_buf 3ul in
      copy_question_bytes s.sc_buf response_buffer question_len 0ul;
      let hc = FStar.HyperStack.ST.get () in
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hc response_buffer) (FStar.UInt32.v request_len) 0);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hc response_buffer)
        (FStar.UInt32.v request_len) 0 id_hi;
      LowStar.Buffer.upd response_buffer 0ul id_hi;
      let hq1 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq1);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq1 response_buffer) (FStar.UInt32.v request_len) 1);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq1 response_buffer)
        (FStar.UInt32.v request_len) 1 id_lo;
      LowStar.Buffer.upd response_buffer 1ul id_lo;
      let hq2 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq2);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq2 response_buffer) (FStar.UInt32.v request_len) 2);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq2 response_buffer)
        (FStar.UInt32.v request_len) 2 (noerror_response_flags_hi request_flags_hi);
      LowStar.Buffer.upd response_buffer 2ul (noerror_response_flags_hi request_flags_hi);
      let hq3 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq3);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq3 response_buffer) (FStar.UInt32.v request_len) 3);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq3 response_buffer)
        (FStar.UInt32.v request_len) 3 (noerror_response_flags_lo request_flags_lo);
      LowStar.Buffer.upd response_buffer 3ul (noerror_response_flags_lo request_flags_lo);
      let hq4 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq4);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq4 response_buffer) (FStar.UInt32.v request_len) 4);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq4 response_buffer)
        (FStar.UInt32.v request_len) 4 0x00uy;
      LowStar.Buffer.upd response_buffer 4ul 0x00uy;
      let hq5 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq5);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq5 response_buffer) (FStar.UInt32.v request_len) 5);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq5 response_buffer)
        (FStar.UInt32.v request_len) 5 0x01uy;
      LowStar.Buffer.upd response_buffer 5ul 0x01uy;
      let hq6 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq6);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq6 response_buffer) (FStar.UInt32.v request_len) 6);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq6 response_buffer)
        (FStar.UInt32.v request_len) 6 0x00uy;
      LowStar.Buffer.upd response_buffer 6ul 0x00uy;
      let hq7 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq7);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq7 response_buffer) (FStar.UInt32.v request_len) 7);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq7 response_buffer)
        (FStar.UInt32.v request_len) 7 0x00uy;
      LowStar.Buffer.upd response_buffer 7ul 0x00uy;
      let hq8 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq8);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq8 response_buffer) (FStar.UInt32.v request_len) 8);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq8 response_buffer)
        (FStar.UInt32.v request_len) 8 0x00uy;
      LowStar.Buffer.upd response_buffer 8ul 0x00uy;
      let hq9 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq9);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq9 response_buffer) (FStar.UInt32.v request_len) 9);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq9 response_buffer)
        (FStar.UInt32.v request_len) 9 0x00uy;
      LowStar.Buffer.upd response_buffer 9ul 0x00uy;
      let hq10 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq10);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq10 response_buffer) (FStar.UInt32.v request_len) 10);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq10 response_buffer)
        (FStar.UInt32.v request_len) 10 0x00uy;
      LowStar.Buffer.upd response_buffer 10ul 0x00uy;
      let hq11 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq11);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq11 response_buffer) (FStar.UInt32.v request_len) 11);
      question_prefix_step_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq11 response_buffer)
        (FStar.UInt32.v request_len) 11 0x00uy;
      LowStar.Buffer.upd response_buffer 11ul 0x00uy;
      let hq12 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 hq12);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        QMODEL.response_prefix (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq hq12 response_buffer) (FStar.UInt32.v request_len) 12);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        live hq12 s.sc_buf /\ as_seq hq12 s.sc_buf == as_seq h0 s.sc_buf);
      question_success_result_if (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer))
        (as_seq h0 response_buffer) (as_seq h0 s.sc_buf) (as_seq hq12 response_buffer)
        request_len response_capacity;
      assert (live hq12 response_buffer);
      assert (QMODEL.response_length request_len response_capacity == request_len);
      assert (FStar.UInt32.v request_len > 0);
      let h1 = FStar.HyperStack.ST.get () in
      assert (modifies (loc_buffer response_buffer) h0 h1 /\ live h1 response_buffer);
      assert (loc_disjoint (loc_buffer s.sc_buf) (loc_buffer response_buffer) ==>
        live h1 s.sc_buf /\ as_seq h1 s.sc_buf == as_seq h0 s.sc_buf /\
        QMODEL.response_result (as_seq h0 response_buffer) (as_seq h0 s.sc_buf)
          (as_seq h1 response_buffer) request_len response_capacity request_len);
      request_len
    end

val prepare_worker_validated_minimal_response_send :
  ctx_ptr:buffer stream_context ->
  response_buffer:buffer FStar.UInt8.t ->
  response_capacity:FStar.UInt32.t ->
  request_len:FStar.UInt32.t ->
  ST FStar.UInt32.t
    (requires (fun h0 ->
      live h0 ctx_ptr /\
      LowStar.Buffer.length ctx_ptr >= 1 /\
      live h0 response_buffer /\
      FStar.UInt32.v response_capacity <= LowStar.Buffer.length response_buffer /\
      (let ctx = FStar.Seq.index (LowStar.Buffer.as_seq h0 ctx_ptr) 0 in
       live h0 ctx.sc_buf /\
       FStar.UInt32.v request_len <= LowStar.Buffer.length ctx.sc_buf)))
    (ensures (fun h0 len h1 ->
      modifies (loc_buffer response_buffer) h0 h1 /\
      live h1 response_buffer /\
      (len == 0ul \/ len == 12ul \/ len == request_len) /\
      (FStar.UInt32.v len = 0 ==> modifies_none h0 h1) /\
      (let request = (FStar.Seq.index (as_seq h0 ctx_ptr) 0).sc_buf in
       loc_disjoint (loc_buffer request) (loc_buffer response_buffer) ==>
        live h1 request /\ as_seq h1 request == as_seq h0 request /\
        QMODEL.selector_result (as_seq h0 response_buffer) (as_seq h0 request)
          (as_seq h1 response_buffer) request_len response_capacity len)))

let prepare_worker_validated_minimal_response_send
  ctx_ptr
  response_buffer
  response_capacity
  request_len =
  let s = LowStar.Buffer.index ctx_ptr 0ul in
  let id_valid = valid_doq_request_id s.sc_buf request_len in
  if not id_valid then 0ul else
  let valid =
    validate_minimal_uncompressed_question_request s.sc_buf request_len in
  if valid then
    prepare_worker_question_noerror_response_send
      ctx_ptr
      response_buffer
      response_capacity
      request_len
  else
    prepare_worker_minimal_error_response_send
      ctx_ptr
      response_buffer
      response_capacity
      request_len

#pop-options
