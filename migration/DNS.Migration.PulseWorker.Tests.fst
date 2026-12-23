module DNS.Migration.PulseWorker.Tests
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module G = FStar.Ghost
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module P = DNS.Protocol.ParserModel
module Z = DNS.Zone.RadixTree
module H = DNS.Worker.FullModel
module T = DNS.Worker.FullModel.Tests
module B = DNS.QUIC.StreamModel
module I = DNS.Migration.PulseParser.Tests
module F = DNS.Migration.PulseResponse
module C = DNS.Migration.PulseStream
module M = DNS.Migration.PulseMultiplexer
module J = DNS.Migration.PulseMultiplexer.Tests
module W = DNS.Migration.PulseWorkerReady
module D = DNS.Migration.PulseWorker

let accept : D.decision = fun _ _ -> true
let reject : D.decision = fun _ _ -> false

let successful_packet (decide:D.decision) (root:Z.tree_node) (ctx:C.stream_context)
  (out:A.array U8.t) (input before after:S.seq U8.t) (len capacity:U32.t) (d:F.descriptor)
  : Lemma
    (requires (U32.v len <= S.length input /\
      D.prepared (D.built decide root input len) ctx.C.sc_id out before after capacity (Some d)))
    (ensures (d.F.fin /\ d.F.stream_id == ctx.C.sc_id /\ d.F.data == out /\
      U32.v d.F.length <= U32.v capacity /\ U32.v d.F.length <= S.length after /\
      D.accepted decide input len /\
      (exists request response.
        P.parse_dns_packet_bytes (P.sequence_bytes input 0 (U32.v len)) == Some request /\
        Z.build_authoritative_response_packet root request == Some response /\
        P.parse_dns_packet_bytes (P.sequence_bytes after 0 (U32.v d.F.length)) == Some response))) =
  H.sent_packet root input before after len capacity d.F.length (D.accepted decide input len)

[@@expect_failure [228]]
fn cannot_alias_request (buf:A.array U8.t) (#bytes:G.erased (S.seq U8.t))
requires A.pts_to buf bytes ** pure (17 <= S.length bytes)
ensures exists* after. A.pts_to buf after
{
  let ctx = {C.sc_id = 4uL; C.sc_phase = B.Processing 17ul; C.sc_buf = buf};
  rewrite A.pts_to buf bytes as A.pts_to ctx.C.sc_buf bytes;
  let _ = D.prepare_worker_response_send #accept (I.fixed_gate true) Z.wildcard_test_root ctx buf 17ul 17ul;
  ()
}

fn rejected (root:Z.tree_node) (ctx:C.stream_context) (out:A.array U8.t)
  (len capacity:U32.t) (#input #before:G.erased (S.seq U8.t))
requires A.pts_to ctx.C.sc_buf input ** A.pts_to out before
requires pure (U32.v len <= S.length input /\ U32.v capacity <= S.length before)
ensures A.pts_to ctx.C.sc_buf input ** A.pts_to out before
{
  let d = D.prepare_worker_response_send #reject (I.fixed_gate false) root ctx out capacity len;
  assert (pure (d == None));
}

let exact (ctx:C.stream_context) (out:A.array U8.t) (before after:S.seq U8.t)
  (result:option F.descriptor)
  : Lemma
    (requires (18 <= S.length before /\ D.prepared (Some T.answer) ctx.C.sc_id out before after 17ul result))
    (ensures (S.length after == S.length before /\ 18 <= S.length after /\
      P.sequence_bytes after 0 17 == T.answer /\ S.index after 17 == S.index before 17 /\
      (match result with
       | None -> False
       | Some d -> d.F.length == 17ul /\ d.F.fin /\ d.F.stream_id == ctx.C.sc_id /\ d.F.data == out))) =
  match result with
  | None -> assert_norm (FStar.List.Tot.length T.answer == 17)
  | Some d -> T.exact_capacity before after d.F.length

fn root_question (ctx:C.stream_context) (out:A.array U8.t)
  (#input #before:G.erased (S.seq U8.t))
requires A.pts_to ctx.C.sc_buf input ** A.pts_to out before
requires pure (17 <= S.length input /\ P.sequence_bytes input 0 17 == T.query /\ 18 <= S.length before)
returns result:option F.descriptor
ensures exists* after. A.pts_to ctx.C.sc_buf input ** A.pts_to out after **
  pure (S.length after == S.length before /\ 18 <= S.length after /\
    P.sequence_bytes after 0 17 == T.answer /\ S.index after 17 == S.index before 17 /\
    (match result with
     | None -> False
     | Some d -> d.F.length == 17ul /\ d.F.fin /\ d.F.stream_id == ctx.C.sc_id /\ d.F.data == out))
{
  T.root_query input;
  assert (pure (D.built accept Z.wildcard_test_root input 17ul == Some T.answer));
  let short = D.prepare_worker_response_send #accept (I.fixed_gate true) Z.wildcard_test_root ctx out 16ul 17ul;
  with same. assert A.pts_to out same;
  assert (pure (short == None /\ before == same));
  let d = D.prepare_worker_response_send #accept (I.fixed_gate true) Z.wildcard_test_root ctx out 17ul 17ul;
  with after. assert A.pts_to out after;
  exact ctx out before after d;
  d
}

fn copy_at_offset ()
requires emp
ensures emp
{
  let mut out = [| 0xffuy; 4sz |];
  D.copy_response_bytes_to_buffer [0x81uy; 1uy] out 1ul;
  let left = out.(0sz);
  let hi = out.(1sz);
  let lo = out.(2sz);
  let right = out.(3sz);
  assert (pure (left == 0xffuy /\ hi == 0x81uy /\ lo == 1uy /\ right == 0xffuy));
}

fn duplicate_id_stops_at_first_match ()
requires emp
ensures emp
{
  let mut bytes_a = [| 0xa5uy; 65535sz |];
  let mut bytes_b = [| 0uy; 65535sz |];
  let mut response = [| 0x79uy; 18sz |];
  let mut a = {C.sc_id = 4uL; C.sc_phase = B.Done; C.sc_buf = bytes_a};
  let mut b = {C.sc_id = 8uL; C.sc_phase = B.Processing 17ul; C.sc_buf = bytes_b};
  J.distinct_from_ids a b;
  b := {C.sc_id = 4uL; C.sc_phase = B.Processing 17ul; C.sc_buf = bytes_b};
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  J.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 2ul; M.cc_capacity = 2ul};
  with input. assert A.pts_to bytes_a input;
  with before. assert A.pts_to response before;
  with c. assert R.pts_to conn c;
  with slots. assert A.pts_to table slots;
  with state. assert M.contexts (J.pair a b) state;
  rewrite emp as W.selected c slots state 2 input;
  D.worker_loop #accept (I.fixed_gate true) conn response 18ul 8uL
    #c #slots #(J.pair a b) #state #2 #input;
  with unchanged. assert A.pts_to response unchanged;
  assert (pure (before == unchanged));
  rewrite W.selected c slots state 2 input as emp;
  rewrite A.pts_to bytes_a input as W.selected c slots state 0 input;
  let d = D.worker_loop_with_root #accept (I.fixed_gate true) Z.wildcard_test_root conn response 18ul 4uL
    #c #slots #(J.pair a b) #state #0 #input;
  with after. assert A.pts_to response after;
  assert (pure (d == None /\ before == after));
  rewrite W.selected c slots state 0 input as A.pts_to bytes_a input;
  J.release_pair a b;
  ()
}

let answer_descriptor (bytes:list U8.t) (out:A.array U8.t) (before after:S.seq U8.t) (result:option F.descriptor)
  : Lemma
    (requires (65 <= S.length before /\ FStar.List.Tot.length bytes == 64 /\ D.prepared (Some bytes) 8uL out before after 64ul result))
    (ensures (S.length after == S.length before /\ 65 <= S.length after /\
      P.sequence_bytes after 0 64 == bytes /\ S.index after 64 == S.index before 64 /\
      (match result with
       | None -> False
       | Some d -> d.F.length == 64ul /\ d.F.fin /\ d.F.stream_id == 8uL /\ d.F.data == out))) =
  match result with
  | None -> ()
  | Some d -> assert (U32.v d.F.length == 64)

let second_match (c:M.connection_context) (slots:S.seq M.slot) (state:M.snapshot) : Lemma
  (requires (2 <= U32.v c.M.cc_num /\ U32.v c.M.cc_num <= S.length slots /\
    (state (S.index slots 0)).C.sc_id <> 8uL /\ (state (S.index slots 1)).C.sc_id == 8uL))
  (ensures (W.first c slots state 8uL 1)) = ()

fn second_slot_answer (cp:R.ref M.connection_context) (out:A.array U8.t)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#input #before:G.erased (S.seq U8.t))
requires R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state **
  W.selected c slots state 1 input ** A.pts_to out before
requires pure (M.table_ok c slots pool /\ 2 <= U32.v c.M.cc_num /\
  ((G.reveal state) (S.index slots 0)).C.sc_id <> 8uL /\
  ((G.reveal state) (S.index slots 1)).C.sc_id == 8uL /\
  ((G.reveal state) (S.index slots 1)).C.sc_phase == B.Processing 33ul /\
  65535 <= S.length input /\ P.sequence_bytes input 0 33 == T.exact_query /\ 65 <= S.length before)
ensures exists* after.
  R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state **
  W.selected c slots state 1 input ** A.pts_to out after **
  pure (S.length after == S.length before /\ 65 <= S.length after /\
    P.sequence_bytes after 0 64 == T.exact_answer /\ S.index after 64 == S.index before 64)
{
  second_match c slots state;
  let d = D.worker_loop_with_root #accept (I.fixed_gate true) Z.wildcard_test_root cp out 64ul 8uL
    #c #slots #pool #state #1 #input;
  with after. assert A.pts_to out after;
  T.exact_input input;
  assert (pure (D.built accept Z.wildcard_test_root input 33ul == Some T.exact_answer));
  assert (pure (D.prepared (Some T.exact_answer) 8uL out before after 64ul d));
  answer_descriptor T.exact_answer out before after d;
  ()
}
