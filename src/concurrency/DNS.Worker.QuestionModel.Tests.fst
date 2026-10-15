module DNS.Worker.QuestionModel.Tests

module M = DNS.Worker.QuestionModel
module H = DNS.Worker.MinimalModel
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32

let response_limits () : Lemma (
  M.response_length 0ul 271ul == 0ul /\
  M.response_length 16ul 271ul == 0ul /\
  M.response_length 17ul 16ul == 0ul /\
  M.response_length 17ul 17ul == 17ul /\
  M.response_length 271ul 270ul == 0ul /\
  M.response_length 271ul 271ul == 271ul /\
  M.response_length 272ul 272ul == 0ul /\
  M.response_length 4294967295ul 4294967295ul == 0ul) = ()

let root_eligible (input:S.seq U8.t{S.length input >= 17}) : Lemma
  (requires (M.valid_id input 17ul /\ M.header_shape input /\ S.index input 12 == 0uy))
  (ensures (M.eligible input 17ul /\ M.scan input 17 12 0 == 1)) = ()

let bad_id_is_silent (before input after:S.seq U8.t) (len capacity result:U32.t) : Lemma
  (requires (not (M.valid_id input len) /\ M.selector_result before input after len capacity result))
  (ensures (result == 0ul /\ after == before)) = ()

let ineligible_is_formerr (before input after:S.seq U8.t) (len capacity result:U32.t) : Lemma
  (requires (M.valid_id input len /\ not (M.eligible input len) /\
    M.selector_result before input after len capacity result))
  (ensures (H.response_result true before input after len capacity result)) = ()

let acceptance_has_no_short_capacity_fallback (before input after:S.seq U8.t) : Lemma
  (requires (M.selected_result true before input after 17ul 16ul 0ul))
  (ensures (after == before)) = ()

let malformed_names () : Lemma (
  M.scan (S.create 17 0uy) 17 17 0 == 0 /\
  M.scan (S.create 17 0uy) 17 12 255 == 0 /\
  M.scan (S.upd (S.create 17 0uy) 12 0xc0uy) 17 12 0 == 0 /\
  M.scan (S.upd (S.create 17 0uy) 12 64uy) 17 12 0 == 0 /\
  M.scan (S.upd (S.create 17 0uy) 12 63uy) 17 12 0 == 0 /\
  M.scan (S.upd (S.create 17 0uy) 12 4uy) 17 12 0 == 0) = ()

let name_limits (input:S.seq U8.t{S.length input >= 271}) : Lemma
  (requires (S.index input 12 == 63uy /\ S.index input 76 == 63uy /\
    S.index input 140 == 63uy /\ S.index input 204 == 61uy /\ S.index input 266 == 0uy))
  (ensures (M.scan input 271 12 0 == 255)) =
  assert (M.scan input 271 266 254 == 255);
  assert (M.scan input 271 204 192 == 255);
  assert (M.scan input 271 140 128 == 255);
  assert (M.scan input 271 76 64 == 255)

let name_overflow (input:S.seq U8.t{S.length input >= 271}) : Lemma
  (requires (S.index input 12 == 63uy /\ S.index input 76 == 63uy /\
    S.index input 140 == 63uy /\ S.index input 204 == 62uy /\ S.index input 267 == 0uy))
  (ensures (M.scan input 271 12 0 == 0)) =
  assert (M.scan input 271 267 255 == 0);
  assert (M.scan input 271 204 192 == 0);
  assert (M.scan input 271 140 128 == 0);
  assert (M.scan input 271 76 64 == 0)

let maximum_eligible (input:S.seq U8.t{S.length input >= 271}) : Lemma
  (requires (M.valid_id input 271ul /\ M.header_shape input /\
    S.index input 12 == 63uy /\ S.index input 76 == 63uy /\
    S.index input 140 == 63uy /\ S.index input 204 == 61uy /\ S.index input 266 == 0uy))
  (ensures (M.eligible input 271ul)) = name_limits input

let question_and_tail (before input after:S.seq U8.t) (len capacity result:U32.t) : Lemma
  (requires (M.response_result before input after len capacity result /\ U32.v result > 0))
  (ensures (S.length after == S.length before /\ S.index after 5 == 1uy /\
    (forall (i:nat). 12 <= i /\ i < U32.v result ==> S.index after i == S.index input i) /\
    (forall (i:nat). U32.v result <= i /\ i < S.length before ==> S.index after i == S.index before i))) = ()

let result_correspondence (accepted:bool) (before input left right:S.seq U8.t)
  (len capacity left_len right_len:U32.t) : Lemma
  (requires (M.selected_result accepted before input left len capacity left_len /\
    M.selected_result accepted before input right len capacity right_len))
  (ensures (left_len == right_len /\ S.length left == S.length right /\
    (forall (i:nat). i < S.length left ==> S.index left i == S.index right i))) = ()
