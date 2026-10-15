module DNS.Worker.QuestionModel

module U8 = FStar.UInt8
module U32 = FStar.UInt32
module S = FStar.Seq
module H = DNS.Worker.MinimalModel
module B = DNS.QUIC.StreamModel

noextract
let rec scan (input:S.seq U8.t) (len:nat{len <= S.length input /\ len <= 271})
  (pos:nat{pos <= len}) (consumed:nat{consumed <= 255})
  : Tot (n:nat{n <= 255}) (decreases (len - pos)) =
  if pos >= len then 0 else
  let label = U8.v (S.index input pos) in
  if label = 0 then (if consumed < 255 then consumed + 1 else 0) else
  if label > 63 then 0 else
  let next_pos = pos + 1 + label in
  let next_consumed = consumed + 1 + label in
  if next_pos > len || next_consumed > 255 then 0 else
  scan input len next_pos next_consumed

noextract
let valid_id (input:S.seq U8.t) (len:U32.t) : bool =
  U32.v len >= 12 && S.length input >= U32.v len &&
  S.index input 0 = 0uy && S.index input 1 = 0uy

noextract
let header_shape (input:S.seq U8.t) : bool =
  S.length input >= 12 &&
  S.index input 4 = 0uy && S.index input 5 = 1uy &&
  S.index input 6 = 0uy && S.index input 7 = 0uy &&
  S.index input 8 = 0uy && S.index input 9 = 0uy &&
  S.index input 10 = 0uy && S.index input 11 = 0uy

noextract
let eligible (input:S.seq U8.t) (len:U32.t) : bool =
  if not (valid_id input len) || U32.v len < 17 || U32.v len > 271 ||
    not (header_shape input) then false else
  let n = scan input (U32.v len) 12 0 in
  n > 0 && n + 16 = U32.v len

noextract
let response_length (request_len capacity:U32.t) : U32.t =
  if U32.v request_len < 17 || U32.v request_len > 271 || U32.lt capacity request_len
  then 0ul else request_len

noextract
let header_byte (input:S.seq U8.t{S.length input >= 12}) (i:nat) : U8.t =
  if i = 5 then 1uy else H.header_byte false input i

noextract
let response_prefix (before input after:S.seq U8.t) (len count:nat) : prop =
  17 <= len /\ len <= 271 /\ len <= S.length input /\ len <= S.length before /\
  count <= 12 /\ S.length after == S.length before /\
  (forall (i:nat). i < S.length after ==>
    S.index after i ==
      (if i < count then header_byte input i else
       if 12 <= i && i < len then S.index input i else S.index before i))

let copied_prefix (before input current:S.seq U8.t) (len:nat) : Lemma
  (requires (17 <= len /\ len <= 271 /\
    B.copied_bytes before input current 12 12 (len - 12)))
  (ensures (response_prefix before input current len 0)) = ()

let prefix_step (before input current:S.seq U8.t) (len count:nat) (byte:U8.t)
  : Lemma
    (requires (response_prefix before input current len count /\ count < 12 /\
      byte == header_byte input count))
    (ensures (response_prefix before input (S.upd current count byte) len (count + 1))) = ()

noextract
let response_result (before input after:S.seq U8.t)
  (request_len capacity result:U32.t) : prop =
  result == response_length request_len capacity /\
  (if U32.v result = 0 then after == before else
    response_prefix before input after (U32.v request_len) 12)

let success_result (before input after:S.seq U8.t) (request_len capacity:U32.t) : Lemma
  (requires (17 <= U32.v request_len /\ U32.v request_len <= 271 /\
    U32.v request_len <= U32.v capacity /\
    response_prefix before input after (U32.v request_len) 12))
  (ensures (response_result before input after request_len capacity request_len)) = ()

noextract
let selected_result (accepted:bool) (before input after:S.seq U8.t)
  (request_len capacity result:U32.t) : prop =
  (accepted ==> eligible input request_len) /\
  (if not (valid_id input request_len) then result == 0ul /\ after == before else
   if accepted then response_result before input after request_len capacity result else
   H.response_result true before input after request_len capacity result)

noextract
let selector_result (before input after:S.seq U8.t)
  (request_len capacity result:U32.t) : prop =
  exists (accepted:bool). selected_result accepted before input after request_len capacity result

let success_byte (before input after:S.seq U8.t)
  (request_len capacity result:U32.t) (i:nat) : Lemma
  (requires (response_result before input after request_len capacity result /\
    U32.v result > 0 /\ i < S.length before))
  (ensures (S.length input >= 17 /\ S.length after == S.length before /\
    S.index after i == (if i < 12 then header_byte input i else
      if i < U32.v request_len then S.index input i else S.index before i))) = ()

let selected_no_write (accepted:bool) (before input after:S.seq U8.t)
  (request_len capacity result:U32.t) : Lemma
  (requires (selected_result accepted before input after request_len capacity result /\ result == 0ul))
  (ensures (after == before)) = ()
