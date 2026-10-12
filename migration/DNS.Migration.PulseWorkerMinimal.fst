module DNS.Migration.PulseWorkerMinimal
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module SZ = FStar.SizeT
module R = Pulse.Lib.Reference
module M = DNS.Worker.MinimalModel

#push-options "--fuel 4 --z3rlimit 30"

(* Source and destination require separate ownership, including on rejection. *)
fn prepare_response (formerr:bool) (request destination:A.array U8.t)
  (request_len capacity:U32.t) (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to destination before
requires pure (U32.v request_len <= S.length input /\ U32.v capacity <= S.length before)
returns result:U32.t
ensures exists* after.
  A.pts_to request input ** A.pts_to destination after **
  pure (M.response_result formerr before input after request_len capacity result)
{
  if (U32.lt request_len 12ul || U32.lt capacity 12ul) {
    0ul
  } else {
    A.pts_to_len request;
    A.pts_to_len destination;
    let id_hi = request.(0sz);
    let id_lo = request.(1sz);
    let request_hi = request.(2sz);
    let request_lo = request.(3sz);
    let flags_hi = (if formerr then 0x81uy else U8.logor 0x80uy (U8.logand request_hi 0x79uy));
    let flags_lo = (if formerr then 0x01uy else U8.logand request_lo 0x10uy);
    assert (pure (flags_hi == M.header_byte formerr input 2 /\
      flags_lo == M.header_byte formerr input 3));
    let mut i = 0sz;
    while (SZ.lt !i 12sz)
    invariant exists* (n:SZ.t) (current:S.seq U8.t).
      R.pts_to i n ** A.pts_to request input ** A.pts_to destination current **
      pure (M.response_prefix formerr before input current (SZ.v n))
    decreases (12 - SZ.v !i)
    {
      let n = !i;
      with current. assert A.pts_to destination current;
      let byte = (if SZ.eq n 0sz then id_hi else
        if SZ.eq n 1sz then id_lo else if SZ.eq n 2sz then flags_hi else
        if SZ.eq n 3sz then flags_lo else 0uy);
      assert (pure (byte == M.header_byte formerr input (SZ.v n)));
      M.prefix_step formerr before input current (SZ.v n) byte;
      destination.(n) <- byte;
      i := SZ.add n 1sz;
    };
    12ul
  }
}

#pop-options

fn prepare_error_response (request destination:A.array U8.t)
  (request_len capacity:U32.t) (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to destination before
requires pure (U32.v request_len <= S.length input /\ U32.v capacity <= S.length before)
returns result:U32.t
ensures exists* after.
  A.pts_to request input ** A.pts_to destination after **
  pure (M.response_result true before input after request_len capacity result)
{
  prepare_response true request destination request_len capacity
}

fn prepare_empty_noerror_response (request destination:A.array U8.t)
  (request_len capacity:U32.t) (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to destination before
requires pure (U32.v request_len <= S.length input /\ U32.v capacity <= S.length before)
returns result:U32.t
ensures exists* after.
  A.pts_to request input ** A.pts_to destination after **
  pure (M.response_result false before input after request_len capacity result)
{
  prepare_response false request destination request_len capacity
}
