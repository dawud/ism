module DNS.Migration.PulseWorker
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module G = FStar.Ghost
module S = FStar.Seq
module L = FStar.List.Tot
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module SZ = FStar.SizeT
module P = DNS.Protocol.ParserModel
module Z = DNS.Zone.RadixTree
module H = DNS.Worker.FullModel
module B = DNS.QUIC.StreamModel
module I = DNS.Migration.PulseParser
module F = DNS.Migration.PulseResponse
module T = DNS.Migration.PulseStream
module M = DNS.Migration.PulseMultiplexer
module W = DNS.Migration.PulseWorkerReady

type decision = P.validator_kind -> list U8.t -> bool

noextract
let accepted (decide:decision) (input:S.seq U8.t) (len:U32.t) : bool =
  if U32.v len <= S.length input then
    let bytes = P.sequence_bytes input 0 (U32.v len) in
    match P.select_validator bytes with
    | Some kind -> decide kind bytes
    | None -> false
  else false

noextract
let built (decide:decision) (root:Z.tree_node) (input:S.seq U8.t) (len:U32.t) =
  H.from_input root input len (accepted decide input len)

fn build_worker_response_bytes_from_buffer (#decide:decision) (check:I.validator decide)
  (root:Z.tree_node) (request:A.array U8.t) (len:U32.t) (#input:G.erased (S.seq U8.t))
requires A.pts_to request input ** pure (U32.v len <= S.length input)
returns result:option (list U8.t)
ensures A.pts_to request input ** pure (result == built decide root input len)
{
  let packet = I.parse_dns_packet_buffer #decide check request len;
  H.from_packet root packet
}

fn rec copy_response_bytes_to_buffer (bytes:list U8.t) (out:A.array U8.t) (pos:U32.t)
  (#before:G.erased (S.seq U8.t))
requires A.pts_to out before ** pure (U32.v pos + L.length bytes <= S.length before /\
  U32.v pos + L.length bytes <= 4294967295)
ensures exists* after. A.pts_to out after ** pure (H.copied before after (U32.v pos) bytes)
decreases (L.length bytes)
{
  match bytes {
    Prims.Nil -> { () }
    Prims.Cons byte rest -> {
      A.pts_to_len out;
      out.(SZ.uint32_to_sizet pos) <- byte;
      copy_response_bytes_to_buffer rest out (U32.add pos 1ul);
      with after. assert A.pts_to out after;
      H.copy_step before after (U32.v pos) byte rest;
    }
  }
}

noextract
let prepared (bytes:option (list U8.t)) (id:U64.t) (out:A.array U8.t)
  (before after:S.seq U8.t) (capacity:U32.t) (result:option F.descriptor) : prop =
  match result with
  | None -> H.written bytes before after capacity None
  | Some d -> d.F.data == out /\ d.F.stream_id == id /\ d.F.fin /\
      H.written bytes before after capacity (Some d.F.length)

fn write_response (bytes:option (list U8.t)) (id:U64.t) (out:A.array U8.t) (capacity:U32.t)
  (#before:G.erased (S.seq U8.t))
requires A.pts_to out before ** pure (U32.v capacity <= S.length before)
returns result:option F.descriptor
ensures exists* after. A.pts_to out after ** pure (prepared bytes id out before after capacity result)
{
  match bytes {
    None -> { None }
    Some payload -> {
      if (L.length payload <= U32.v capacity) {
        let n = U32.uint_to_t (L.length payload);
        let d = F.prepare_descriptor out n id 1uy;
        copy_response_bytes_to_buffer payload out 0ul;
        Some d
      } else { None }
    }
  }
}

fn prepare_worker_response_send (#decide:decision) (check:I.validator decide)
  (root:Z.tree_node) (ctx:T.stream_context) (out:A.array U8.t) (capacity len:U32.t)
  (#input #before:G.erased (S.seq U8.t))
requires A.pts_to ctx.T.sc_buf input ** A.pts_to out before
requires pure (U32.v len <= S.length input /\ U32.v capacity <= S.length before)
returns result:option F.descriptor
ensures exists* after. A.pts_to ctx.T.sc_buf input ** A.pts_to out after **
  pure (prepared (built decide root input len) ctx.T.sc_id out before after capacity result)
{
  let bytes = build_worker_response_bytes_from_buffer #decide check root ctx.T.sc_buf len;
  write_response bytes ctx.T.sc_id out capacity
}

noextract
let phase_result (decide:decision) (root:Z.tree_node) (ctx:T.stream_context)
  (out:A.array U8.t) (capacity:U32.t) (input before after:S.seq U8.t)
  (result:option F.descriptor) : prop =
  match ctx.T.sc_phase with
  | B.Processing n -> prepared (built decide root input n) ctx.T.sc_id out before after capacity result
  | _ -> result == None /\ before == after

fn process_stream (#decide:decision) (check:I.validator decide)
  (root:Z.tree_node) (ctx:T.stream_context) (out:A.array U8.t) (capacity:U32.t)
  (#input #before:G.erased (S.seq U8.t))
requires A.pts_to ctx.T.sc_buf input ** A.pts_to out before
requires pure (65535 <= S.length input /\ U32.v capacity <= S.length before)
returns result:option F.descriptor
ensures exists* after. A.pts_to ctx.T.sc_buf input ** A.pts_to out after **
  pure (phase_result decide root ctx out capacity input before after result)
{
  match ctx.T.sc_phase {
    B.Processing n -> { prepare_worker_response_send #decide check root ctx out capacity n }
    _ -> { None }
  }
}

noextract
let loop_result (decide:decision) (root:Z.tree_node) (c:M.connection_context)
  (slots:S.seq M.slot) (state:M.snapshot) (i:nat) (out:A.array U8.t) (capacity:U32.t)
  (input before after:S.seq U8.t) (result:option F.descriptor) : prop =
  if i < U32.v c.M.cc_num && i < S.length slots then
    phase_result decide root (state (S.index slots i)) out capacity input before after result
  else result == None /\ before == after

fn worker_loop_with_root (#decide:decision) (check:I.validator decide)
  (root:Z.tree_node) (cp:R.ref M.connection_context) (out:A.array U8.t) (capacity:U32.t) (id:U64.t)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#i:G.erased nat) (#input #before:G.erased (S.seq U8.t))
requires R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state **
  W.selected c slots state i input ** A.pts_to out before
requires pure (M.table_ok c slots pool /\ W.first c slots state id i /\
  (i < U32.v c.M.cc_num ==> 65535 <= S.length input) /\ U32.v capacity <= S.length before)
returns result:option F.descriptor
ensures exists* after.
  R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state **
  W.selected c slots state i input ** A.pts_to out after **
  pure (loop_result decide root c slots state i out capacity input before after result)
{
  let index = M.find_stream cp id;
  W.unique c slots state id i (U32.v index);
  let conn = !cp;
  if (U32.lt index conn.M.cc_num) {
    let stream = M.read_slot conn.M.cc_active index;
    rewrite W.selected c slots state i input as A.pts_to stream.T.sc_buf input;
    let d = process_stream #decide check root stream out capacity;
    rewrite A.pts_to stream.T.sc_buf input as W.selected c slots state i input;
    d
  } else { None }
}

fn worker_loop (#decide:decision) (check:I.validator decide)
  (cp:R.ref M.connection_context) (out:A.array U8.t) (capacity:U32.t) (id:U64.t)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#i:G.erased nat) (#input #before:G.erased (S.seq U8.t))
requires R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state **
  W.selected c slots state i input ** A.pts_to out before
requires pure (M.table_ok c slots pool /\ W.first c slots state id i /\
  (i < U32.v c.M.cc_num ==> 65535 <= S.length input) /\ U32.v capacity <= S.length before)
ensures exists* after.
  R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state **
  W.selected c slots state i input ** A.pts_to out after **
  pure (exists d. loop_result decide Z.wildcard_test_root c slots state i out capacity input before after d)
{
  let _ = worker_loop_with_root #decide check Z.wildcard_test_root cp out capacity id
    #c #slots #pool #state #i #input #before;
  ()
}
