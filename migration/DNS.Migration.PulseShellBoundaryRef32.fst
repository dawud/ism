module DNS.Migration.PulseShellBoundaryRef32
#lang-pulse

open Pulse.Lib.Pervasives
module M = DNS.Migration.PulseShellBoundary
module V = DNS.Migration.PulseShellBoundaryValue
module U32 = FStar.UInt32

noextract
let model (s:V.stream_state) : M.stream_state =
  { M.buffered = U32.v s.buffered;
    M.capacity = U32.v s.capacity;
    M.phase = (match s.phase with
               | V.ValueReading -> M.MigrationReading
               | V.ValueProcessing -> M.MigrationProcessing
               | V.ValueClosed -> M.MigrationClosed) }

let lemma_dispatch (s:V.stream_state) (len:U32.t)
  : Lemma (
      U32.v (V.available s) == M.available (model s) /\
      V.accepts_fragment s len == M.accepts_fragment (model s) (U32.v len) /\
      model (V.next_state_after_authenticated_bytes s len) ==
        M.next_state_after_authenticated_bytes (model s) (U32.v len)) =
  if U32.lte s.buffered s.capacity then (
    assert (U32.v (V.available s) == U32.v s.capacity - U32.v s.buffered);
    if V.accepts_fragment s len then
      assert (U32.v s.buffered + U32.v len <= U32.v s.capacity)
  ) else if V.accepts_fragment s len then
    assert (U32.v len == 0)

fn dispatch_authenticated_bytes_ref
    (state:ref V.stream_state)
    (len:U32.t)
requires state |-> 's
returns accepted:bool
ensures exists* s1.
  state |-> s1 **
  pure (
    s1 == V.next_state_after_authenticated_bytes 's len /\
    accepted == V.accepts_fragment 's len /\
    model s1 == M.next_state_after_authenticated_bytes (model 's) (U32.v len) /\
    accepted == M.accepts_fragment (model 's) (U32.v len)
  )
{
  let s = !state;
  lemma_dispatch s len;
  let accepted = V.accepts_fragment s len;
  state := V.next_state_after_authenticated_bytes s len;
  accepted
}
