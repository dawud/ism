module DNS.Migration.PulseShellScheduler
#lang-pulse

open Pulse.Lib.Pervasives
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module G = FStar.Ghost
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module P = DNS.Migration.PulseStream
module I = DNS.Migration.PulseIngress
module M = DNS.Migration.PulseMultiplexer
module T = DNS.QUIC.TableModel
module W = DNS.Migration.PulseWorkerReady
module Q = DNS.Migration.PulseWorkerQuestion
module D = DNS.Worker.ReadyModel
module F = DNS.Migration.PulseResponse
module E = DNS.Migration.PulseSend

(* Pulse erases the table snapshot and all byte sequences. The caller supplies only the event fields at runtime. *)
noextract noeq
type table_view = {
  conn:M.connection_context;
  slots:S.seq M.slot;
  pool:S.seq M.slot;
  state:M.snapshot;
}

noeq
type shell_event =
  | AuthenticatedStreamData :
      ptr:M.slot -> fragment:I.authenticated_stream_fragment ->
      ctx:G.erased P.stream_context -> before:G.erased (S.seq U8.t) ->
      input:G.erased (S.seq U8.t) -> shell_event
  | ProcessingReady :
      cp:R.ref M.connection_context -> response:A.array U8.t -> capacity:U32.t -> id:U64.t ->
      table:G.erased table_view -> index:G.erased nat -> request:G.erased (S.seq U8.t) ->
      before:G.erased (S.seq U8.t) -> shell_event
  | ResponseSendFinished :
      cp:R.ref M.connection_context -> descriptor:F.descriptor -> outcome:E.outcome ->
      table:G.erased table_view -> bytes:G.erased (S.seq U8.t) -> shell_event

[@@pulse_unfold]
let owned (cp:R.ref M.connection_context) (v:table_view) : slprop =
  R.pts_to cp v.conn ** A.pts_to v.conn.M.cc_active v.slots ** M.contexts v.pool v.state

let event_live (event:shell_event) : slprop =
  match event with
  | AuthenticatedStreamData ptr fragment ctx before input ->
    R.pts_to ptr ctx ** A.pts_to ctx.P.sc_buf before ** A.pts_to fragment.I.msif_data input **
    pure (ctx.P.sc_id == fragment.I.msif_stream_id /\ 65535 <= S.length before /\
      U32.v fragment.I.msif_len <= S.length input)
  | ProcessingReady cp response capacity id v i request before ->
    owned cp v ** W.selected v.conn v.slots v.state i request ** A.pts_to response before **
    pure (M.table_ok v.conn v.slots v.pool /\ W.first v.conn v.slots v.state id i /\
      (i < U32.v v.conn.M.cc_num ==> 65535 <= S.length request) /\ U32.v capacity <= S.length before)
  | ResponseSendFinished cp d _ v bytes ->
    owned cp v ** A.pts_to d.F.data bytes **
    pure (M.table_ok v.conn v.slots v.pool /\ U32.v d.F.length <= S.length bytes)

noextract
let ready_result (v:table_view) (i:nat) (before request after:S.seq U8.t) (capacity len:U32.t) : prop =
  let phase = if i < U32.v v.conn.M.cc_num && i < S.length v.slots then
      Some (v.state (S.index v.slots i)).P.sc_phase
    else None in
  D.result D.Formerr phase before request after capacity len

let event_result (event:shell_event) : slprop =
  match event with
  | AuthenticatedStreamData ptr fragment ctx before input ->
    exists* phase after.
      R.pts_to ptr ({ctx with P.sc_phase = phase}) ** A.pts_to ctx.P.sc_buf after **
      A.pts_to fragment.I.msif_data input **
      pure (I.fragment_result ctx.P.sc_phase fragment.I.msif_len fragment.I.msif_fin before input after phase)
  | ProcessingReady cp response capacity id v i request before ->
    exists* after.
      owned cp v ** W.selected v.conn v.slots v.state i request ** A.pts_to response after **
      pure (exists (len:U32.t). ready_result v i before request after capacity len)
  | ResponseSendFinished cp d _ v bytes ->
    exists* (count:U32.t) (order:S.seq M.slot).
      R.pts_to cp ({v.conn with M.cc_num = count}) ** A.pts_to v.conn.M.cc_active order **
      M.contexts v.pool v.state ** A.pts_to d.F.data bytes **
      pure (M.table_ok ({v.conn with M.cc_num = count}) order v.pool /\
        T.close_result v.slots (U32.v v.conn.M.cc_num)
          (fun p -> (v.state p).P.sc_id == d.F.stream_id) order (U32.v count))

(* The dispatcher handles one event under exclusive ownership. A pending send requires the notification path in PulseSend. *)
fn dispatch_shell_event (#relation:Q.validator_relation) (check:Q.validator relation)
  (#parsed:W.parser_relation) (parse:W.parser parsed) (event:shell_event)
requires event_live event
ensures event_result event
{
  match event {
    AuthenticatedStreamData ptr fragment ctx before input -> {
      unfold event_live;
      let phase = I.handle_authenticated_stream_fragment ptr fragment;
      fold event_result event;
    }
    ProcessingReady cp response capacity id v i request before -> {
      unfold event_live;
      let len = W.dispatch #relation check #parsed parse 1uy cp id response capacity
        #v.conn #v.slots #v.pool #v.state #i #request #before;
      with after. assert A.pts_to response after;
      assert (pure (ready_result v i before request after capacity len));
      fold event_result event;
    }
    ResponseSendFinished cp d outcome v bytes -> {
      unfold event_live;
      let _ = M.dispatch_close cp d.F.stream_id;
      fold event_result event;
    }
  }
}
