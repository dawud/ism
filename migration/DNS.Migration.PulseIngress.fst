module DNS.Migration.PulseIngress
#lang-pulse

open Pulse.Lib.Pervasives
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module M = DNS.QUIC.StreamModel
module P = DNS.Migration.PulseStream

noeq
type authenticated_stream_fragment = {
  msif_stream_id: U64.t;
  msif_data: A.array U8.t;
  msif_len: U32.t;
  msif_fin: bool;
}

(* FIN reads the message after the fragment copy.
   Rejected input can still copy a bounded prefix before the phase becomes Done. *)
noextract
let fragment_result (initial:M.stream_phase) (len:U32.t) (fin:bool)
  (before input after:S.seq U8.t) (result:M.stream_phase) =
  if U32.v len <= S.length input && 2 <= S.length after then
  let first = if U32.v len > 0 then S.index input 0 else 0uy in
  let second = if U32.v len > 1 then S.index input 1 else 0uy in
  let phase = M.fragment_phase initial len first second in
  let plan = M.fragment_copy_plan initial len first second in
  M.copied_bytes before input after
    (U32.v plan.source_offset) (U32.v plan.destination_offset) (U32.v plan.count) /\
  result == (if fin then M.finish_doq_phase phase (S.index after 0) (S.index after 1) else phase) /\
  (M.valid_phase initial ==> M.valid_phase result)
  else False

(* The caller establishes transport authentication and matching stream identity.
   Separate Pulse ownership supplies access to the context, message, and input.
   The wrapper checks no transport token and introduces no authentication axiom. *)
fn handle_authenticated_stream_fragment
  (ctx_ptr:R.ref P.stream_context) (fragment:authenticated_stream_fragment)
  (#ctx:G.erased P.stream_context) (#before #input:G.erased (S.seq U8.t))
requires R.pts_to ctx_ptr ctx ** A.pts_to ctx.P.sc_buf before ** A.pts_to fragment.msif_data input
requires pure (ctx.P.sc_id == fragment.msif_stream_id /\
               65535 <= S.length before /\ U32.v fragment.msif_len <= S.length input)
returns phase:M.stream_phase
ensures exists* after.
  R.pts_to ctx_ptr ({ctx with P.sc_phase = phase}) **
  A.pts_to ctx.P.sc_buf after ** A.pts_to fragment.msif_data input **
  pure (fragment_result ctx.P.sc_phase fragment.msif_len fragment.msif_fin before input after phase)
{
  let phase = P.handle_stream_data ctx_ptr fragment.msif_data fragment.msif_len;
  if (fragment.msif_fin) { P.handle_stream_fin ctx_ptr } else { phase }
}

let shell_phase_code (phase:M.stream_phase) : Tot (code:U8.t{code == M.shell_phase_code phase}) =
  M.shell_phase_code phase

let reject_empty_fin (phase:M.stream_phase) : Tot (reject:bool{reject == M.reject_empty_fin phase}) =
  M.reject_empty_fin phase

(* The return code describes the phase in the updated context. *)
fn dispatch_authenticated_stream_fragment
  (ctx_ptr:R.ref P.stream_context) (fragment:authenticated_stream_fragment)
  (#ctx:G.erased P.stream_context) (#before #input:G.erased (S.seq U8.t))
requires R.pts_to ctx_ptr ctx ** A.pts_to ctx.P.sc_buf before ** A.pts_to fragment.msif_data input
requires pure (ctx.P.sc_id == fragment.msif_stream_id /\
               65535 <= S.length before /\ U32.v fragment.msif_len <= S.length input)
returns code:U8.t
ensures exists* phase after.
  R.pts_to ctx_ptr ({ctx with P.sc_phase = phase}) **
  A.pts_to ctx.P.sc_buf after ** A.pts_to fragment.msif_data input **
  pure (fragment_result ctx.P.sc_phase fragment.msif_len fragment.msif_fin before input after phase /\
        code == M.shell_phase_code phase)
{
  let phase = handle_authenticated_stream_fragment ctx_ptr fragment;
  shell_phase_code phase
}
