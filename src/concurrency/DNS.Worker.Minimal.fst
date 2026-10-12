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
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))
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
    (ensures (fun h0 _ h1 -> modifies_none h0 h1))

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
      live h1 response_buffer))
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
    (ensures (fun h0 _ h1 ->
      modifies (loc_buffer response_buffer) h0 h1 /\
      live h1 response_buffer))

let prepare_worker_question_noerror_response_send
  ctx_ptr
  response_buffer
  response_capacity
  request_len =
  let s = LowStar.Buffer.index ctx_ptr 0ul in
  if FStar.UInt32.lt request_len 17ul ||
     FStar.UInt32.lt 271ul request_len ||
     FStar.UInt32.lt response_capacity request_len then
    0ul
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
      LowStar.Buffer.upd response_buffer 0ul id_hi;
      LowStar.Buffer.upd response_buffer 1ul id_lo;
      LowStar.Buffer.upd response_buffer 2ul (noerror_response_flags_hi request_flags_hi);
      LowStar.Buffer.upd response_buffer 3ul (noerror_response_flags_lo request_flags_lo);
      LowStar.Buffer.upd response_buffer 4ul 0x00uy;
      LowStar.Buffer.upd response_buffer 5ul 0x01uy;
      LowStar.Buffer.upd response_buffer 6ul 0x00uy;
      LowStar.Buffer.upd response_buffer 7ul 0x00uy;
      LowStar.Buffer.upd response_buffer 8ul 0x00uy;
      LowStar.Buffer.upd response_buffer 9ul 0x00uy;
      LowStar.Buffer.upd response_buffer 10ul 0x00uy;
      LowStar.Buffer.upd response_buffer 11ul 0x00uy;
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
    (ensures (fun h0 _ h1 ->
      modifies (loc_buffer response_buffer) h0 h1 /\
      live h1 response_buffer))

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
