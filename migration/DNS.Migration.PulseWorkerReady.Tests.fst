module DNS.Migration.PulseWorkerReady.Tests
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module G = FStar.Ghost
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module B = DNS.QUIC.StreamModel
module W = DNS.Migration.PulseWorkerReady
module Q = DNS.Migration.PulseWorkerQuestion
module M = DNS.Migration.PulseMultiplexer
module T = DNS.Migration.PulseMultiplexer.Tests
module P = DNS.Migration.PulseStream

noextract
let fixed (code:U8.t) : W.parser_relation = fun _ _ result -> result == code

fn report (code:U8.t) (request:A.array U8.t) (length:U32.t)
  (#input:G.erased (S.seq U8.t))
requires A.pts_to request input ** pure (U32.v length <= S.length input /\ U32.v length <= 65535)
returns result:U8.t
ensures A.pts_to request input ** pure (fixed code input length result)
{
  code
}

fn unavailable (#relation:Q.validator_relation) (check:Q.validator relation)
  (code:U8.t{code <> 1uy /\ code <> 2uy}) (n:U32.t{U32.v n <= 65535})
  (request response:A.array U8.t) (capacity:U32.t)
  (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to response before
requires pure (U32.v capacity <= S.length before /\ U32.v n <= S.length input)
ensures A.pts_to request input ** A.pts_to response before
{
  let len = W.build_for_phase #relation check #(fixed code) (report code)
    3uy (B.Processing n) request response capacity;
  with after. assert A.pts_to response after;
  assert (pure (len == 0ul /\ before == after));
  rewrite A.pts_to response after as A.pts_to response before;
}

fn duplicate_id_stops_at_first_match (#relation:Q.validator_relation) (check:Q.validator relation)
  (mode:U8.t) (phase:B.stream_phase{not (B.Processing? phase)})
requires emp
ensures emp
{
  let mut bytes_a = [| 0xa5uy; 65535sz |];
  let mut bytes_b = [| 0uy; 65535sz |];
  let mut response = [| 0x79uy; 16sz |];
  let mut a = {P.sc_id = 4uL; P.sc_phase = phase; P.sc_buf = bytes_a};
  let mut b = {P.sc_id = 8uL; P.sc_phase = B.Processing 12ul; P.sc_buf = bytes_b};
  T.distinct_from_ids a b;
  b := {P.sc_id = 4uL; P.sc_phase = B.Processing 12ul; P.sc_buf = bytes_b};
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 2ul; M.cc_capacity = 2ul};
  with input. assert A.pts_to bytes_a input;
  with before. assert A.pts_to response before;
  with c. assert R.pts_to conn c;
  with slots. assert A.pts_to table slots;
  with state. assert M.contexts (T.pair a b) state;
  rewrite emp as W.selected c slots state 2 input;
  let miss = W.dispatch #relation check #(fixed 1uy) (report 1uy) mode conn 8uL response 16ul
    #c #slots #(T.pair a b) #state #2 #input;
  with unchanged. assert A.pts_to response unchanged;
  assert (pure (miss == 0ul /\ before == unchanged));
  rewrite W.selected c slots state 2 input as emp;
  rewrite A.pts_to bytes_a input as W.selected c slots state 0 input;
  let len = W.dispatch #relation check #(fixed 1uy) (report 1uy) mode conn 4uL response 16ul
    #c #slots #(T.pair a b) #state #0 #input;
  with after. assert A.pts_to response after;
  assert (pure (len == 0ul /\ before == after));
  rewrite W.selected c slots state 0 input as A.pts_to bytes_a input;
  T.release_pair a b;
  ()
}

fn second_slot_formerr (#relation:Q.validator_relation) (check:Q.validator relation)
requires emp
ensures emp
{
  let mut bytes_a = [| 0xa5uy; 65535sz |];
  let mut bytes_b = [| 0x34uy; 65535sz |];
  let mut response = [| 0x79uy; 16sz |];
  let mut a = {P.sc_id = 4uL; P.sc_phase = B.Processing 12ul; P.sc_buf = bytes_a};
  let mut b = {P.sc_id = 8uL; P.sc_phase = B.Processing 12ul; P.sc_buf = bytes_b};
  T.distinct_from_ids a b;
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 2ul; M.cc_capacity = 2ul};
  with input. assert A.pts_to bytes_b input;
  with c. assert R.pts_to conn c;
  with slots. assert A.pts_to table slots;
  with state. assert M.contexts (T.pair a b) state;
  rewrite A.pts_to bytes_b input as W.selected c slots state 1 input;
  let len = W.dispatch #relation check #(fixed 0uy) (report 0uy) 1uy conn 8uL response 12ul
    #c #slots #(T.pair a b) #state #1 #input;
  rewrite W.selected c slots state 1 input as A.pts_to bytes_b input;
  let id = response.(0sz);
  let flags = response.(3sz);
  let tail = response.(12sz);
  let other = bytes_a.(0sz);
  let source = bytes_b.(0sz);
  assert (pure (len == 12ul /\ id == 0x34uy /\ flags == 1uy /\ tail == 0x79uy /\
    other == 0xa5uy /\ source == 0x34uy));
  T.release_pair a b;
  ()
}

[@@expect_failure [19]]
fn cannot_change_parser_input (request:A.array U8.t) (length:U32.t)
  (#input:G.erased (S.seq U8.t))
requires A.pts_to request input ** pure (U32.v length <= S.length input /\
  U32.v length == 17 /\ S.index input 12 == 0uy)
returns code:U8.t
ensures A.pts_to request input
{
  request.(12sz) <- 1uy;
  1uy
}
