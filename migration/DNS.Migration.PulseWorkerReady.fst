module DNS.Migration.PulseWorkerReady
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module G = FStar.Ghost
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module B = DNS.QUIC.StreamModel
module D = DNS.Worker.ReadyModel
module H = DNS.Migration.PulseWorkerMinimal
module Q = DNS.Migration.PulseWorkerQuestion
module M = DNS.Migration.PulseMultiplexer
module P = DNS.Migration.PulseStream
module V = DNS.Worker.QuestionModel

#push-options "--fuel 4 --z3rlimit 40"

type parser_relation = S.seq U8.t -> U32.t -> U8.t -> prop

type parser (relation:parser_relation) =
  request:A.array U8.t -> length:U32.t -> #input:G.erased (S.seq U8.t) ->
  stt U8.t
    (A.pts_to request input ** pure (U32.v length <= S.length input /\ U32.v length <= 65535))
    (fun code -> A.pts_to request input ** pure (relation input length code))

noextract
let validated (relation:Q.validator_relation) (before input after:S.seq U8.t)
  (n:U32.t{U32.v n <= 65535}) (capacity len:U32.t) : prop =
  D.result D.Validated (Some (B.Processing n)) before input after capacity len /\
  (exists (accepted:bool). Q.validation_result relation input n accepted /\
    V.selected_result accepted before input after n capacity len)

noextract
let outcome (relation:Q.validator_relation) (parsed:parser_relation) (mode:U8.t)
  (phase:B.stream_phase) (before input after:S.seq U8.t) (capacity len:U32.t) : prop =
  match phase with
  | B.Processing n ->
    if U8.eq mode 0uy then validated relation before input after n capacity len
    else if U8.eq mode 1uy then D.result D.Formerr (Some phase) before input after capacity len
    else if U8.eq mode 2uy then D.result D.EmptyNoerror (Some phase) before input after capacity len
    else if U8.eq mode 3uy then
      (exists code. parsed input n code /\
        (if U8.eq code 1uy then validated relation before input after n capacity len
         else if U8.eq code 2uy then V.selected_result false before input after n capacity len
         else len == 0ul /\ before == after))
    else len == 0ul /\ before == after
  | _ -> len == 0ul /\ before == after

fn build_for_phase (#relation:Q.validator_relation) (check:Q.validator relation)
  (#parsed:parser_relation) (parse:parser parsed) (mode:U8.t) (phase:B.stream_phase)
  (request response:A.array U8.t) (capacity:U32.t)
  (#input #before:G.erased (S.seq U8.t))
requires A.pts_to request input ** A.pts_to response before
requires pure (U32.v capacity <= S.length before /\
  (match phase with B.Processing n -> U32.v n <= S.length input | _ -> True))
returns len:U32.t
ensures exists* after. A.pts_to request input ** A.pts_to response after **
  pure (outcome relation parsed mode phase before input after capacity len)
{
  match phase {
    B.Processing n -> {
      if (U8.eq mode 0uy) {
        Q.prepare_validated_response #relation check request response n capacity
      } else if (U8.eq mode 1uy) {
        H.prepare_error_response request response n capacity
      } else if (U8.eq mode 2uy) {
        H.prepare_empty_noerror_response request response n capacity
      } else if (U8.eq mode 3uy) {
        let code = parse request n;
        if (U8.eq code 1uy) {
          Q.prepare_validated_response #relation check request response n capacity
        } else if (U8.eq code 2uy) {
          let valid = Q.valid_id request n;
          if (valid) {
            let len = H.prepare_error_response request response n capacity;
            with after. assert A.pts_to response after;
            assert (pure (V.selected_result false before input after n capacity len));
            len
          } else { 0ul }
        } else { 0ul }
      } else { 0ul }
    }
    _ -> { 0ul }
  }
}

noextract
let first (c:M.connection_context) (slots:S.seq M.slot) (state:M.snapshot) (id:U64.t)
  (i:nat) : prop =
  U32.v c.M.cc_num <= S.length slots /\ i <= U32.v c.M.cc_num /\
  (forall (j:nat). j < i ==> (state (S.index slots j)).P.sc_id <> id) /\
  (i < U32.v c.M.cc_num ==> (state (S.index slots i)).P.sc_id == id)

let unique (c:M.connection_context) (slots:S.seq M.slot) (state:M.snapshot) (id:U64.t)
  (i j:nat) : Lemma
  (requires (first c slots state id i /\ first c slots state id j))
  (ensures (i == j)) = ()

(* The ghost index identifies the first match or the active count. Only the matching message requires byte ownership.
   The executable search must find the same index. *)
let selected (c:M.connection_context) (slots:S.seq M.slot) (state:M.snapshot) (i:nat)
  (input:S.seq U8.t) : slprop =
  if i < U32.v c.M.cc_num && i < S.length slots then
    A.pts_to (state (S.index slots i)).P.sc_buf input
  else emp

noextract
let result (relation:Q.validator_relation) (parsed:parser_relation)
  (c:M.connection_context) (slots:S.seq M.slot) (state:M.snapshot) (i:nat)
  (mode:U8.t) (before input after:S.seq U8.t) (capacity len:U32.t) : prop =
  if i < U32.v c.M.cc_num && i < S.length slots then
    outcome relation parsed mode (state (S.index slots i)).P.sc_phase before input after capacity len
  else len == 0ul /\ before == after

fn dispatch (#relation:Q.validator_relation) (check:Q.validator relation)
  (#parsed:parser_relation) (parse:parser parsed) (mode:U8.t) (cp:R.ref M.connection_context) (id:U64.t)
  (response:A.array U8.t) (capacity:U32.t)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#i:G.erased nat) (#input #before:G.erased (S.seq U8.t))
requires R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state **
  selected c slots state i input ** A.pts_to response before
requires pure (M.table_ok c slots pool /\ first c slots state id i /\
  (i < U32.v c.M.cc_num ==> 65535 <= S.length input) /\ U32.v capacity <= S.length before)
returns len:U32.t
ensures exists* after.
  R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state **
  selected c slots state i input ** A.pts_to response after **
  pure (result relation parsed c slots state i mode before input after capacity len)
{
  let index = M.find_stream cp id;
  unique c slots state id i (U32.v index);
  let conn = !cp;
  if (U32.lt index conn.M.cc_num) {
    let stream = M.read_slot conn.M.cc_active index;
    rewrite selected c slots state i input as A.pts_to stream.P.sc_buf input;
    let len = build_for_phase #relation check #parsed parse mode stream.P.sc_phase stream.P.sc_buf response capacity;
    rewrite A.pts_to stream.P.sc_buf input as selected c slots state i input;
    len
  } else { 0ul }
}

#pop-options
