module DNS.Migration.PulseShellScheduler.Tests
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
module P = DNS.Migration.PulseStream
module I = DNS.Migration.PulseIngress
module M = DNS.Migration.PulseMultiplexer
module T = DNS.Migration.PulseMultiplexer.Tests
module W = DNS.Migration.PulseWorkerReady
module Q = DNS.Migration.PulseWorkerQuestion.Tests
module V = DNS.Migration.PulseWorkerReady.Tests
module F = DNS.Migration.PulseResponse
module E = DNS.Migration.PulseSend
module H = DNS.Worker.MinimalModel
module D = DNS.Migration.PulseShellScheduler

fn run (event:D.shell_event)
requires D.event_live event
ensures D.event_result event
{
  D.dispatch_shell_event #(Q.fixed_result 0uy) (Q.fixed_validator 0uy) #(V.fixed 0uy) (V.report 0uy) event
}

fn data (ptr:M.slot) (fragment:I.authenticated_stream_fragment)
  (#ctx:G.erased P.stream_context) (#before #input:G.erased (S.seq U8.t))
requires R.pts_to ptr ctx ** A.pts_to ctx.P.sc_buf before ** A.pts_to fragment.I.msif_data input
requires pure (ctx.P.sc_id == fragment.I.msif_stream_id /\ 65535 <= S.length before /\
  U32.v fragment.I.msif_len <= S.length input)
ensures exists* phase after.
  R.pts_to ptr ({ctx with P.sc_phase = phase}) ** A.pts_to ctx.P.sc_buf after **
  A.pts_to fragment.I.msif_data input **
  pure (I.fragment_result ctx.P.sc_phase fragment.I.msif_len fragment.I.msif_fin before input after phase)
{
  fold D.event_live (D.AuthenticatedStreamData ptr fragment ctx before input);
  run (D.AuthenticatedStreamData ptr fragment ctx before input);
  unfold D.event_result;
}

[@@expect_failure [228]]
fn cannot_reuse_input (ptr:M.slot) (message:A.array U8.t)
  (#bytes:G.erased (S.seq U8.t))
requires R.pts_to ptr ({P.sc_id = 4uL; P.sc_phase = B.ReadingLength; P.sc_buf = message}) **
  A.pts_to message bytes ** pure (65535 <= S.length bytes)
ensures exists* ctx after. R.pts_to ptr ctx ** A.pts_to message after
{
  let fragment = {I.msif_stream_id = 4uL; I.msif_data = message; I.msif_len = 14ul; I.msif_fin = true};
  rewrite A.pts_to message bytes as A.pts_to fragment.I.msif_data bytes;
  data ptr fragment;
}

[@@expect_failure [228]]
fn cannot_close_reserved (slot:E.send_slot) (cp:R.ref M.connection_context)
  (d:E.descriptor) (#bytes:G.erased (S.seq U8.t))
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot)
requires E.pending slot d bytes ** E.reserved_connection slot cp d ((G.reveal state) d.E.context) c slots pool state
ensures E.pending slot d bytes ** E.reserved_connection slot cp d ((G.reveal state) d.E.context) c slots pool state
{
  let descriptor = {F.stream_id = d.E.stream_id; F.data = d.E.data; F.length = d.E.length; F.fin = d.E.fin};
  fold D.event_live (D.ResponseSendFinished cp descriptor E.SendCompleted
    (G.hide {D.conn = c; D.slots = slots; D.pool = pool; D.state = state}) bytes);
  run (D.ResponseSendFinished cp descriptor E.SendCompleted
    (G.hide {D.conn = c; D.slots = slots; D.pool = pool; D.state = state}) bytes);
}

let header (v:D.table_view) (input before after:S.seq U8.t)
  : Lemma
    (requires (U32.v v.D.conn.M.cc_num == 2 /\ S.length v.D.slots == 2 /\
      (v.D.state (S.index v.D.slots 0)).P.sc_phase == B.Processing 12ul /\
      S.length before == 16 /\
      (exists len. D.ready_result v 0 before input after 12ul len)))
    (ensures (S.length after == 16 /\ S.index after 2 == 0x81uy /\
      S.index after 3 == 1uy /\ S.index after 12 == S.index before 12)) =
  assert (H.response_result true before input after 12ul 12ul 12ul);
  H.success_header true before input after 12ul 12ul 12ul 2;
  H.success_header true before input after 12ul 12ul 12ul 3

let closed (slots order:S.seq M.slot) (state:M.snapshot) (count:U32.t)
  : Lemma
    (requires (S.length slots == 2 /\ (state (S.index slots 0)).P.sc_id == 4uL /\
      DNS.QUIC.TableModel.close_result slots 2 (fun p -> (state p).P.sc_id == 4uL) order (U32.v count)))
    (ensures (count == 1ul /\ S.length order == 2 /\ S.index order 0 == S.index slots 1 /\
      S.index order 1 == S.index slots 0)) =
  assert (order == FStar.Seq.Properties.swap slots 0 1)

#push-options "--z3rlimit 50"
fn lifecycle (outcome:E.outcome)
requires emp
ensures emp
{
  let mut message = [| 0xffuy; 65535sz |];
  let mut frame = [| 0uy; 14sz |];
  frame.(1sz) <- 12uy;
  frame.(13sz) <- 0xa5uy;
  let mut a = {P.sc_id = 4uL; P.sc_phase = B.ReadingLength; P.sc_buf = message};
  let fragment = {I.msif_stream_id = 4uL; I.msif_data = frame; I.msif_len = 14ul; I.msif_fin = true};
  with source. assert A.pts_to frame source;
  rewrite A.pts_to frame source as A.pts_to fragment.I.msif_data source;
  data a fragment;
  rewrite A.pts_to fragment.I.msif_data source as A.pts_to frame source;
  let ready = !a;
  let last = message.(11sz);
  let tail = message.(12sz);
  assert (pure (ready.P.sc_phase == B.Processing 12ul /\ last == 0xa5uy /\ tail == 0xffuy));
  let mut other = [| 0x79uy; 65535sz |];
  let mut b = {P.sc_id = 8uL; P.sc_phase = B.Done; P.sc_buf = other};
  T.distinct_from_ids a b;
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 2ul; M.cc_capacity = 2ul};
  let mut response = [| 0x79uy; 16sz |];
  A.pts_to_len response;
  A.pts_to_len table;
  with input. assert A.pts_to message input;
  with before. assert A.pts_to response before;
  with c. assert R.pts_to conn c;
  with slots. assert A.pts_to table slots;
  with state. assert M.contexts (T.pair a b) state;

  rewrite A.pts_to message input as W.selected c slots state 0 input;
  fold D.event_live (D.ProcessingReady conn response 12ul 4uL
    (G.hide {D.conn = c; D.slots = slots; D.pool = T.pair a b; D.state = state}) 0 input before);
  run (D.ProcessingReady conn response 12ul 4uL
    (G.hide {D.conn = c; D.slots = slots; D.pool = T.pair a b; D.state = state}) 0 input before);
  unfold D.event_result;
  rewrite W.selected c slots state 0 input as A.pts_to message input;
  with written. assert A.pts_to response written;
  header {D.conn = c; D.slots = slots; D.pool = T.pair a b; D.state = state} input before written;
  let hi = response.(2sz);
  let lo = response.(3sz);
  assert (pure (hi == 0x81uy /\ lo == 1uy));
  let d = F.prepare_descriptor response 12ul 4uL 1uy;
  with bytes. assert A.pts_to response bytes;
  rewrite A.pts_to response bytes as A.pts_to d.F.data bytes;
  fold D.event_live (D.ResponseSendFinished conn d outcome
    (G.hide {D.conn = c; D.slots = slots; D.pool = T.pair a b; D.state = state}) bytes);
  run (D.ResponseSendFinished conn d outcome
    (G.hide {D.conn = c; D.slots = slots; D.pool = T.pair a b; D.state = state}) bytes);
  unfold D.event_result;
  rewrite A.pts_to d.F.data bytes as A.pts_to response bytes;
  with order. assert A.pts_to table order;
  with next. assert R.pts_to conn next;
  closed slots order state next.M.cc_num;
  A.pts_to_len table;
  let after = !conn;
  let kept = table.(0sz);
  let removed = table.(1sz);
  let flag = response.(3sz);
  assert (pure (after.M.cc_num == 1ul /\ kept == b /\ removed == a /\ flag == 1uy));
  T.release_pair a b;
  ()
}

#pop-options

fn both_outcomes ()
requires emp
ensures emp
{
  lifecycle E.SendCompleted;
  lifecycle E.SendDropped;
}
