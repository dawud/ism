module DNS.Protocol.Parser.EverParseName

module M = DNS.Protocol.ParserModel
module N = DNS.Name
module W = DNS.Worker.QuestionModel
module S = FStar.Seq
module U8 = FStar.UInt8
module L = FStar.List.Tot
type input = S.seq U8.t

(* The last offset identifies the zero root byte. Each label retains its original bytes. *)
let rec spells (s:input) (pos last:nat) (name:N.qname) : Tot prop (decreases name) =
  pos <= last /\ last < S.length s /\ N.dns_name_length name == last-pos+1 /\ (
  match name with
  | [] -> pos == last /\ S.index s last == 0uy
  | data::tl ->
    let n = U8.v (S.index s pos) in
    pos + 1 + n <= last /\ L.length data == n /\
    data == M.sequence_bytes s (pos+1) n /\ spells s (pos+1+n) last tl)

let rec scanned (s:input) (len:nat{len <= S.length s /\ len <= 271})
  (pos:nat{pos <= len}) (used:nat{used <= 255})
  (n:nat{W.scan s len pos used == n /\ n > 0})
  : GTot (name:N.qname{used < n /\ pos + n - used <= len /\ spells s pos (pos+n-used-1) name})
    (decreases (len-pos)) =
  if pos >= len then [] else
  let size = U8.v (S.index s pos) in
  if size = 0 then [] else
  if size > 63 || pos+1+size > len || used+1+size > 255 then [] else
  let tl = scanned s len (pos+1+size) (used+1+size) n in
  M.sequence_bytes s (pos+1) size :: tl

let rec split (s:input) (pos:nat) (len:nat{pos+len <= S.length s}) (n:nat{n <= len})
  : Lemma (ensures (L.splitAt n (M.sequence_bytes s pos len) ==
      (M.sequence_bytes s pos n, M.sequence_bytes s (pos+n) (len-n))))
    (decreases n) =
  if n > 0 then split s (pos+1) (len-1) (n-1)

#push-options "--split_queries always"
let parse_step (fuel:nat{fuel>0}) (remaining:nat) (b:U8.t) (tail:list U8.t) : Lemma
  (N.parse_qname_bounded fuel remaining (b::tail) ==
    (if b = 0uy then (if remaining >= 1 then Some ([], tail) else None)
     else if N.is_pointer b then None
     else let n = U8.v b in
       if n < 1 || n > 63 then None
       else if N.byte_length tail < n then None
       else if n+1 >= remaining then None
       else let data, next = N.take_label n tail in
         match N.parse_qname_bounded (fuel-1) (remaining-(n+1)) next with
         | Some (tl,rest) -> Some (data::tl, rest)
         | None -> None)) = ()

(* Each label consumes at least two bytes. The root needs one more step. *)
let rec reference_name (s:input) (pos last:nat) (name:N.qname{spells s pos last name})
  (endpos:nat{last < endpos /\ endpos <= S.length s})
  (remaining:nat{last-pos < remaining})
  (fuel:nat{last-pos < fuel+fuel})
  : Lemma (ensures (N.parse_qname_bounded fuel remaining (M.sequence_bytes s pos (endpos-pos)) ==
      Some (name, M.sequence_bytes s (last+1) (endpos-last-1))))
    (decreases name) =
  let b = S.index s pos in
  assert (M.sequence_bytes s pos (endpos-pos) == b :: M.sequence_bytes s (pos+1) (endpos-pos-1));
  assert (fuel > 0);
  parse_step fuel remaining b (M.sequence_bytes s (pos+1) (endpos-pos-1));
  match name with
  | [] -> assert (b == 0uy)
  | data::tl ->
    let n = U8.v (S.index s pos) in
    assert (b <> 0uy /\ not (N.is_pointer b) /\ 1 <= n /\ n <= 63 /\ n+1 < remaining);
    let bytes = M.sequence_bytes s (pos+1) (endpos-pos-1) in
    split s (pos+1) (endpos-pos-1) n;
    assert (N.take_label n bytes == (data, M.sequence_bytes s (pos+1+n) (endpos-pos-1-n)));
    reference_name s (pos+1+n) last tl endpos (remaining-1-n) (fuel-1)
#pop-options
