module DNS.Migration.PulseWorkerReady.Tests
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module G = FStar.Ghost
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module B = DNS.QUIC.StreamModel
module D = DNS.Worker.ReadyModel
module H = DNS.Migration.PulseWorkerMinimal
module Q = DNS.Migration.PulseWorkerQuestion
module M = DNS.Migration.PulseMultiplexer
module T = DNS.Migration.PulseMultiplexer.Tests
module P = DNS.Migration.PulseStream

fn build_for_phase (#relation:Q.validator_relation) (check:Q.validator relation)
  (mode:D.builder) (phase:option B.stream_phase)
  (request response:A.array U8.t) (capacity:U32.t)
  (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to response before
requires pure (U32.v capacity <= S.length before /\
  (match phase with Some (B.Processing n) -> U32.v n <= S.length input | _ -> True))
returns len:U32.t
ensures exists* after. A.pts_to request input ** A.pts_to response after **
  pure (D.result mode phase before input after capacity len)
{
  match phase {
    Some p -> {
      match p {
        B.Processing n -> {
          match mode {
            D.Formerr -> { H.prepare_error_response request response n capacity }
            D.EmptyNoerror -> { H.prepare_empty_noerror_response request response n capacity }
            D.Validated -> { Q.prepare_validated_response #relation check request response n capacity }
          }
        }
        _ -> { 0ul }
      }
    }
    None -> { 0ul }
  }
}

fn duplicate_id_stops_at_first_match (#relation:Q.validator_relation) (check:Q.validator relation)
  (mode:D.builder) (phase:B.stream_phase{not (B.Processing? phase)})
requires emp
ensures emp
{
  let mut bytes_a = [| 0xa5uy; 16sz |];
  let mut bytes_b = [| 0uy; 16sz |];
  let mut response = [| 0x79uy; 16sz |];
  let mut a = {P.sc_id = 4uL; P.sc_phase = phase; P.sc_buf = bytes_a};
  let mut b = {P.sc_id = 8uL; P.sc_phase = B.Processing 12ul; P.sc_buf = bytes_b};
  T.distinct_from_ids a b;
  b := {P.sc_id = 4uL; P.sc_phase = B.Processing 12ul; P.sc_buf = bytes_b};
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 2ul; M.cc_capacity = 2ul};
  let index = M.find_stream conn 4uL;
  assert (pure (index == 0ul));
  let selected = M.read_slot table index;
  assert (pure (selected.P.sc_phase == phase /\ selected.P.sc_buf == bytes_a));
  with input. assert A.pts_to bytes_a input;
  rewrite A.pts_to bytes_a input as A.pts_to selected.P.sc_buf input;
  with before. assert A.pts_to response before;
  let len = build_for_phase #relation check mode (Some selected.P.sc_phase) selected.P.sc_buf response 16ul;
  with after. assert A.pts_to response after;
  assert (pure (len == 0ul /\ before == after));
  rewrite A.pts_to selected.P.sc_buf input as A.pts_to bytes_a input;
  T.release_pair a b;
  ()
}
