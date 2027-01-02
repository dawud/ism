module DNS.Protocol.Parser.EverParseQuestion

module M = DNS.Protocol.ParserModel
module N = DNS.Name
module W = DNS.Worker.QuestionModel
module L = FStar.List.Tot

module U16 = FStar.UInt16

module V = EverParse3d.ErrorCode
module A = EverParse3d.Actions.Common
module B = LowStar.Buffer
module IS = EverParse3d.InputStream.All
module U64 = FStar.UInt64
module ST = FStar.HyperStack.ST

module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32

type qlen = n:U32.t{1 <= U32.v n /\ U32.v n <= 255}
let tagged (data:N.label) : U8.t & list U8.t = (U8.uint_to_t (L.length data),data)

let selected (s:S.seq U8.t) (len:U32.t{W.eligible s len}) :
  GTot (n:qlen{U32.v n == W.scan s (U32.v len) 12 0 /\ U32.v len == U32.v n+16}) =
  U32.uint_to_t (W.scan s (U32.v len) 12 0)

noextract
val parse_generated (input:S.seq U8.t) (n:qlen)
  : GTot (option (list (U8.t & list U8.t) & U8.t & (U16.t & U16.t) & nat))

(* The worker passes the exact question slice to the validator, starting at offset 12. *)
val selected_question (s:S.seq U8.t) (len:U32.t{W.eligible s len}) : Lemma
  (let n = selected s len in
   let input = S.slice s 12 (U32.v len) in
   let result = M.parse_question_bytes (M.sequence_bytes s 12 (U32.v len-12)) in
   (match result with
    | None -> False
    | Some (q, rest) ->
      rest == [] /\ N.dns_name_length q.DNS.Protocol.qname == U32.v n /\
      (match parse_generated input n with
       | None -> False
       | Some (ls, root, (qt,qc), used) ->
         ls == L.map tagged q.DNS.Protocol.qname /\ root == 0uy /\
         DNS.Constants.u16_to_qtype qt == q.DNS.Protocol.qtype /\ qc == q.DNS.Protocol.qclass /\
         used == U32.v n+4 /\ used == S.length input)))

noextract
val validate_selected
  (s:S.seq U8.t) (len:U32.t{W.eligible s len})
  (n:qlen{n == selected s len})
  (#extra:IS.extra_t #IS.t)
  (ctxt:A.app_ctxt) (handler:A.error_handler)
  (sl:IS.t) (size:IS.tlen sl) (pos:V.pos_t)
  : ST.Stack U64.t
  (requires fun h ->
    IS.live sl h /\ B.live h ctxt /\
    IS.get_remaining sl h == S.slice s 12 (U32.v len) /\
    U64.v pos == S.length (IS.get_read sl h) /\
    B.loc_disjoint (A.app_loc ctxt A.eloc_none) (IS.footprint sl))
  (ensures fun h res h' ->
    IS.live sl h' /\
    (if V.is_success res then S.length (IS.get_remaining sl h') == 0
     else V.get_validator_error_kind res == V.get_validator_error_kind V.validator_error_action_failed))
