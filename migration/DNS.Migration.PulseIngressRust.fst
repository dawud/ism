module DNS.Migration.PulseIngressRust
#lang-pulse

open Pulse.Lib.Pervasives
module A = Pulse.Lib.Array
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module M = DNS.QUIC.StreamModel
module I = DNS.Migration.PulseIngress
module R = DNS.Migration.PulseStreamRust

let phase_code (phase:M.stream_phase) : Tot (code:U8.t{code == M.shell_phase_code phase}) =
  M.shell_phase_code phase

let empty_fin_rejected (phase:M.stream_phase) : Tot (reject:bool{reject == M.reject_empty_fin phase}) =
  M.reject_empty_fin phase

noextract
let dispatched (id:U64.t) (initial:M.stream_phase) (len:U32.t) (fin:bool)
  (before input after:S.seq U8.t) (r:R.result) : prop =
  r.R.stream_id == id /\ r.R.code == M.shell_phase_code r.R.phase /\
  I.fragment_result initial len fin before input after r.R.phase

fn dispatch_fragment (id:U64.t) (initial:M.stream_phase)
  (message data:A.array U8.t) (len:U32.t) (fin:bool)
  (#before #input:G.erased (S.seq U8.t))
requires A.pts_to message before ** A.pts_to data input
requires pure (65535 <= S.length before /\ U32.v len <= S.length input)
returns r:R.result
ensures exists* after.
  A.pts_to message after ** A.pts_to data input **
  pure (dispatched id initial len fin before input after r)
{
  let next = R.dispatch_data id initial message data len;
  if (fin) { R.dispatch_fin id next.R.phase message } else { next }
}

type pending_result =
  | Reserved
  | Applied of R.result

fn dispatch_pending (reserved id:U64.t) (initial:M.stream_phase)
  (message data:A.array U8.t) (len:U32.t) (fin:bool)
  (#before #input:G.erased (S.seq U8.t))
requires A.pts_to message before ** A.pts_to data input
requires pure (65535 <= S.length before /\ U32.v len <= S.length input)
returns outcome:pending_result
ensures exists* after.
  A.pts_to message after ** A.pts_to data input **
  pure (if id == reserved then outcome == Reserved /\ after == before
        else exists r. outcome == Applied r /\ dispatched id initial len fin before input after r)
{
  if (U64.eq id reserved) {
    Reserved
  } else {
    let r = dispatch_fragment id initial message data len fin;
    Applied r
  }
}
