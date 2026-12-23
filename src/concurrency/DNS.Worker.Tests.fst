module DNS.Worker.Tests

open FStar.HyperStack.ST
open LowStar.Buffer
open LowStar.Modifies
open DNS.QUIC.StreamMapping
open DNS.QUIC.Multiplexer
module E = DNS.QUIC.MsQuicEgress
module Z = DNS.Zone.RadixTree
module D = DNS.ShellScheduler
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module P = DNS.Protocol.ParserModel
module H = DNS.Worker.FullModel
module T = DNS.Worker.FullModel.Tests
module W = DNS.Worker

#set-options "--split_queries always --z3rlimit 40"

let first_is_done (conn:buffer connection_context) (response:buffer U8.t)
  (capacity:U32.t) (id:FStar.UInt64.t)
  : ST unit
    (requires (fun h -> D.ready_live h conn response capacity /\
      (let c = S.index (as_seq h conn) 0 in
       U32.v c.cc_num > 0 /\
       (let p = S.index (as_seq h c.cc_active) 0 in
        matches_id h id p /\ (S.index (as_seq h p) 0).sc_phase == Done))))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1)) =
  W.worker_loop conn response capacity id

let empty_table (conn:buffer connection_context) (response:buffer U8.t)
  (capacity:U32.t) (id:FStar.UInt64.t)
  : ST unit
    (requires (fun h -> D.ready_live h conn response capacity /\
      (S.index (as_seq h conn) 0).cc_num == 0ul))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1)) =
  W.worker_loop conn response capacity id

let root_question (ptr:buffer stream_context) (out:buffer U8.t)
  (capacity:U32.t{capacity == 16ul \/ capacity == 17ul})
  : ST (option E.msquic_send_descriptor)
    (requires (fun h ->
      live h ptr /\ LowStar.Buffer.length ptr >= 1 /\
      live h out /\ LowStar.Buffer.length out >= 18 /\
      (let input = (S.index (as_seq h ptr) 0).sc_buf in
       live h input /\ LowStar.Buffer.length input >= 17 /\
       P.sequence_bytes (as_seq h input) 0 17 == T.query)))
    (ensures (fun h0 result h1 ->
      match result with
      | None -> modifies_none h0 h1
      | Some d ->
        capacity == 17ul /\ d.E.mssd_len == 17ul /\ d.E.mssd_data == out /\ d.E.mssd_fin /\
        d.E.mssd_stream_id == (S.index (as_seq h0 ptr) 0).sc_id /\
        live h1 out /\ P.sequence_bytes (as_seq h1 out) 0 17 == T.answer /\
        S.index (as_seq h1 out) 17 == S.index (as_seq h0 out) 17)) =
  let h0 = FStar.HyperStack.ST.get () in
  let ctx = LowStar.Buffer.index ptr 0ul in
  T.root_query (as_seq h0 ctx.sc_buf);
  W.prepare_worker_response_send Z.wildcard_test_root ptr out capacity 17ul
