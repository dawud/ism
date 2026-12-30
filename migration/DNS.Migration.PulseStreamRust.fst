module DNS.Migration.PulseStreamRust
#lang-pulse

open Pulse.Lib.Pervasives
module A = Pulse.Lib.Array
module S = FStar.Seq
module G = FStar.Ghost
module SZ = FStar.SizeT
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module M = DNS.QUIC.StreamModel
module P = DNS.Migration.PulseStream
open Pulse.Lib.Array

type result = {
  stream_id: U64.t;
  phase: M.stream_phase;
  code: U8.t;
}

fn dispatch_data (id:U64.t) (initial:M.stream_phase)
  (message data:A.array U8.t) (len:U32.t)
  (#before #input:G.erased (S.seq U8.t))
requires A.pts_to message before ** A.pts_to data input
requires pure (65535 <= S.length before /\ U32.v len <= S.length input)
returns r:result
ensures exists* after.
  A.pts_to message after ** A.pts_to data input **
  pure (r.stream_id == id /\ r.code == M.shell_phase_code r.phase /\
        P.data_result initial len before input after r.phase)
{
  let first = if (U32.gt len 0ul) { data.(0sz) } else { 0uy };
  let second = if (U32.gt len 1ul) { data.(1sz) } else { 0uy };
  let phase = M.fragment_phase initial len first second;
  let plan = M.fragment_copy_plan initial len first second;
  P.copy_range data message
    (SZ.uint32_to_sizet plan.source_offset)
    (SZ.uint32_to_sizet plan.destination_offset)
    (SZ.uint32_to_sizet plan.count);
  if (M.valid_phase initial) {
    M.lemma_fragment_preserves_valid_phase initial len first second;
    ()
  };
  { stream_id = id; phase = phase; code = M.shell_phase_code phase }
}

fn dispatch_fin (id:U64.t) (initial:M.stream_phase) (message:A.array U8.t)
  (#bytes:G.erased (b:S.seq U8.t{2 <= S.length b}))
requires A.pts_to message bytes
requires pure (2 <= S.length bytes)
returns r:result
ensures A.pts_to message bytes **
  pure (r.stream_id == id /\ r.code == M.shell_phase_code r.phase /\
        r.phase == M.finish_doq_phase initial (S.index bytes 0) (S.index bytes 1) /\
        (M.valid_phase initial ==> M.valid_phase r.phase))
{
  let hi = message.(0sz);
  let lo = message.(1sz);
  let phase = M.finish_doq_phase initial hi lo;
  if (M.valid_phase initial) {
    M.lemma_fin_preserves_valid_phase initial hi lo;
    ()
  };
  { stream_id = id; phase = phase; code = M.shell_phase_code phase }
}
