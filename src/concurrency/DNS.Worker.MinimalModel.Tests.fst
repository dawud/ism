module DNS.Worker.MinimalModel.Tests

module M = DNS.Worker.MinimalModel
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32

let result_bounds (request_len capacity:U32.t) : Lemma (
  (M.response_length request_len capacity == 0ul <==>
    U32.v request_len < 12 \/ U32.v capacity < 12) /\
  (M.response_length request_len capacity <> 0ul ==>
    M.response_length request_len capacity == 12ul /\ U32.v capacity >= 12)) = ()

let short_and_exact_limits () : Lemma (
  M.response_length 0ul 12ul == 0ul /\
  M.response_length 11ul 12ul == 0ul /\
  M.response_length 12ul 0ul == 0ul /\
  M.response_length 12ul 11ul == 0ul /\
  M.response_length 12ul 12ul == 12ul /\
  M.response_length 4294967295ul 4294967295ul == 12ul) = ()

let exact_formerr (input:S.seq U8.t{S.length input >= 4}) : Lemma (
  M.header_byte true input 0 == S.index input 0 /\
  M.header_byte true input 1 == S.index input 1 /\
  M.header_byte true input 2 == 0x81uy /\ M.header_byte true input 3 == 0x01uy /\
  (forall (i:nat). i >= 4 ==> M.header_byte true input i == 0uy)) = ()

let empty_noerror_masks () : Lemma (
  U8.logor 0x80uy (U8.logand 0xffuy 0x79uy) == 0xf9uy /\
  U8.logand 0xffuy 0x10uy == 0x10uy /\
  U8.logor 0x80uy (U8.logand 0uy 0x79uy) == 0x80uy /\
  U8.logand 0uy 0x10uy == 0uy) = ()

(* The standard bit lemmas make the zero-mask case explicit. *)
let empty_noerror_cleared_flags (input:S.seq U8.t{S.length input >= 4}) : Lemma
  (requires (S.index input 2 == 0uy /\ S.index input 3 == 0uy))
  (ensures (M.header_byte false input 2 == 0x80uy /\
    M.header_byte false input 3 == 0uy)) =
  empty_noerror_masks ();
  assert (M.header_byte false input 2 == U8.logor 0x80uy (U8.logand (S.index input 2) 0x79uy));
  assert (M.header_byte false input 3 == U8.logand (S.index input 3) 0x10uy);
  let hi = M.header_byte false input 2 in
  let lo = M.header_byte false input 3 in
  FStar.UInt.logand_commutative #8 0 121;
  FStar.UInt.logand_lemma_1 #8 121;
  FStar.UInt.logand_commutative #8 0 16;
  FStar.UInt.logand_lemma_1 #8 16;
  FStar.UInt.logor_lemma_1 #8 128;
  assert (U8.v hi == 128);
  assert (U8.v lo == 0);
  U8.v_inj hi 0x80uy;
  U8.v_inj lo 0uy;
  ()

let empty_noerror_set_flags (input:S.seq U8.t{S.length input >= 4}) : Lemma
  (requires (S.index input 2 == 0xffuy /\ S.index input 3 == 0xffuy))
  (ensures (M.header_byte false input 2 == 0xf9uy /\
    M.header_byte false input 3 == 0x10uy)) =
  assert (M.header_byte false input 2 == U8.logor 0x80uy (U8.logand (S.index input 2) 0x79uy));
  assert (M.header_byte false input 3 == U8.logand (S.index input 3) 0x10uy);
  FStar.UInt.logand_commutative #8 255 121;
  FStar.UInt.logand_lemma_2 #8 121;
  FStar.UInt.logand_commutative #8 255 16;
  FStar.UInt.logand_lemma_2 #8 16;
  assert_norm (pow2 7 == 128);
  FStar.UInt.logor_disjoint #8 128 121 7;
  ()

let rejection_preserves_all (formerr:bool) (before input after:S.seq U8.t)
  (request_len capacity:U32.t) : Lemma
  (requires (M.response_result formerr before input after request_len capacity 0ul))
  (ensures (after == before)) = ()

let success_preserves_tail (formerr:bool) (before input after:S.seq U8.t)
  (request_len capacity result:U32.t) (i:nat) : Lemma
  (requires (M.response_result formerr before input after request_len capacity result /\
    U32.v result > 0 /\ 12 <= i /\ i < S.length before))
  (ensures (S.index after i == S.index before i)) = ()

let result_correspondence (formerr:bool) (before input left right:S.seq U8.t)
  (request_len capacity left_len right_len:U32.t) : Lemma
  (requires (M.response_result formerr before input left request_len capacity left_len /\
    M.response_result formerr before input right request_len capacity right_len))
  (ensures (left_len == right_len /\ S.length left == S.length right /\
    (forall (i:nat). i < S.length left ==> S.index left i == S.index right i))) = ()
