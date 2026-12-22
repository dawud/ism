module DNS.Worker.ReadyModel

module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module B = DNS.QUIC.StreamModel
module H = DNS.Worker.MinimalModel
module Q = DNS.Worker.QuestionModel

noextract
type builder =
  | Formerr
  | EmptyNoerror
  | Validated

noextract
let result (mode:builder) (phase:option B.stream_phase) (before input after:S.seq U8.t)
  (capacity len:U32.t) : prop =
  match phase with
  | Some (B.Processing n) ->
      (match mode with
       | Formerr -> H.response_result true before input after n capacity len
       | EmptyNoerror -> H.response_result false before input after n capacity len
       | Validated ->
           (len == 0ul \/ len == 12ul \/ len == n) /\
           (len == 0ul ==> after == before) /\
           Q.selector_result before input after n capacity len)
  | _ -> len == 0ul /\ after == before
