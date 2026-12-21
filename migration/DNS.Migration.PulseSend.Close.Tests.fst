module DNS.Migration.PulseSend.Close.Tests
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module R = Pulse.Lib.Reference
module S = FStar.Seq
module G = FStar.Ghost
module P = DNS.Migration.PulseStream
module M = DNS.Migration.PulseMultiplexer
module T = DNS.Migration.PulseMultiplexer.Tests
module F = DNS.QUIC.StreamModel
module E = DNS.Migration.PulseSend

[@@expect_failure [228]]
fn cannot_dispatch_close_pending (slot:E.send_slot) (cp:R.ref M.connection_context)
  (d:E.descriptor) (#bytes:G.erased (S.seq FStar.UInt8.t))
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot)
requires E.pending slot d bytes ** E.reserved_connection slot cp d ((G.reveal state) d.E.context) c slots pool state
ensures E.pending slot d bytes ** E.reserved_connection slot cp d ((G.reveal state) d.E.context) c slots pool state
{
  let _ = M.dispatch_close cp d.E.stream_id;
  ()
}

fn dispatch_close_first ()
requires emp
ensures emp
{
  let mut bytes_a = [| 0xa5uy; 16sz |];
  let mut bytes_b = [| 0x79uy; 16sz |];
  let mut response = [| 0x81uy; 14sz |];
  let mut a = {P.sc_id = 4uL; P.sc_phase = F.Done; P.sc_buf = bytes_a};
  let mut b = {P.sc_id = 8uL; P.sc_phase = F.Processing 12ul; P.sc_buf = bytes_b};
  T.distinct_from_ids a b;
  b := {P.sc_id = 4uL; P.sc_phase = F.Processing 12ul; P.sc_buf = bytes_b};
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 2ul; M.cc_capacity = 2ul};
  let code = M.dispatch_close conn 4uL;
  let c = !conn;
  let remaining = table.(0sz);
  let removed = table.(1sz);
  assert (pure (code == 1uy /\ c.M.cc_num == 1ul /\ remaining == b /\ removed == a));
  T.release_pair a b;
  let kept = !b;
  let byte = response.(0sz);
  assert (pure (kept.P.sc_phase == F.Processing 12ul /\ byte == 0x81uy));
  ()
}

fn dispatch_close_ignores_available_slot ()
requires emp
ensures emp
{
  let mut bytes_a = [| 0xa5uy; 16sz |];
  let mut bytes_b = [| 0x79uy; 16sz |];
  let mut a = {P.sc_id = 4uL; P.sc_phase = F.Done; P.sc_buf = bytes_a};
  let mut b = {P.sc_id = 8uL; P.sc_phase = F.Done; P.sc_buf = bytes_b};
  T.distinct_from_ids a b;
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 1ul; M.cc_capacity = 2ul};
  let missing = M.dispatch_close conn 8uL;
  let after = !conn;
  let first = table.(0sz);
  let last = table.(1sz);
  assert (pure (missing == 1uy /\ after.M.cc_num == 1ul /\ first == a /\ last == b));
  T.release_pair a b;
  ()
}
