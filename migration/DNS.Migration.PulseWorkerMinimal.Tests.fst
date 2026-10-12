module DNS.Migration.PulseWorkerMinimal.Tests
#lang-pulse

#set-options "--fuel 4 --z3rlimit 30"

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module P = DNS.Migration.PulseWorkerMinimal
module A = Pulse.Lib.Array
module G = FStar.Ghost
module S = FStar.Seq
module U8 = FStar.UInt8
module M = DNS.Worker.MinimalModel.Tests
module B = DNS.Worker.MinimalModel

fn formerr_header_source_tail_and_frame ()
requires emp
ensures emp
{
  M.short_and_exact_limits ();
  let mut request = [| 0xffuy; 16sz |];
  request.(0sz) <- 0x12uy;
  request.(1sz) <- 0x34uy;
  let mut response = [| 0xa5uy; 17sz |];
  let mut unrelated = 42ul;
  let len = P.prepare_error_response request response 16ul 12ul;
  let id_hi = response.(0sz);
  let id_lo = response.(1sz);
  let flags_hi = response.(2sz);
  let flags_lo = response.(3sz);
  let counts_hi = response.(4sz);
  let counts_lo = response.(11sz);
  let tail = response.(12sz);
  let last = response.(16sz);
  let source_id = request.(0sz);
  let source_flags = request.(3sz);
  let source_tail = request.(15sz);
  let other = !unrelated;
  assert (pure (len == 12ul /\ id_hi == 0x12uy /\ id_lo == 0x34uy /\
    flags_hi == 0x81uy /\ flags_lo == 1uy /\ counts_hi == 0uy /\ counts_lo == 0uy /\
    tail == 0xa5uy /\ last == 0xa5uy /\ source_id == 0x12uy /\
    source_flags == 0xffuy /\ source_tail == 0xffuy /\ other == 42ul));
  ()
}

fn empty_noerror_flags_and_counts ()
requires emp
ensures emp
{
  M.empty_noerror_masks ();
  let mut request = [| 0xffuy; 12sz |];
  request.(0sz) <- 0uy;
  request.(1sz) <- 0uy;
  let mut response = [| 0xa5uy; 16sz |];
  with original. assert A.pts_to request original;
  with initial. assert A.pts_to response initial;
  M.empty_noerror_set_flags original;
  let len = P.prepare_empty_noerror_response request response 12ul 16ul;
  with first. assert A.pts_to response first;
  assert (pure (len == 12ul));
  B.success_header false initial original first 12ul 16ul len 2;
  B.success_header false initial original first 12ul 16ul len 3;
  let id_hi = response.(0sz);
  let id_lo = response.(1sz);
  let flags_hi = response.(2sz);
  let flags_lo = response.(3sz);
  let qd_hi = response.(4sz);
  let qd_lo = response.(5sz);
  let an_hi = response.(6sz);
  let an_lo = response.(7sz);
  let ns_hi = response.(8sz);
  let ns_lo = response.(9sz);
  let ar_hi = response.(10sz);
  let ar_lo = response.(11sz);
  let tail = response.(15sz);
  let source = request.(2sz);
  assert (pure (len == 12ul /\ id_hi == 0uy /\ id_lo == 0uy /\
    flags_hi == 0xf9uy /\ flags_lo == 0x10uy /\
    qd_hi == 0uy /\ qd_lo == 0uy /\ an_hi == 0uy /\ an_lo == 0uy /\
    ns_hi == 0uy /\ ns_lo == 0uy /\ ar_hi == 0uy /\ ar_lo == 0uy /\
    tail == 0xa5uy /\ source == 0xffuy));
  request.(2sz) <- 0uy;
  request.(3sz) <- 0uy;
  with input. assert A.pts_to request input;
  with before. assert A.pts_to response before;
  assert (pure (S.index input 2 == 0uy /\ S.index input 3 == 0uy));
  M.empty_noerror_cleared_flags input;
  let again = P.prepare_empty_noerror_response request response 12ul 12ul;
  with after. assert A.pts_to response after;
  assert (pure (again == 12ul));
  B.success_header false before input after 12ul 12ul again 2;
  B.success_header false before input after 12ul 12ul again 3;
  let cleared_hi = response.(2sz);
  let cleared_lo = response.(3sz);
  assert (pure (again == 12ul /\ cleared_hi == 0x80uy /\ cleared_lo == 0uy));
  ()
}

fn rejection_before_any_write (formerr:bool)
requires emp
ensures emp
{
  let mut request = [| 0xffuy; 12sz |];
  let mut response = [| 0xa5uy; 16sz |];
  let no_request = P.prepare_response formerr request response 0ul 16ul;
  let short_request = P.prepare_response formerr request response 11ul 16ul;
  let no_capacity = P.prepare_response formerr request response 12ul 0ul;
  let short_capacity = P.prepare_response formerr request response 12ul 11ul;
  let first = response.(0sz);
  let middle = response.(8sz);
  let last = response.(15sz);
  let source = request.(0sz);
  assert (pure (no_request == 0ul /\ short_request == 0ul /\
    no_capacity == 0ul /\ short_capacity == 0ul /\ first == 0xa5uy /\
    middle == 0xa5uy /\ last == 0xa5uy /\ source == 0xffuy));
  ()
}

fn empty_storage_rejection (formerr:bool)
requires emp
ensures emp
{
  let mut request = [| 0uy; 0sz |];
  let mut response = [| 0uy; 0sz |];
  let len = P.prepare_response formerr request response 0ul 0ul;
  assert (pure (len == 0ul));
  ()
}

[@@expect_failure [228]]
fn cannot_alias_request_and_response (buffer:A.array U8.t) (#bytes:G.erased (S.seq U8.t))
requires A.pts_to buffer bytes ** pure (S.length bytes >= 12)
ensures exists* after. A.pts_to buffer after
{
  let _ = P.prepare_error_response buffer buffer 12ul 12ul;
  ()
}
