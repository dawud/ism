module DNS.Protocol.Parser.EverParseHeader

friend EverParse3d.Kinds
friend EverParse3d.Prelude
friend EverParse3d.Actions.Base
friend DNSProtocol

module LP = LowParse.Spec.Base
module D = DNSProtocol

let header_kind () : Lemma (D.kind__dns_header == LP.total_constant_size_parser_kind 12) =
  assert_norm (D.kind__dns_header == LP.total_constant_size_parser_kind 12)

let header_length (s:LP.bytes) : Lemma
  (None? (LP.parse D.parser__dns_header s) <==> S.length s < 12)
  =
  header_kind ();
  LP.parser_kind_prop_equiv D.kind__dns_header D.parser__dns_header

module C = LowParse.Spec.Combinators
module I = LowParse.Spec.Int

(* Normalize the generated grammar before using the six LowParse word parsers. *)
let p2 = C.nondep_then I.parse_u16 I.parse_u16
let p3 = C.nondep_then I.parse_u16 p2
let p4 = C.nondep_then I.parse_u16 p3
let p5 = C.nondep_then I.parse_u16 p4
let p6 = C.nondep_then I.parse_u16 p5

let parser_identity () : Lemma (D.parser__dns_header == p6) =
  assert_norm (D.parser__dns_header == p6)

module E = FStar.Endianness
module U8 = FStar.UInt8

let word (s:LP.bytes{S.length s >= 2}) : Lemma
  (LP.parse I.parse_u16 s == Some (M.u16_from_be (S.index s 0) (S.index s 1), 2)) =
  I.parse_u16_spec s;
  LP.parser_kind_prop_equiv I.parse_u16_kind I.parse_u16;
  let b = S.slice s 0 2 in
  let hi = S.slice b 0 1 in
  E.reveal_be_to_n b;
  E.reveal_be_to_n hi;
  E.reveal_be_to_n (S.slice hi 0 0);
  assert_norm (pow2 8 == 256);
  assert (S.last hi == S.index s 0);
  assert (S.last b == S.index s 1);
  assert (E.be_to_n b == FStar.Int.mul #64 (U8.v (S.index s 0)) 256 + U8.v (S.index s 1))

let rest (s:LP.bytes) (i:nat{i <= S.length s}) = S.slice s i (S.length s)
let field (s:LP.bytes) (i:nat{i + 2 <= S.length s}) =
  M.u16_from_be (S.index s i) (S.index s (i + 1))

let read_field (s:LP.bytes) (i:nat{i + 2 <= S.length s}) : Lemma
  (LP.parse I.parse_u16 (rest s i) == Some (field s i, 2) /\
   rest (rest s i) 2 == rest s (i+2)) =
  word (rest s i);
  assert (S.equal (rest (rest s i) 2) (rest s (i+2)))

let raw (s:LP.bytes{S.length s >= 12}) : M.raw_header =
  (field s 0, (field s 2, (field s 4, (field s 6, (field s 8, field s 10)))))

let six_words (s:LP.bytes{S.length s >= 12}) : Lemma
  (LP.parse D.parser__dns_header s == Some (raw s, 12)) =
  parser_identity ();
  assert (S.equal s (rest s 0));
  read_field s 10;
  read_field s 8;
  C.nondep_then_eq I.parse_u16 I.parse_u16 (rest s 8);
  read_field s 6;
  C.nondep_then_eq I.parse_u16 p2 (rest s 6);
  read_field s 4;
  C.nondep_then_eq I.parse_u16 p3 (rest s 4);
  read_field s 2;
  C.nondep_then_eq I.parse_u16 p4 (rest s 2);
  read_field s 0;
  C.nondep_then_eq I.parse_u16 p5 s

(* The reference parser consumes the same prefix and returns the original suffix. *)
let read_reference (s:LP.bytes{S.length s >= 12}) : Lemma
  (reference s == Some (M.raw_header_to_header (raw s), M.sequence_bytes s 12 (S.length s - 12))) =
  let bytes = M.sequence_bytes s 0 (S.length s) in
  assert (DNS.Name.byte_length bytes == S.length s);
  let split (i:nat{i < 12}) : Lemma
    (M.sequence_bytes s i (S.length s - i) ==
     S.index s i :: M.sequence_bytes s (i+1) (S.length s - i - 1)) = () in
  split 0; split 1; split 2; split 3; split 4; split 5;
  split 6; split 7; split 8; split 9; split 10; split 11

noextract
let parse_generated s =
  match LP.parse D.parser__dns_header s with
  | None -> None
  | Some (fields, used) -> Some (fields, used)

let header_agreement s =
  header_length s;
  if S.length s < 12 then
    M.lemma_parse_header_rejects_short (M.sequence_bytes s 0 (S.length s))
  else (six_words s; read_reference s)

#push-options "--split_queries always"
noextract
let validate_header #extra ctxt handler sl len pos =
  let h = ST.get () in
  header_length (IS.get_remaining sl h);
  header_agreement (IS.get_remaining sl h);
  let res = D.validate__dns_header #extra ctxt handler sl len pos in
  let h' = ST.get () in
  assert (IS.live sl h');
  assert (V.is_success res ==> Some? (LP.parse D.parser__dns_header (IS.get_remaining sl h)));
  assert (V.is_success res ==> S.length (IS.get_remaining sl h) >= 12);
  assert (V.is_success res ==> Some? (reference (IS.get_remaining sl h)));
  assert (V.is_success res ==> S.equal (IS.get_remaining sl h') (rest (IS.get_remaining sl h) 12));
  res
#pop-options
