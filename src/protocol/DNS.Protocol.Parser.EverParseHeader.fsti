module DNS.Protocol.Parser.EverParseHeader

module S = FStar.Seq
module M = DNS.Protocol.ParserModel
module V = EverParse3d.ErrorCode
module A = EverParse3d.Actions.Common
module B = LowStar.Buffer
module IS = EverParse3d.InputStream.All
module U64 = FStar.UInt64
module ST = FStar.HyperStack.ST

noextract
let reference (s:S.seq FStar.UInt8.t) = M.parse_header_bytes (M.sequence_bytes s 0 (S.length s))

noextract
val parse_generated (s:S.seq FStar.UInt8.t) : GTot (option (M.raw_header & nat))

val header_agreement (s:S.seq FStar.UInt8.t) : Lemma
  (match parse_generated s with
   | None -> S.length s < 12 /\ reference s == None
   | Some (fields, used) ->
       used == 12 /\ S.length s >= 12 /\
       reference s == Some (M.raw_header_to_header fields, M.sequence_bytes s 12 (S.length s - 12)))

(* The generated validator contract permits an action error even for a parser with no actions. *)
noextract
val validate_header
  (#extra:IS.extra_t #IS.t)
  (ctxt:A.app_ctxt) (handler:A.error_handler)
  (sl:IS.t) (len:IS.tlen sl) (pos:V.pos_t)
  : ST.Stack U64.t
  (requires fun h ->
    IS.live sl h /\ B.live h ctxt /\
    U64.v pos == S.length (IS.get_read sl h) /\
    B.loc_disjoint (A.app_loc ctxt A.eloc_none) (IS.footprint sl))
  (ensures fun h res h' ->
    IS.live sl h' /\
    (let s = IS.get_remaining sl h in
     if V.is_success res then
       Some? (reference s) /\ S.length s >= 12 /\
       S.equal (IS.get_remaining sl h') (S.slice s 12 (S.length s))
     else
       V.get_validator_error_kind res <> V.get_validator_error_kind V.validator_error_action_failed ==>
       None? (reference s) /\ S.length s < 12))
