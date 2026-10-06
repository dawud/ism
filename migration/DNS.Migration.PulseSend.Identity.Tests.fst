module DNS.Migration.PulseSend.Identity.Tests
#lang-pulse
(* Client-side lifecycle/replay proofs, checked against the sealed interface. *)
#set-options "--z3rlimit 100"

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module R = Pulse.Lib.Reference
module B = Pulse.Lib.Box
module A = Pulse.Lib.Array
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U64 = FStar.UInt64
module P = DNS.Migration.PulseStream
module M = DNS.Migration.PulseMultiplexer
module T = DNS.Migration.PulseMultiplexer.Tests
module F = DNS.QUIC.StreamModel
module E = DNS.Migration.PulseSend

[@@expect_failure [228]]
fn cannot_reset_idle_generation (slot:E.send_slot) (#issued:G.erased U64.t)
requires E.idle slot issued
ensures E.idle slot issued
{
  B.op_Colon_Equals slot {E.issued = 0uL; E.active = None};
}

[@@expect_failure [228]]
fn cannot_destroy_pending (slot:E.send_slot) (cp:R.ref M.connection_context)
  (d:E.descriptor) (#bytes:G.erased (S.seq U8.t))
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot)
requires E.pending slot d bytes ** E.reserved_connection slot cp d ((G.reveal state) d.E.context) c slots pool state
ensures E.pending slot d bytes ** E.reserved_connection slot cp d ((G.reveal state) d.E.context) c slots pool state
{
  E.destroy_slot slot;
}

(* Any earlier generation, for either outcome, leaves the entire current
   reservation and response sealed. This is not just a two-send example. *)
fn reject_any_older_generation (slot:E.send_slot) (cp:R.ref M.connection_context)
  (n:E.notification) (outcome:E.outcome) (#d:G.erased E.descriptor)
  (#bytes:G.erased (S.seq U8.t)) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot)
requires E.pending slot d bytes ** E.reserved_connection slot cp d saved c slots pool state
requires pure (U64.v n.E.notified_generation < U64.v d.E.generation)
ensures E.pending slot d bytes ** E.reserved_connection slot cp d saved c slots pool state
{
  E.older_notification_rejected n d;
  let accepted = E.finish_send slot cp n outcome;
  assert (pure (not accepted));
  if (accepted) { unreachable(); }
}

fn same_id_context_and_buffer_reuse (first_outcome second_outcome:E.outcome)
requires emp
ensures emp
{
  let mut ma = [| 1uy; 16sz |];
  let mut mb = [| 2uy; 16sz |];
  let mut a = {P.sc_id = 42uL; P.sc_phase = F.Processing 12ul; P.sc_buf = ma};
  let mut b = {P.sc_id = 99uL; P.sc_phase = F.Done; P.sc_buf = mb};
  T.distinct_from_ids a b;
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 1ul; M.cc_capacity = 2ul};
  let slot = E.create_slot 0uL;
  let mut response = [| 0xa5uy; 20sz |];
  let initial_replay = E.reject_idle_notification slot {E.notified_id = 42uL; E.notified_generation = 0uL} first_outcome;
  assert (pure (not initial_replay));
  let first = E.begin_send slot conn response 14ul 42uL true;
  assert (pure (Some? first));
  match first {
    None -> { unreachable(); }
    Some d1 -> {
      assert (pure (d1.E.context == a /\ d1.E.generation == 1uL));
      let old = E.notification_for d1;
      let done1 = E.finish_send slot conn old first_outcome;
      assert (pure done1);
      if (done1) {
        with bytes1. assert A.pts_to d1.E.data bytes1;
        rewrite A.pts_to d1.E.data bytes1 as A.pts_to response bytes1;
        let duplicate = E.reject_idle_notification slot old second_outcome;
        assert (pure (not duplicate));
        response.(0sz) <- 0x79uy;
        let reopened = M.allocate_stream conn 42uL;
        assert (pure (reopened == 0ul));
        let second = E.begin_send slot conn response 14ul 42uL false;
        assert (pure (Some? second));
        match second {
          None -> { unreachable(); }
          Some d2 -> {
            assert (pure (d2.E.context == a /\ d2.E.data == d1.E.data /\
              d2.E.stream_id == d1.E.stream_id /\ d2.E.generation == 2uL));
            with replay_bytes replay_saved replay_c replay_slots replay_pool replay_state.
              assert E.pending slot d2 replay_bytes **
                E.reserved_connection slot conn d2 replay_saved replay_c replay_slots replay_pool replay_state;
            reject_any_older_generation slot conn old first_outcome
              #d2 #replay_bytes #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
            reject_any_older_generation slot conn old second_outcome
              #d2 #replay_bytes #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
            (* A guessed future generation and a wrong ID with the right
               generation must both preserve the reservation too. *)
            let future = E.finish_send slot conn {E.notified_id = 42uL; E.notified_generation = 3uL} first_outcome
              #d2 #replay_bytes #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
            assert (pure (not future));
            if (future) { unreachable(); } else {
              let wrong_id = E.finish_send slot conn {E.notified_id = 99uL; E.notified_generation = 2uL} second_outcome
                #d2 #replay_bytes #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
              assert (pure (not wrong_id));
              if (wrong_id) { unreachable(); } else {
                let view = E.inspect_pending slot conn #d2 #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
                assert (pure (view == d2));
                let found = E.find_while_pending slot conn 42uL #d2 #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
                assert (pure (found == 0ul));
                let done2 = E.finish_send slot conn (E.notification_for d2) second_outcome
                  #d2 #replay_bytes #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
                assert (pure done2);
                if (done2) {
                  with bytes2. assert A.pts_to d2.E.data bytes2;
                  rewrite A.pts_to d2.E.data bytes2 as A.pts_to response bytes2;
                  let replay2 = E.reject_idle_notification slot (E.notification_for d2) first_outcome;
                  assert (pure (not replay2));
                  let current = !conn;
                  let head = response.(0sz);
                  let tail = response.(19sz);
                  assert (pure (current.M.cc_num == 0ul /\ head == 0x79uy /\ tail == 0xa5uy));
                  response.(19sz) <- 0uy;
                  E.destroy_slot slot;
                  T.release_pair a b #replay_state;
                  with va vb. assert R.pts_to a va ** R.pts_to b vb;
                  rewrite R.pts_to a va as
                    R.pts_to a ({P.sc_id = 42uL; P.sc_phase = F.ReadingLength; P.sc_buf = ma});
                  rewrite R.pts_to b vb as
                    R.pts_to b ({P.sc_id = 99uL; P.sc_phase = F.Done; P.sc_buf = mb});
                  let final_a = !a;
                  let final_b = !b;
                  assert (pure (final_a.P.sc_id == 42uL /\ final_a.P.sc_phase == F.ReadingLength /\
                    final_a.P.sc_buf == ma /\ final_b.P.sc_id == 99uL /\ final_b.P.sc_phase == F.Done));
                  ()
                } else { unreachable(); }
              }
            }
          }
        }
      } else { unreachable(); }
    }
  }
}

fn last_generation_then_exhaustion (outcome:E.outcome)
requires emp
ensures emp
{
  let mut ma = [| 1uy; 16sz |];
  let mut mb = [| 2uy; 16sz |];
  let mut a = {P.sc_id = 42uL; P.sc_phase = F.Processing 12ul; P.sc_buf = ma};
  let mut b = {P.sc_id = 99uL; P.sc_phase = F.Done; P.sc_buf = mb};
  T.distinct_from_ids a b;
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 1ul; M.cc_capacity = 2ul};
  let slot = E.create_slot 18446744073709551614uL;
  let mut response = [| 0xa5uy; 14sz |];
  (* Missing lookup does not consume the final available identity. *)
  let missing = E.begin_send slot conn response 14ul 77uL true;
  assert (pure (None? missing));
  match missing {
    Some _ -> { unreachable(); }
    None -> {
      let started = E.begin_send slot conn response 14ul 42uL true;
      assert (pure (Some? started));
      match started {
        None -> { unreachable(); }
        Some d -> {
          assert (pure (d.E.generation == 18446744073709551615uL));
          with replay_bytes replay_saved replay_c replay_slots replay_pool replay_state.
            assert E.pending slot d replay_bytes **
              E.reserved_connection slot conn d replay_saved replay_c replay_slots replay_pool replay_state;
          reject_any_older_generation slot conn {E.notified_id = 42uL; E.notified_generation = 0uL} outcome
            #d #replay_bytes #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
          let completed = E.finish_send slot conn (E.notification_for d) outcome
            #d #replay_bytes #replay_saved #replay_c #replay_slots #replay_pool #replay_state;
          assert (pure completed);
          if (completed) {
            with bytes. assert A.pts_to d.E.data bytes;
            rewrite A.pts_to d.E.data bytes as A.pts_to response bytes;
            let reopened = M.allocate_stream conn 42uL;
            assert (pure (reopened == 0ul));
            let exhausted = E.begin_send slot conn response 14ul 42uL true;
            assert (pure (None? exhausted));
            match exhausted {
              Some _ -> { unreachable(); }
              None -> {
                let again = E.begin_send slot conn response 0ul 42uL false;
                assert (pure (None? again));
                match again {
                  Some _ -> { unreachable(); }
                  None -> {
                    let replay = E.reject_idle_notification slot (E.notification_for d) outcome;
                    assert (pure (not replay));
                    let current = !conn;
                    let first_byte = response.(0sz);
                    let last_byte = response.(13sz);
                    assert (pure (current.M.cc_num == 1ul /\ first_byte == 0xa5uy /\ last_byte == 0xa5uy));
                    response.(0sz) <- 0uy;
                    E.destroy_slot slot;
                    T.release_pair a b;
                    ()
                  }
                }
              }
            }
          } else { unreachable(); }
        }
      }
    }
  }
}

fn all_outcomes ()
requires emp
ensures emp
{
  same_id_context_and_buffer_reuse E.SendCompleted E.SendCompleted;
  same_id_context_and_buffer_reuse E.SendCompleted E.SendDropped;
  same_id_context_and_buffer_reuse E.SendDropped E.SendCompleted;
  same_id_context_and_buffer_reuse E.SendDropped E.SendDropped;
  last_generation_then_exhaustion E.SendCompleted;
  last_generation_then_exhaustion E.SendDropped;
}
