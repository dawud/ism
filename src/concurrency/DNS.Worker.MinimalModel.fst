module DNS.Worker.MinimalModel

(* Shared header semantics. This model does not check DNS request validity
   or describe send completion. *)
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module S = FStar.Seq

noextract
let response_length (request_len capacity:U32.t) : U32.t =
  if U32.lt request_len 12ul || U32.lt capacity 12ul then 0ul else 12ul

noextract
let header_byte (formerr:bool) (input:S.seq U8.t{S.length input >= 4}) (i:nat) : U8.t =
  if i = 0 then S.index input 0 else
  if i = 1 then S.index input 1 else
  if i = 2 then
    (if formerr then 0x81uy else U8.logor 0x80uy (U8.logand (S.index input 2) 0x79uy)) else
  if i = 3 then
    (if formerr then 0x01uy else U8.logand (S.index input 3) 0x10uy) else
  0uy

noextract
let response_prefix (formerr:bool) (before input after:S.seq U8.t) (count:nat) : prop =
  S.length input >= 12 /\ S.length before >= 12 /\
  count <= 12 /\ S.length after == S.length before /\
  (forall (i:nat). i < S.length after ==>
    S.index after i == (if i < count then header_byte formerr input i else S.index before i))

noextract
let response_bytes (formerr:bool) (before input after:S.seq U8.t) : prop =
  response_prefix formerr before input after 12

let prefix_step (formerr:bool) (before input current:S.seq U8.t) (count:nat) (byte:U8.t)
  : Lemma
    (requires (response_prefix formerr before input current count /\ count < 12 /\
      byte == header_byte formerr input count))
    (ensures (response_prefix formerr before input (S.upd current count byte) (count + 1))) = ()

noextract
let response_result (formerr:bool) (before input after:S.seq U8.t)
  (request_len capacity result:U32.t) : prop =
  result == response_length request_len capacity /\
  (if U32.v result = 0 then after == before else response_bytes formerr before input after)

let success_header (formerr:bool) (before input after:S.seq U8.t)
  (request_len capacity result:U32.t) (i:nat{i < 12}) : Lemma
  (requires (response_result formerr before input after request_len capacity result /\
    U32.v result > 0))
  (ensures (S.length input >= 12 /\ S.length after >= 12 /\
    S.index after i == header_byte formerr input i)) = ()

let success_result (formerr:bool) (before input after:S.seq U8.t)
  (request_len capacity:U32.t) : Lemma
  (requires (U32.v request_len >= 12 /\ U32.v capacity >= 12 /\
    response_bytes formerr before input after))
  (ensures (response_result formerr before input after request_len capacity 12ul)) = ()
