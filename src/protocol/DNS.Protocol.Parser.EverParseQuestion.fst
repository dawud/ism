module DNS.Protocol.Parser.EverParseQuestion

friend EverParse3d.Kinds
friend EverParse3d.Prelude
friend EverParse3d.Actions.Base
friend DNSProtocol
friend DNS.Protocol.Parser.EverParseHeader
friend DNS.Protocol.Parser.EverParseLabels

module H = DNS.Protocol.Parser.EverParseHeader
module R = DNS.Protocol.Parser.EverParseName
module Q = DNS.Protocol.Parser.EverParseLabels
module LP = LowParse.Spec.Base
module C = LowParse.Spec.Combinators
module I = LowParse.Spec.Int
module D = DNSProtocol
module P = EverParse3d.Prelude
open DNS.Protocol.Parser.EverParseLabels

let words (s:LP.bytes) (pos:nat{pos+4 <= S.length s}) =
  (H.field s pos, H.field s (pos+2))

let read_words (s:LP.bytes) (pos:nat) (len:nat{pos+len <= S.length s /\ len >= 4}) : Lemma
  (LP.parse (fields 0uy) (cut s pos len) == Some (words s pos, 4)) =
  let input = cut s pos len in
  H.word input;
  drop_cut s pos len 2;
  H.word (cut s (pos+2) (len-2));
  assert (S.index input 0 == S.index s pos);
  assert (S.index input 1 == S.index s (pos+1));
  assert (S.index (cut s (pos+2) (len-2)) 0 == S.index s (pos+2));
  assert (S.index (cut s (pos+2) (len-2)) 1 == S.index s (pos+3));
  C.nondep_then_eq I.parse_u16 I.parse_u16 input

let root_words (w:U16.t & U16.t) :
  (x:C.parse_filter_refine is_root & (U16.t & U16.t)) = (| 0uy, w |)

let read_suffix (s:LP.bytes) (pos:nat{pos < S.length s /\ S.index s pos == 0uy})
  (len:nat{pos+len <= S.length s /\ len >= 5}) : Lemma
  (LP.parse suffix (cut s pos len) == Some (root_words (words s (pos+1)), 5)) =
  let input = cut s pos len in
  first s pos len;
  byte input;
  C.parse_filter_eq I.parse_u8 is_root input;
  assert (LP.parse (C.parse_filter I.parse_u8 is_root) input == Some (0uy,1));
  drop_cut s pos len 1;
  read_words s (pos+1) (len-1);
  dep_ok (C.parse_filter I.parse_u8 is_root) fields input 0uy (words s (pos+1)) 1 4

let valid_length (n:U32.t{1 <= U32.v n /\ U32.v n <= 255}) (s:LP.bytes) : Lemma
  (LP.parse (C.parse_filter P.parse_unit (valid n)) s == Some ((),0)) =
  assert (valid n ());
  assert (LP.parse P.parse_unit s == Some ((),0));
  C.parse_filter_eq P.parse_unit (valid n) s

let rec root_zero (s:LP.bytes) (pos last:nat) (name:N.qname{R.spells s pos last name})
  : Lemma (ensures (S.index s last == 0uy)) (decreases name) =
  match name with
  | [] -> ()
  | data::tl -> root_zero s (pos+1+L.length data) last tl

#push-options "--split_queries always"
let read_body (s:LP.bytes) (pos:nat) (len:nat{pos+len <= S.length s})
  (n:qlen{U32.v n+4 <= len /\ S.length (cut s pos len) == len})
  (name:N.qname{R.spells s pos (pos+U32.v n-1) name}) : Lemma
  (LP.parse (body n ()) (cut s pos len) ==
    Some ((L.map encode name, root_words (words s (pos+U32.v n))), U32.v n+4)) =
  let m = U32.v n - 1 in
  let input = cut s pos len in
  assert (S.length input == len);
  assert (m + 5 <= len);
  read_prefix s pos len n name;
  root_zero s pos (pos+m) name;
  read_suffix s (pos+m) (len-m);
  drop_cut s pos len m;
  assert (S.slice input m (S.length input) == cut s (pos+m) (len-m));
  assert (LP.parse suffix (S.slice input m (S.length input)) ==
    Some (root_words (words s (pos+U32.v n)), 5));
  C.nondep_then_eq (labels n) suffix input

let join (input:LP.bytes) (n:qlen{U32.v n+4 <= S.length input}) (name:N.qname) (w:U16.t & U16.t) : Lemma
  (requires (LP.parse (body n ()) input == Some ((L.map encode name, root_words w), U32.v n+4)))
  (ensures (LP.parse (question n) input == Some ((| (), (L.map encode name, root_words w) |), U32.v n+4))) =
  valid_length n input;
  assert (S.equal (S.slice input 0 (S.length input)) input);
  dep_ok (C.parse_filter P.parse_unit (valid n)) (body n) input () (L.map encode name, root_words w) 0 (U32.v n+4)

let generated (s:LP.bytes) (pos:nat) (len:nat{pos+len <= S.length s})
  (n:qlen{U32.v n+4 <= len /\ S.length (cut s pos len) == len})
  (name:N.qname{R.spells s pos (pos+U32.v n-1) name}) : Lemma
  (LP.parse (question n) (cut s pos len) ==
    Some ((| (), (L.map encode name, root_words (words s (pos+U32.v n))) |), U32.v n+4)) =
  let input = cut s pos len in
  let w = words s (pos+U32.v n) in
  read_body s pos len n name;
  join input n name w

#pop-options

open DNS.Protocol

let as_question (name:N.qname) (w:U16.t & U16.t) : DNS.Protocol.question =
  { qname = name; qtype = DNS.Constants.u16_to_qtype (fst w); qclass = snd w }

let project_name (input:list U8.t) (name:N.qname{N.dns_name_length name <= 255}) (rest:list U8.t) : Lemma
  (requires (N.parse_qname_bounded 128 255 input == Some (name,rest)))
  (ensures (N.parse_qname 128 input == Some (name,rest))) = ()

let project_question (input:list U8.t) (name:N.qname) (a b c d:U8.t) (rest:list U8.t) : Lemma
  (requires (N.parse_qname 128 input == Some (name,a::b::c::d::rest)))
  (ensures (M.parse_question_bytes input ==
    Some (as_question name (M.u16_from_be a b, M.u16_from_be c d),rest))) = ()

let expand (s:LP.bytes) (j:nat) (len:nat{0 < len /\ j+len <= S.length s}) : Lemma
  (M.sequence_bytes s j len == S.index s j :: M.sequence_bytes s (j+1) (len-1)) = ()

#push-options "--fuel 0 --ifuel 0 --split_queries always --z3rlimit 50"
let reference (s:LP.bytes) (pos:nat) (len:nat{pos+len <= S.length s})
  (n:qlen{U32.v n+4 <= len})
  (name:N.qname{R.spells s pos (pos+U32.v n-1) name /\ N.dns_name_length name <= 255}) : Lemma
  (M.parse_question_bytes (M.sequence_bytes s pos len) ==
    Some (as_question name (words s (pos+U32.v n)), M.sequence_bytes s (pos+U32.v n+4) (len-U32.v n-4))) =
  assert (R.spells s pos (pos+U32.v n-1) name);
  let i = pos+U32.v n in
  R.reference_name s pos (i-1) name (pos+len) 255 128;
  let input = M.sequence_bytes s pos len in
  project_name (M.sequence_bytes s pos (pos+len-pos)) name (M.sequence_bytes s (i-1+1) (pos+len-(i-1)-1));
  let split (j:nat{i <= j /\ j < i+4}) : Lemma
    (M.sequence_bytes s j (pos+len-j) ==
     S.index s j :: M.sequence_bytes s (j+1) (pos+len-j-1)) = expand s j (pos+len-j) in
  split i; split (i+1); split (i+2); split (i+3);
  project_question input name (S.index s i) (S.index s (i+1)) (S.index s (i+2)) (S.index s (i+3))
    (M.sequence_bytes s (i+4) (pos+len-i-4))

#pop-options
noextract
let matches_generated (input:LP.bytes) (n:qlen) (name:N.qname) (w:U16.t & U16.t) : GTot prop =
  match LP.parse (D.parser__dns_uncompressed_question n) input with
  | None -> False
  | Some ((| _, (ls, (| root, pair |)) |), used) ->
    ls == L.map encode name /\ root == 0uy /\ pair == w /\ used == U32.v n+4

let correspondence (s:LP.bytes) (pos:nat) (len:nat{pos+len <= S.length s})
  (n:qlen{U32.v n+4 <= len})
  (name:N.qname{R.spells s pos (pos+U32.v n-1) name}) : Lemma
  (matches_generated (cut s pos len) n name (words s (pos+U32.v n))) =
  assert (S.length (cut s pos len) == len);
  generated s pos len n name;
  question_identity n

let pair_of_label (l:D.type__dns_label) : (U8.t & list U8.t) =
  let (| b, bytes |) = l in (b, bytes)

let rec tagged_labels (name:N.qname) : Lemma
  (ensures (L.map pair_of_label (L.map encode name) == L.map tagged name)) (decreases name) =
  match name with
  | [] -> ()
  | h::tl ->
    assert (pair_of_label (encode h) == tagged h);
    tagged_labels tl

(* The question_identity lemma equates this parser with the generated parser. *)
noextract
let parse_generated (input:LP.bytes) (n:qlen)
  : GTot (option (list (U8.t & list U8.t) & U8.t & (U16.t & U16.t) & nat)) =
  match LP.parse (Q.question n) input with
  | None -> None
  | Some ((| _, (ls, (| root, pair |)) |), used) ->
    Some (L.map pair_of_label ls, root, pair, used)

#push-options "--split_queries always"
let project (input:LP.bytes) (n:qlen) (name:N.qname) (w:U16.t & U16.t) : Lemma
  (requires (matches_generated input n name w))
  (ensures (parse_generated input n == Some (L.map tagged name, 0uy, w, U32.v n+4) /\
    Some? (LP.parse (D.parser__dns_uncompressed_question n) input))) =
  tagged_labels name;
  question_identity n;
  match LP.parse (Q.question n) input with
  | None -> ()
  | Some ((| _, (ls, (| root, pair |)) |), used) -> ()

#pop-options

let empty (s:LP.bytes) (i:nat{i <= S.length s}) : Lemma (M.sequence_bytes s i 0 == []) = ()

#push-options "--split_queries always"
(* Keep the generated parser result available for the call to the validator. *)
let selected_result (s:LP.bytes) (len:U32.t{W.eligible s len}) : Lemma
  (let n = selected s len in
   let input = S.slice s 12 (U32.v len) in
   let result = M.parse_question_bytes (M.sequence_bytes s 12 (U32.v len-12)) in
   Some? (LP.parse (D.parser__dns_uncompressed_question n) input) /\
   (match result with
    | None -> False
    | Some (q, rest) ->
      rest == [] /\ N.dns_name_length q.DNS.Protocol.qname == U32.v n /\
      (match parse_generated input n with
       | None -> False
       | Some (ls, root, (qt,qc), used) ->
         ls == L.map tagged q.DNS.Protocol.qname /\ root == 0uy /\
         DNS.Constants.u16_to_qtype qt == q.DNS.Protocol.qtype /\ qc == q.DNS.Protocol.qclass /\
         used == U32.v n+4 /\ used == S.length input))) =
  let n = selected s len in
  let k = U32.v len-12 in
  let name = R.scanned s (U32.v len) 12 0 (U32.v n) in
  let w = words s (12+U32.v n) in
  assert (12+k == U32.v len);
  assert (cut s 12 k == S.slice s 12 (U32.v len));
  assert (N.dns_name_length name == U32.v n);
  empty s (U32.v len);
  reference s 12 k n name;
  assert (M.parse_question_bytes (M.sequence_bytes s 12 k) == Some (as_question name w, []));
  correspondence s 12 k n name;
  project (cut s 12 k) n name w;
  assert (parse_generated (S.slice s 12 (U32.v len)) n == Some (L.map tagged name, 0uy, w, k))

#pop-options

let selected_question s len = selected_result s len

#push-options "--split_queries always"
noextract
let validate_selected s len n #extra ctxt handler sl size pos =
  let h = ST.get () in
  selected_result s len;
  assert (Some? (LP.parse (D.parser__dns_uncompressed_question n) (IS.get_remaining sl h)));
  assert (Some? (parse_generated (IS.get_remaining sl h) n));
  assert (let Some (_, _, _, used) = parse_generated (IS.get_remaining sl h) n in used == S.length (IS.get_remaining sl h));
  question_identity n;
  assert (let Some (_, used) = LP.parse (D.parser__dns_uncompressed_question n) (IS.get_remaining sl h) in used == S.length (IS.get_remaining sl h));
  let res = D.validate__dns_uncompressed_question n #extra ctxt handler sl size pos in
  let h' = ST.get () in
  assert (IS.live sl h');
  assert (V.is_success res ==>
    EverParse3d.Actions.Base.valid_consumed (D.parser__dns_uncompressed_question n) h h' sl);
  assert (V.is_success res ==>
    (let input = IS.get_remaining sl h in
     S.equal (IS.get_remaining sl h') (S.slice input (S.length input) (S.length input))));
  assert (V.is_success res ==> S.length (IS.get_remaining sl h') == 0);
  assert (not (V.is_success res) ==> V.get_validator_error_kind res == V.get_validator_error_kind V.validator_error_action_failed);
  res
#pop-options
