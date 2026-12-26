module DNS.ProofAudit.Tests

include DNS.ProofAudit.Model.Tests
module C = DNS.Recursive.Cache
module T = DNS.QUIC.StreamMapping

(* The stable tests also exercise the Low* adapters. *)
let cache_ttl_aged =
  assert_norm (match C.cached_value C.cached_entry C.cached_record.name 20UL with
    | Some rr -> rr.ttl == 50ul | _ -> false)
let expired_cache_misses =
  assert_norm (C.cached_value C.cached_entry C.cached_record.name 70UL == None)

let completed_body_waits_for_fin =
  assert_norm (T.fragment_phase T.ReadingLength 14ul 0uy 12uy == T.AwaitingFin 12ul)
let early_fin_rejected =
  assert_norm (T.finish_doq_phase (T.ReadingMessage (12ul, 11ul)) 0uy 0uy == T.Done)
let nonzero_id_rejected =
  assert_norm (T.finish_doq_phase (T.AwaitingFin 12ul) 0x12uy 0x34uy == T.Done)
let zero_length_rejected =
  assert_norm (T.fragment_phase T.ReadingLength 2ul 0uy 0uy == T.Done)
let later_extra_byte_rejected =
  assert_norm (T.fragment_phase (T.AwaitingFin 12ul) 1ul 0uy 0uy == T.Done)
let processing_extra_byte_rejected =
  assert_norm (T.fragment_phase (T.Processing 12ul) 1ul 0uy 0uy == T.Done)
let valid_fin_processing =
  assert_norm (T.finish_doq_phase (T.AwaitingFin 12ul) 0uy 0uy == T.Processing 12ul)

(* M2: retain the evaluated closed/invalid-state cases on the stable adapter. *)
let closed_stream_never_reopens =
  assert_norm (T.fragment_phase T.Done 0ul 0uy 0uy == T.Done /\
    T.fragment_phase T.Done 14ul 0uy 12uy == T.Done /\
    T.finish_doq_phase T.Done 0uy 0uy == T.Done)
let invalid_body_states_rejected =
  assert_norm (T.fragment_phase (T.ReadingMessage (11ul, 0ul)) 0ul 0uy 0uy == T.Done /\
    T.fragment_phase (T.ReadingMessage (12ul, 13ul)) 0ul 0uy 0uy == T.Done)
let repeated_fin_preserves_processing =
  assert_norm (T.finish_doq_phase (T.Processing 12ul) 0uy 0uy == T.Processing 12ul)
