module DNS.QUIC.TableModel

(* Shared slot-permutation contract. Pointer identities are abstract here. *)
module S = FStar.Seq
module SP = FStar.Seq.Properties

let contains (#a:Type0) (slots:S.seq a) (p:a) : prop =
  exists (i:nat). i < S.length slots /\ S.index slots i == p

let distinct (#a:Type0) (slots:S.seq a) : prop =
  forall (i:nat) (j:nat). i < S.length slots /\ j < S.length slots /\ i <> j ==>
    S.index slots i =!= S.index slots j

noextract
let close_result (#a:Type0) (slots:S.seq a) (count:nat) (matches:a -> GTot prop)
  (order:S.seq a) (next:nat) : prop =
  if count <= S.length slots then
    (next == count /\ order == slots /\
      (forall (i:nat). i < count ==> ~ (matches (S.index slots i)))) \/
    (next + 1 == count /\
      (exists (i:nat). i < count /\ matches (S.index slots i) /\
        (forall (j:nat). j < i ==> ~ (matches (S.index slots j))) /\
        order == SP.swap slots i (count - 1)))
  else False

let lemma_swap_distinct (#a:Type0) (slots:S.seq a)
  (i:nat{i < S.length slots}) (j:nat{j < S.length slots})
  : Lemma (distinct slots ==> distinct (SP.swap slots i j)) = ()

let lemma_swap_contains (#a:Type0) (slots:S.seq a)
  (i:nat{i < S.length slots}) (j:nat{j < S.length slots})
  : Lemma (forall p. contains slots p <==> contains (SP.swap slots i j) p) = ()
