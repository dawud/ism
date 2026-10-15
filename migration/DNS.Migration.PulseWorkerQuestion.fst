module DNS.Migration.PulseWorkerQuestion
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module SZ = FStar.SizeT
module CAST = FStar.Int.Cast
module R = Pulse.Lib.Reference
module M = DNS.Worker.QuestionModel
module H = DNS.Migration.PulseWorkerMinimal
module B = DNS.Migration.PulseStream

#push-options "--fuel 4 --z3rlimit 30"

type validator_relation = S.seq U8.t -> nat -> nat -> nat -> U8.t -> prop

(* The Pulse callback contract requires unchanged request bytes and a bounded question window.
   This module assumes no callback implementation.
   The result relation does not imply DNS validity. *)
type validator (relation:validator_relation) =
  request:A.array U8.t -> qname_len:U32.t -> offset:U32.t -> length:U32.t ->
  #input:G.erased (S.seq U8.t) ->
  stt U8.t
    (A.pts_to request input ** pure (U32.v offset == 12 /\
      0 < U32.v qname_len /\ U32.v qname_len <= 255 /\
      U32.v length == U32.v qname_len + 4 /\
      U32.v offset + U32.v length <= S.length input))
    (fun code -> A.pts_to request input **
      pure (relation input (U32.v qname_len) (U32.v offset) (U32.v length) code))

noextract
let validation_result (relation:validator_relation) (input:S.seq U8.t)
  (length:U32.t) (accepted:bool) : prop =
  if M.eligible input length then
    exists code. relation input (M.scan input (U32.v length) 12 0) 12 (U32.v length - 12) code /\
      accepted == not (U8.eq code 0uy)
  else accepted == false

fn rec scan (request:A.array U8.t) (length pos consumed:U32.t)
  (#input:G.erased (S.seq U8.t))
requires A.pts_to request input ** pure (U32.v length <= S.length input /\
  U32.v length <= 271 /\ U32.v pos <= U32.v length /\ U32.v consumed <= 255)
returns result:U32.t
ensures A.pts_to request input ** pure (U32.v length <= S.length input /\
  U32.v length <= 271 /\ U32.v pos <= U32.v length /\ U32.v consumed <= 255 /\
  U32.v result <= 255 /\
  U32.v result == M.scan input (U32.v length) (U32.v pos) (U32.v consumed))
decreases (U32.v length - U32.v pos)
{
  if (U32.gte pos length) { 0ul } else {
    A.pts_to_len request;
    let byte = request.(SZ.uint32_to_sizet pos);
    let label_len = CAST.uint8_to_uint32 byte;
    if (U32.eq label_len 0ul) {
      if (U32.lt consumed 255ul) { U32.add consumed 1ul } else { 0ul }
    } else if (U32.gt label_len 63ul) { 0ul } else {
      let step = U32.add 1ul label_len;
      let next_pos = U32.add pos step;
      let next_consumed = U32.add consumed step;
      if (U32.gt next_pos length || U32.gt next_consumed 255ul) { 0ul } else {
        scan request length next_pos next_consumed
      }
    }
  }
}

fn valid_id (request:A.array U8.t) (length:U32.t) (#input:G.erased (S.seq U8.t))
requires A.pts_to request input ** pure (U32.v length <= S.length input)
returns valid:bool
ensures A.pts_to request input ** pure (valid == M.valid_id input length)
{
  if (U32.lt length 12ul) { false } else {
    let hi = request.(0sz);
    let lo = request.(1sz);
    U8.eq hi 0uy && U8.eq lo 0uy
  }
}

fn validate_request (#relation:validator_relation) (check:validator relation)
  (request:A.array U8.t) (length:U32.t) (#input:G.erased (S.seq U8.t))
requires A.pts_to request input ** pure (U32.v length <= S.length input)
returns accepted:bool
ensures A.pts_to request input ** pure (validation_result relation input length accepted /\
  (accepted ==> M.eligible input length))
{
  let id_valid = valid_id request length;
  if (not id_valid || U32.lt length 17ul || U32.gt length 271ul) { false } else {
    let qd_hi = request.(4sz);
    let qd_lo = request.(5sz);
    let an_hi = request.(6sz);
    let an_lo = request.(7sz);
    let ns_hi = request.(8sz);
    let ns_lo = request.(9sz);
    let ar_hi = request.(10sz);
    let ar_lo = request.(11sz);
    if (U8.eq qd_hi 0uy && U8.eq qd_lo 1uy && U8.eq an_hi 0uy && U8.eq an_lo 0uy &&
        U8.eq ns_hi 0uy && U8.eq ns_lo 0uy && U8.eq ar_hi 0uy && U8.eq ar_lo 0uy) {
      let qname_len = scan request length 12ul 0ul;
      if (U32.eq qname_len 0ul || not (U32.eq (U32.add qname_len 16ul) length)) { false } else {
        let code = check request qname_len 12ul (U32.sub length 12ul);
        not (U8.eq code 0uy)
      }
    } else { false }
  }
}

fn prepare_question_response (request destination:A.array U8.t)
  (request_len capacity:U32.t) (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to destination before
requires pure (U32.v request_len <= S.length input /\ U32.v capacity <= S.length before)
returns result:U32.t
ensures exists* after.
  A.pts_to request input ** A.pts_to destination after **
  pure (M.response_result before input after request_len capacity result)
{
  if (U32.lt request_len 17ul || U32.gt request_len 271ul || U32.lt capacity request_len) {
    0ul
  } else {
    A.pts_to_len request;
    A.pts_to_len destination;
    let id_hi = request.(0sz);
    let id_lo = request.(1sz);
    let request_hi = request.(2sz);
    let request_lo = request.(3sz);
    let flags_hi = U8.logor 0x80uy (U8.logand request_hi 0x79uy);
    let flags_lo = U8.logand request_lo 0x10uy;
    B.copy_range request destination 12sz 12sz (SZ.uint32_to_sizet (U32.sub request_len 12ul));
    with copied. assert A.pts_to destination copied;
    M.copied_prefix before input copied (U32.v request_len);
    let mut i = 0sz;
    while (SZ.lt !i 12sz)
    invariant exists* (n:SZ.t) (current:S.seq U8.t).
      R.pts_to i n ** A.pts_to request input ** A.pts_to destination current **
      pure (M.response_prefix before input current (U32.v request_len) (SZ.v n))
    decreases (12 - SZ.v !i)
    {
      let n = !i;
      with current. assert A.pts_to destination current;
      let byte = (if SZ.eq n 0sz then id_hi else if SZ.eq n 1sz then id_lo else
        if SZ.eq n 2sz then flags_hi else if SZ.eq n 3sz then flags_lo else
        if SZ.eq n 5sz then 1uy else 0uy);
      assert (pure (byte == M.header_byte input (SZ.v n)));
      M.prefix_step before input current (U32.v request_len) (SZ.v n) byte;
      destination.(n) <- byte;
      i := SZ.add n 1sz;
    };
    request_len
  }
}

fn prepare_validated_response (#relation:validator_relation) (check:validator relation)
  (request destination:A.array U8.t) (request_len capacity:U32.t)
  (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to destination before
requires pure (U32.v request_len <= S.length input /\ U32.v capacity <= S.length before)
returns result:U32.t
ensures exists* after.
  A.pts_to request input ** A.pts_to destination after **
  pure (exists (accepted:bool). validation_result relation input request_len accepted /\
    M.selected_result accepted before input after request_len capacity result)
{
  let id_valid = valid_id request request_len;
  if (not id_valid) {
    assert (pure (validation_result relation input request_len false /\
      M.selected_result false before input before request_len capacity 0ul));
    0ul
  } else {
    let accepted = validate_request check request request_len;
    if accepted {
      prepare_question_response request destination request_len capacity
    } else {
      H.prepare_error_response request destination request_len capacity
    }
  }
}

#pop-options
