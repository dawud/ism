module DNS.Migration.PulseWorkerQuestion.Tests
#lang-pulse

#set-options "--fuel 4 --z3rlimit 30"

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module P = DNS.Migration.PulseWorkerQuestion
module M = DNS.Worker.QuestionModel
module T = DNS.Worker.QuestionModel.Tests
module H = DNS.Worker.MinimalModel.Tests

noextract
let fixed_result (expected:U8.t) : P.validator_relation =
  fun _ _ _ _ code -> code == expected

(* The fixed-result callback is a proof-client test model, not EverParse. *)
fn fixed_validator (expected:U8.t) (request:A.array U8.t) (qname_len offset length:U32.t)
  (#input:G.erased (S.seq U8.t))
requires A.pts_to request input ** pure (U32.v offset == 12 /\
  0 < U32.v qname_len /\ U32.v qname_len <= 255 /\ U32.v length == U32.v qname_len + 4 /\
  U32.v offset + U32.v length <= S.length input)
returns code:U8.t
ensures A.pts_to request input **
  pure (fixed_result expected input (U32.v qname_len) (U32.v offset) (U32.v length) code)
{
  expected
}

let fixed_selection (expected:U8.t) (before input after:S.seq U8.t)
  (length capacity result:U32.t) : Lemma
  (requires (exists (accepted:bool).
    P.validation_result (fixed_result expected) input length accepted /\
    M.selected_result accepted before input after length capacity result))
  (ensures (M.selected_result (M.eligible input length && not (U8.eq expected 0uy))
    before input after length capacity result)) = ()

fn run_selector (expected:U8.t) (request destination:A.array U8.t) (length capacity:U32.t)
  (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to destination before **
  pure (U32.v length <= S.length input /\ U32.v capacity <= S.length before)
returns result:U32.t
ensures exists* after. A.pts_to request input ** A.pts_to destination after **
  pure (M.selected_result (M.eligible input length && not (U8.eq expected 0uy))
    before input after length capacity result)
{
  let result = P.prepare_validated_response #(fixed_result expected) (fixed_validator expected)
    request destination length capacity;
  with after. assert A.pts_to destination after;
  fixed_selection expected before input after length capacity result;
  result
}

fn root_response_and_source_tail_frame ()
requires emp
ensures emp
{
  let mut request = [| 0uy; 19sz |];
  request.(5sz) <- 1uy;
  request.(14sz) <- 1uy;
  request.(16sz) <- 1uy;
  request.(18sz) <- 0xfeuy;
  let mut response = [| 0xa5uy; 21sz |];
  let mut unrelated = 42ul;
  with input. assert A.pts_to request input;
  with before. assert A.pts_to response before;
  T.root_eligible input;
  H.empty_noerror_cleared_flags input;
  let len = run_selector 1uy
    request response 17ul 17ul;
  with after. assert A.pts_to response after;
  assert (pure (M.response_result before input after 17ul 17ul len /\ len == 17ul));
  M.success_byte before input after 17ul 17ul len 2;
  M.success_byte before input after 17ul 17ul len 3;
  let flags_hi = response.(2sz);
  let flags_lo = response.(3sz);
  let count = response.(5sz);
  let root = response.(12sz);
  let qtype = response.(14sz);
  let qclass = response.(16sz);
  let tail = response.(17sz);
  let last = response.(20sz);
  let source = request.(18sz);
  let source_flags = request.(2sz);
  let frame = !unrelated;
  assert (pure (flags_hi == 0x80uy /\ flags_lo == 0uy /\ count == 1uy /\ root == 0uy /\
    qtype == 1uy /\ qclass == 1uy /\ tail == 0xa5uy /\ last == 0xa5uy /\
    source == 0xfeuy /\ source_flags == 0uy /\ frame == 42ul));
  ()
}

fn validator_failure_and_capacity_selection ()
requires emp
ensures emp
{
  let mut request = [| 0uy; 17sz |];
  request.(5sz) <- 1uy;
  let mut response = [| 0xa5uy; 19sz |];
  with input. assert A.pts_to request input;
  T.root_eligible input;
  let short = run_selector 0xffuy
    request response 17ul 16ul;
  let untouched = response.(0sz);
  assert (pure (short == 0ul /\ untouched == 0xa5uy));
  let rejected = run_selector 0uy
    request response 17ul 16ul;
  let flags_hi = response.(2sz);
  let flags_lo = response.(3sz);
  let count = response.(5sz);
  let question = response.(12sz);
  assert (pure (rejected == 12ul /\ flags_hi == 0x81uy /\ flags_lo == 1uy /\
    count == 0uy /\ question == 0xa5uy));
  let no_header = run_selector 0uy
    request response 17ul 11ul;
  let retained = response.(3sz);
  assert (pure (no_header == 0ul /\ retained == 1uy));
  ()
}

fn local_rejection_and_zero_id ()
requires emp
ensures emp
{
  let mut request = [| 0uy; 18sz |];
  let mut response = [| 0xa5uy; 19sz |];
  let counts = run_selector 1uy
    request response 17ul 19ul;
  let error = response.(3sz);
  assert (pure (counts == 12ul /\ error == 1uy));
  request.(5sz) <- 1uy;
  request.(12sz) <- 0xc0uy;
  let compressed = run_selector 1uy
    request response 17ul 19ul;
  request.(12sz) <- 0uy;
  let trailing = run_selector 1uy
    request response 18ul 19ul;
  let short = run_selector 1uy
    request response 16ul 19ul;
  request.(0sz) <- 1uy;
  response.(0sz) <- 0xa5uy;
  let bad_id = run_selector 1uy
    request response 17ul 19ul;
  let below_header = run_selector 1uy
    request response 11ul 19ul;
  let unchanged = response.(0sz);
  assert (pure (compressed == 12ul /\ trailing == 12ul /\ short == 12ul /\
    bad_id == 0ul /\ below_header == 0ul /\ unchanged == 0xa5uy));
  ()
}

fn maximum_name_and_capacity ()
requires emp
ensures emp
{
  let mut request = [| 0uy; 272sz |];
  request.(2sz) <- 0xffuy;
  request.(3sz) <- 0xffuy;
  request.(5sz) <- 1uy;
  request.(12sz) <- 63uy;
  request.(76sz) <- 63uy;
  request.(140sz) <- 63uy;
  request.(204sz) <- 61uy;
  request.(270sz) <- 0xaauy;
  let mut response = [| 0xa5uy; 273sz |];
  with input. assert A.pts_to request input;
  with before. assert A.pts_to response before;
  assert (pure (M.valid_id input 271ul));
  assert (pure (M.header_shape input));
  T.maximum_eligible input;
  H.empty_noerror_set_flags input;
  let short = run_selector 1uy
    request response 271ul 270ul;
  let untouched = response.(270sz);
  assert (pure (short == 0ul /\ untouched == 0xa5uy));
  let len = run_selector 1uy
    request response 271ul 271ul;
  with after. assert A.pts_to response after;
  assert (pure (M.response_result before input after 271ul 271ul len /\ len == 271ul));
  M.success_byte before input after 271ul 271ul len 2;
  M.success_byte before input after 271ul 271ul len 3;
  let flags_hi = response.(2sz);
  let flags_lo = response.(3sz);
  let first_label = response.(12sz);
  let last = response.(270sz);
  let tail = response.(271sz);
  let source = request.(270sz);
  assert (pure (flags_hi == 0xf9uy /\ flags_lo == 0x10uy /\ first_label == 63uy /\
    last == 0xaauy /\ tail == 0xa5uy /\ source == 0xaauy));
  ()
}

fn name_overflow_and_overlong_request ()
requires emp
ensures emp
{
  let mut request = [| 0uy; 272sz |];
  request.(5sz) <- 1uy;
  request.(12sz) <- 63uy;
  request.(76sz) <- 63uy;
  request.(140sz) <- 63uy;
  request.(204sz) <- 62uy;
  let mut response = [| 0xa5uy; 273sz |];
  with overflow. assert A.pts_to request overflow;
  T.name_overflow overflow;
  let invalid = run_selector 1uy
    request response 271ul 271ul;
  let error = response.(3sz);
  assert (pure (invalid == 12ul /\ error == 1uy));
  A.pts_to_len request;
  A.pts_to_len response;
  let overlong = run_selector 1uy
    request response 272ul 272ul;
  assert (pure (overlong == 12ul));
  ()
}

fn empty_storage ()
requires emp
ensures emp
{
  let mut request = [| 0uy; 0sz |];
  let mut response = [| 0uy; 0sz |];
  let len = run_selector 1uy
    request response 0ul 0ul;
  assert (pure (len == 0ul));
  ()
}

[@@expect_failure [228]]
fn cannot_alias (buffer:A.array U8.t) (#bytes:G.erased (S.seq U8.t))
requires A.pts_to buffer bytes ** pure (S.length bytes >= 17)
ensures exists* after. A.pts_to buffer after
{
  let _ = P.prepare_validated_response #(fixed_result 1uy) (fixed_validator 1uy)
    buffer buffer 17ul 17ul;
  ()
}

[@@expect_failure [19]]
fn cannot_change_validator_input (request:A.array U8.t) (#input:G.erased (S.seq U8.t))
requires A.pts_to request input ** pure (S.length input >= 17 /\ S.index input 12 == 0uy)
returns code:U8.t
ensures A.pts_to request input
{
  request.(12sz) <- 1uy;
  1uy
}
