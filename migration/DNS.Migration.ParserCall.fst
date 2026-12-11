module DNS.Migration.ParserCall

module P = DNS.Protocol.ParserModel
module U32 = FStar.UInt32

type wrapper =
  | Question | Answer | A | Aaaa | TwoA | Name | Mx | Soa | Srv | Txt
  | PointerOwner | PointerName | PointerMx | PointerMname | PointerRname
  | PointerBoth | PointerSrv | Opt | QuestionOpt

type call = {
  target:wrapper;
  args0:U32.t; args1:U32.t; args2:U32.t;
  args3:U32.t; args4:U32.t; args5:U32.t
}

private let make_call target (a b c d e f:nat) : option call =
  if a > 65535 || b > 65535 || c > 65535 ||
     d > 65535 || e > 65535 || f > 65535 then None
  else Some { target; args0 = U32.uint_to_t a; args1 = U32.uint_to_t b;
    args2 = U32.uint_to_t c; args3 = U32.uint_to_t d;
    args4 = U32.uint_to_t e; args5 = U32.uint_to_t f }

let for_subset (kind:P.validator_kind) (bytes:list FStar.UInt8.t) : option call =
  match kind with
  | P.UncompressedQuestion ->
    make_call Question (P.generated_uncompressed_question_qname_length bytes) 0 0 0 0 0
  | P.UncompressedQuestionAnswerPacket ->
    (match P.generated_uncompressed_question_answer_packet_fields bytes with
     | None -> None
     | Some (q,n,r,t,_,first,second) ->
       if t = 1 then make_call A q n 0 0 0 0
       else if t = 28 then make_call Aaaa q n 0 0 0 0
       else if t = 2 || t = 5 || t = 12 then
         (match first with | Some a -> make_call Name q n a t 0 0 | None -> None)
       else if t = 15 then
         (match first with | Some a -> make_call Mx q n a 0 0 0 | None -> None)
       else if t = 6 then
         (match first, second with | Some a, Some b -> make_call Soa q n a b 0 0 | _, _ -> None)
       else if t = 33 then
         (match first with | Some a -> make_call Srv q n a 0 0 0 | None -> None)
       else if t = 16 then make_call Txt q n r 0 0 0
       else make_call Answer q n r 0 0 0)
  | P.UncompressedQuestionTwoAAnswerPacket ->
    (match P.generated_uncompressed_question_two_a_answer_packet_fields bytes with
     | Some (q,n,m) -> make_call TwoA q n m 0 0 0 | None -> None)
  | P.CompressedAnswerNamePacket ->
    (match P.generated_compressed_answer_name_packet_fields bytes with
     | Some (q,r,_,hi,lo) -> make_call PointerOwner q r hi lo 0 0 | None -> None)
  | P.CompressedNameRdataPacket ->
    (match P.generated_compressed_name_rdata_packet_fields bytes with
     | Some (q,n,t,hi,lo) -> make_call PointerName q n t hi lo 0 | None -> None)
  | P.CompressedMxPacket ->
    (match P.generated_compressed_mx_packet_fields bytes with
     | Some (q,n,hi,lo) -> make_call PointerMx q n hi lo 0 0 | None -> None)
  | P.CompressedSoaPacket ->
    (match P.generated_compressed_soa_packet_fields bytes with
     | Some (mname,q,n,other,hi,lo) ->
       make_call (if mname then PointerMname else PointerRname) q n other hi lo 0
     | None -> None)
  | P.CompressedBothSoaPacket ->
    (match P.generated_compressed_both_soa_packet_fields bytes with
     | Some (q,n,mh,ml,rh,rl) -> make_call PointerBoth q n mh ml rh rl | None -> None)
  | P.CompressedSrvPacket ->
    (match P.generated_compressed_srv_packet_fields bytes with
     | Some (q,n,hi,lo) -> make_call PointerSrv q n hi lo 0 0 | None -> None)
  | P.Edns0OptAdditionalPacket ->
    (match P.generated_edns0_opt_additional_packet_fields bytes with
     | Some (Some q,_,r) -> make_call QuestionOpt q r 0 0 0 0
     | Some (None,_,r) -> make_call Opt r 0 0 0 0 0
     | None -> None)
