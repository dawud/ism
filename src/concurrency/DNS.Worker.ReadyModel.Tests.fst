module DNS.Worker.ReadyModel.Tests

module R = DNS.Worker.ReadyModel
module B = DNS.QUIC.StreamModel
module H = DNS.Worker.MinimalModel
module Q = DNS.Worker.QuestionModel
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32

let missing_or_inactive (mode:R.builder) (phase:option B.stream_phase)
  (before input after:S.seq U8.t) (capacity len:U32.t) : Lemma
  (requires (match phase with Some (B.Processing _) -> False | _ -> True))
  (ensures (R.result mode phase before input after capacity len <==>
    len == 0ul /\ after == before)) =
  match phase with None -> () | Some p -> (match p with B.Processing _ -> () | _ -> ())

let formerr_length_and_bytes (before input after:S.seq U8.t)
  (n:U32.t{U32.v n <= 65535}) (capacity len:U32.t) : Lemma
  (requires (R.result R.Formerr (Some (B.Processing n)) before input after capacity len))
  (ensures (
    if U32.v n < 12 || U32.v capacity < 12 then len == 0ul /\ after == before
    else len == 12ul /\ H.response_bytes true before input after)) = ()

let rejection_preserves_destination (mode:R.builder) (phase:option B.stream_phase)
  (before input after:S.seq U8.t) (capacity:U32.t) : Lemma
  (requires (R.result mode phase before input after capacity 0ul))
  (ensures (after == before)) =
  match phase with
  | Some (B.Processing _) -> (match mode with R.Formerr | R.EmptyNoerror | R.Validated -> ())
  | _ -> missing_or_inactive mode phase before input after capacity 0ul

let validated_rejects_nonzero_id (before input after:S.seq U8.t)
  (n:U32.t{U32.v n <= 65535}) (capacity len:U32.t) : Lemma
  (requires (R.result R.Validated (Some (B.Processing n)) before input after capacity len /\
    S.length input >= 2 /\ (S.index input 0 <> 0uy \/ S.index input 1 <> 0uy)))
  (ensures (len == 0ul /\ after == before)) =
  assert (not (Q.valid_id input n))
