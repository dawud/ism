module DNS.Protocol.Parser.EverParseLabels

friend EverParse3d.Kinds
friend EverParse3d.Prelude
friend EverParse3d.Actions.Base
friend DNSProtocol

module LP = LowParse.Spec.Base
module C = LowParse.Spec.Combinators
module I = LowParse.Spec.Int
module LL = LowParse.Spec.List
module F = LowParse.Spec.FLData
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module D = DNSProtocol
module T = FStar.Tactics
module P = EverParse3d.Prelude

(* Normalize the generated parsers to the LowParse combinators used in the proofs below. *)
let is_len (b:U8.t) = U8.gt b 0uy && U8.lte b 63uy
let payload (b:C.parse_filter_refine is_len) =
  P.parse_nlist (P.uint8_to_uint32 b) None P.parse____UINT8
let label = C.parse_dtuple2 (C.parse_filter I.parse_u8 is_len) payload
let label_identity () : Lemma (D.parser__dns_label == label) =
  assert (D.parser__dns_label == label) by (T.norm [delta; iota; zeta; primops]; T.trefl ())

let is_root (b:U8.t) = b = 0uy
let fields (_:C.parse_filter_refine is_root) = C.nondep_then I.parse_u16 I.parse_u16
let suffix = C.parse_dtuple2 (C.parse_filter I.parse_u8 is_root) fields
let valid (n:U32.t) (_:unit) = U32.gte n (P.uint8_to_uint32 1uy) && U32.lte n (P.uint8_to_uint32 255uy)
let labels (n:U32.t{U32.v n >= 1}) = P.parse_nlist (U32.sub n (P.uint8_to_uint32 1uy)) None D.parser__dns_label
let body (n:U32.t) (_:C.parse_filter_refine (valid n)) = C.nondep_then (labels n) suffix
let question (n:U32.t) = C.parse_dtuple2 (C.parse_filter P.parse_unit (valid n)) (body n)
let question_identity (n:U32.t{U32.v n >= 1}) : Lemma (D.parser__dns_uncompressed_question n == question n) =
  assert (D.parser__dns_uncompressed_question n == question n) by (T.norm [delta; iota; zeta; primops]; T.trefl ())

let byte (s:LP.bytes{S.length s > 0}) : Lemma
  (LP.parse I.parse_u8 s == Some (S.index s 0, 1)) =
  I.parse_u8_spec' s;
  LP.parser_kind_prop_equiv I.parse_u8_kind I.parse_u8

module M = DNS.Protocol.ParserModel
module N = DNS.Name
module R = DNS.Protocol.Parser.EverParseName
module L = FStar.List.Tot
let cut (s:LP.bytes) (pos:nat) (len:nat{pos + len <= S.length s}) = S.slice s pos (pos+len)
let drop_cut (s:LP.bytes) (pos:nat) (len:nat{pos + len <= S.length s}) (i:nat{i <= len}) : Lemma
  (S.slice (cut s pos len) i len == cut s (pos+i) (len-i)) =
  assert (S.equal (S.slice (cut s pos len) i len) (cut s (pos+i) (len-i)))

let first (s:LP.bytes) (pos:nat) (len:nat{len > 0 /\ pos+len <= S.length s}) : Lemma
  (S.index (cut s pos len) 0 == S.index s pos) = ()

let rec bytes (s:LP.bytes) (pos:nat) (len:nat{pos + len <= S.length s})
  : Lemma (ensures (LP.parse (LL.parse_list I.parse_u8) (cut s pos len) ==
      Some (M.sequence_bytes s pos len, len)))
    (decreases len) =
  let b = cut s pos len in
  LL.parse_list_eq I.parse_u8 b;
  if len > 0 then (
    byte b;
    assert (S.equal (S.slice b 1 len) (cut s (pos+1) (len-1)));
    bytes s (pos+1) (len-1)
  )

let read_payload (s:LP.bytes) (pos:nat)
  (b:C.parse_filter_refine is_len{pos + U8.v b <= S.length s})
  (len:nat{U8.v b <= len /\ pos+len <= S.length s}) : Lemma
  (LP.parse (payload b) (cut s pos len) == Some (M.sequence_bytes s pos (U8.v b), U8.v b)) =
  bytes s pos (U8.v b);
  assert (S.equal (S.slice (cut s pos len) 0 (U8.v b)) (cut s pos (U8.v b)));
  assert (LP.parse (payload b) (cut s pos len) ==
    LP.parse (F.parse_fldata (LL.parse_list I.parse_u8) (U32.v (P.uint8_to_uint32 b))) (cut s pos len))
    by (T.norm [delta; iota; zeta; primops]; T.trefl ())

let make_label (b:C.parse_filter_refine is_len) (data:list U8.t)
  : (x:C.parse_filter_refine is_len & P.nlist (P.uint8_to_uint32 x) P.___UINT8) =
  (| b, data |)

let dep_ok (#k1:LP.parser_kind) (#t1:Type) (p:LP.parser k1 t1)
  (#k2:LP.parser_kind) (#t2:t1 -> Tot Type) (q:(x:t1) -> LP.parser k2 (t2 x))
  (input:LP.bytes) (x:t1) (y:t2 x) (m:nat{m <= S.length input}) (n:nat{m+n <= S.length input}) : Lemma
  (requires (LP.parse p input == Some (x, m) /\
    LP.parse (q x) (S.slice input m (S.length input)) == Some (y, n)))
  (ensures (LP.parse (C.parse_dtuple2 p q) input == Some ((| x, y |), m+n))) =
  C.parse_dtuple2_eq p q input

let label_ok (input:LP.bytes{S.length input > 0}) (b:C.parse_filter_refine is_len)
  (data:list U8.t) (n:nat{n < S.length input}) : Lemma
  (requires (LP.parse (C.parse_filter I.parse_u8 is_len) input == Some (b, 1) /\
    LP.parse (payload b) (S.slice input 1 (S.length input)) == Some (data, n)))
  (ensures (LP.parse label input == Some (make_label b data, 1+n))) =
  dep_ok (C.parse_filter I.parse_u8 is_len) payload input b data 1 n;
  assert (LP.parse label input == Some ((| b, data |), 1+n))

let read_label (s:LP.bytes) (pos:nat{pos < S.length s})
  (b:U8.t{b == S.index s pos /\ is_len b})
  (len:nat{1+U8.v b <= len /\ pos+len <= S.length s}) : Lemma
  (LP.parse D.parser__dns_label (cut s pos len) ==
    Some (make_label b (M.sequence_bytes s (pos+1) (U8.v b)), 1+U8.v b)) =
  let input = cut s pos len in
  assert (S.length input == len);
  byte input;
  C.parse_filter_eq I.parse_u8 is_len input;
  first s pos len;
  drop_cut s pos len 1;
  read_payload s (pos+1) b (len-1);
  assert (LP.parse (C.parse_filter I.parse_u8 is_len) input == Some (b, 1));
  assert (LP.parse (payload b) (S.slice input 1 (S.length input)) == Some (M.sequence_bytes s (pos+1) (U8.v b), U8.v b));
  label_ok input b (M.sequence_bytes s (pos+1) (U8.v b)) (U8.v b);
  label_identity ()

let encode (data:N.label) : D.type__dns_label =
  make_label (U8.uint_to_t (L.length data)) data

let cons_ok (#k:LP.parser_kind) (#t:Type) (p:LP.parser k t)
  (input:LP.bytes) (x:t) (xs:list t) (m:nat{0 < m /\ m <= S.length input}) : Lemma
  (requires (LP.parse p input == Some (x,m) /\
    LP.parse (LL.parse_list p) (S.slice input m (S.length input)) ==
      Some (xs, S.length input-m)))
  (ensures (LP.parse (LL.parse_list p) input == Some (x::xs,S.length input))) =
  LL.parse_list_eq p input

let rec read_labels (s:LP.bytes) (pos last:nat) (name:N.qname{R.spells s pos last name})
  : Lemma (ensures (LP.parse (LL.parse_list D.parser__dns_label) (cut s pos (last-pos)) ==
      Some (L.map encode name, last-pos)))
    (decreases name) =
  let input = cut s pos (last-pos) in
  match name with
  | [] -> LL.parse_list_eq D.parser__dns_label input
  | data::tl ->
    let b = S.index s pos in
    let n = U8.v b in
    assert (is_len b /\ b == U8.uint_to_t (L.length data));
    read_label s pos b (last-pos);
    drop_cut s pos (last-pos) (1+n);
    read_labels s (pos+1+n) last tl;
    assert (make_label b (M.sequence_bytes s (pos+1) n) == encode data);
    assert (L.map encode name == encode data :: L.map encode tl);
    assert (S.length input == last-pos);
    assert (LP.parse (LL.parse_list D.parser__dns_label) (S.slice input (1+n) (S.length input)) ==
      Some (L.map encode tl, S.length input-(1+n)));
    cons_ok D.parser__dns_label input (encode data) (L.map encode tl) (1+n)

let prefix (s:LP.bytes) (pos:nat) (len:nat{pos+len <= S.length s}) (i:nat{i <= len}) : Lemma
  (S.slice (cut s pos len) 0 i == cut s pos i) =
  assert (S.equal (S.slice (cut s pos len) 0 i) (cut s pos i))

let labels_parser (n:U32.t{U32.v n >= 1}) (input:LP.bytes) : Lemma
  (LP.parse (labels n) input ==
    LP.parse (F.parse_fldata (LL.parse_list D.parser__dns_label) (U32.v n - 1)) input) =
  let k = U32.sub n (P.uint8_to_uint32 1uy) in
  assert (LP.parse (labels n) input ==
    LP.parse (F.parse_fldata (LL.parse_list D.parser__dns_label) (U32.v k)) input)
    by (T.norm [delta; iota; zeta; primops]; T.trefl ())

let read_prefix (s:LP.bytes) (pos:nat) (len:nat{pos+len <= S.length s})
  (n:U32.t{1 <= U32.v n /\ U32.v n <= len})
  (name:N.qname{R.spells s pos (pos+U32.v n-1) name}) : Lemma
  (LP.parse (labels n) (cut s pos len) == Some (L.map encode name, U32.v n-1)) =
  read_labels s pos (pos+U32.v n-1) name;
  prefix s pos len (U32.v n-1);
  labels_parser n (cut s pos len)
