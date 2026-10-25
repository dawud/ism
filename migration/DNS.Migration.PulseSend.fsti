module DNS.Migration.PulseSend
#lang-pulse

open Pulse.Lib.Pervasives
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module B = Pulse.Lib.Box
module S = FStar.Seq
module SP = FStar.Seq.Properties
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module M = DNS.Migration.PulseMultiplexer
module P = DNS.Migration.PulseStream
module I = DNS.Migration.PulseIngress

noeq
type descriptor = {
  stream_id: U64.t;
  data: A.array U8.t;
  length: U32.t;
  fin: bool;
  context: M.slot;
  generation: U64.t;
}

noeq
type reservation = { send:descriptor; index:U32.t }
noeq
type send_state = { issued:U64.t; active:option reservation }
type send_slot = B.box send_state
type outcome = | SendCompleted | SendDropped

type notification = { notified_id:U64.t; notified_generation:U64.t }
let notification_for (d:descriptor) : notification =
  {notified_id = d.stream_id; notified_generation = d.generation}
let matches (n:notification) (d:descriptor) : bool =
  U64.eq n.notified_id d.stream_id && U64.eq n.notified_generation d.generation
let exhausted (issued:U64.t) : bool = U64.eq issued 18446744073709551615uL

(* Generations are scoped to one live slot. The caller must route callbacks to
   their original slot, and retire that callback namespace before destroying it.
   Identity is not authentication or evidence that transport released storage. *)
val idle ([@@@mkey] slot:send_slot) (issued:U64.t) : slprop

(* A fresh slot may reserve an unused prefix, including for exhaustion tests.
   This is not persistent identity. No operation resets a live slot's floor. *)
fn create_slot (floor:U64.t)
requires emp
returns slot:send_slot
ensures idle slot floor

fn destroy_slot (slot:send_slot) (#issued:G.erased U64.t)
requires idle slot issued
ensures emp

fn reject_idle_notification (slot:send_slot) (n:notification) (outcome:outcome)
  (#issued:G.erased U64.t)
requires idle slot issued
returns accepted:bool
ensures idle slot issued ** pure (not accepted)

let older_notification_rejected (n:notification) (d:descriptor)
  : Lemma (requires (U64.v n.notified_generation < U64.v d.generation))
          (ensures (not (matches n d))) = ()

[@@pulse_unfold]
let connection_owned (cp:R.ref M.connection_context) (c:M.connection_context)
  (slots pool:S.seq M.slot) (state:M.snapshot) : slprop =
  R.pts_to cp c ** A.pts_to c.M.cc_active slots ** M.contexts pool state

[@@pulse_unfold]
let idle_resources (slot:send_slot) (cp:R.ref M.connection_context)
  (response:A.array U8.t) (bytes:S.seq U8.t) (c:M.connection_context)
  (slots pool:S.seq M.slot) (state:M.snapshot) (issued:U64.t) : slprop =
  idle slot issued ** A.pts_to response bytes ** connection_owned cp c slots pool state

(* Both predicates have checked implementations, not assumed ownership axioms.
   pending owns only the response storage. The independent guarded connection
   permits serialized table operations while preserving the reserved context.
   Neither predicate exposes writable buffer/context/control resources. *)
val pending ([@@@mkey] slot:send_slot) (d:descriptor) (bytes:S.seq U8.t) : slprop

val reserved_connection ([@@@mkey] slot:send_slot) (cp:R.ref M.connection_context)
  (d:descriptor) (saved:P.stream_context) (c:M.connection_context)
  (slots pool:S.seq M.slot) (state:M.snapshot) : slprop

let lookup_result (c:M.connection_context) (slots:S.seq M.slot)
  (state:M.snapshot) (id:U64.t) (result:U32.t) : prop =
  U32.v c.M.cc_num <= S.length slots /\ U32.v result <= U32.v c.M.cc_num /\
  (forall (j:nat). j < U32.v result ==> (state (S.index slots j)).P.sc_id <> id) /\
  (U32.v result < U32.v c.M.cc_num ==> (state (S.index slots (U32.v result))).P.sc_id == id)

let allocation_result (c:M.connection_context) (slots pool:S.seq M.slot)
  (state:M.snapshot) (id:U64.t) (result count:U32.t) (next:M.snapshot) : prop =
  M.table_ok c slots pool /\ M.table_ok ({c with M.cc_num = count}) slots pool /\
  (result == c.M.cc_capacity <==> c.M.cc_num == c.M.cc_capacity \/
    (exists (j:nat). j < U32.v c.M.cc_num /\ (state (S.index slots j)).P.sc_id == id)) /\
  (if result == c.M.cc_capacity then count == c.M.cc_num /\ next == state else
    result == c.M.cc_num /\ U32.v result < U32.v c.M.cc_capacity /\
    count == U32.add c.M.cc_num 1ul /\
    (let p = S.index slots (U32.v result) in
     next == M.updated state p {state p with P.sc_id = id; P.sc_phase = DNS.QUIC.StreamModel.ReadingLength})) /\
  (forall (j:nat). j < U32.v c.M.cc_num ==> next (S.index slots j) == state (S.index slots j))

let other_close_result (d:descriptor) (c:M.connection_context)
  (slots pool:S.seq M.slot) (state:M.snapshot) (id:U64.t)
  (closed:bool) (count:U32.t) (order:S.seq M.slot) : prop =
  M.table_ok c slots pool /\ M.table_ok ({c with M.cc_num = count}) order pool /\
  (if closed then
    id <> d.stream_id /\ U32.v c.M.cc_num > 0 /\ count == U32.sub c.M.cc_num 1ul /\
    (exists (removed:nat). removed < U32.v c.M.cc_num /\
      (state (S.index slots removed)).P.sc_id == id /\
      (forall (j:nat). j < removed ==> (state (S.index slots j)).P.sc_id <> id) /\
      order == SP.swap slots removed (U32.v c.M.cc_num - 1))
   else count == c.M.cc_num /\ order == slots /\
     (id == d.stream_id \/ (forall (j:nat). j < U32.v c.M.cc_num ==>
       (state (S.index slots j)).P.sc_id <> id)))

(* Completion removes the reserved context, not whichever duplicate ID happens
   to appear first after intervening compaction. All current context values are
   preserved, including changes to other contexts made while the send waited. *)
let close_result (d:descriptor) (c:M.connection_context) (slots pool:S.seq M.slot)
  (state:M.snapshot) (count:U32.t) (order:S.seq M.slot) : prop =
  M.table_ok c slots pool /\ M.table_ok ({c with M.cc_num = count}) order pool /\
  U32.v c.M.cc_num > 0 /\ count == U32.sub c.M.cc_num 1ul /\
  (exists (removed:nat). removed < U32.v c.M.cc_num /\
    S.index slots removed == d.context /\ (state d.context).P.sc_id == d.stream_id /\
    order == SP.swap slots removed (U32.v c.M.cc_num - 1)) /\
  (forall (j:nat). j < U32.v count ==> S.index order j =!= d.context)

fn begin_send (slot:send_slot) (cp:R.ref M.connection_context)
  (response:A.array U8.t) (length:U32.t) (id:U64.t) (fin:bool)
  (#bytes:G.erased (S.seq U8.t)) (#c:G.erased M.connection_context)
  (#slots #pool:G.erased (S.seq M.slot)) (#state:G.erased M.snapshot)
  (#issued:G.erased U64.t)
requires idle_resources slot cp response bytes c slots pool state issued
requires pure (M.table_ok c slots pool /\ U32.v length <= S.length bytes)
returns result:option descriptor
ensures (match result with
  | None -> idle_resources slot cp response bytes c slots pool state issued
  | Some d -> pending slot d bytes **
      reserved_connection slot cp d ((G.reveal state) d.context) c slots pool state ** pure (
      d.stream_id == id /\ d.data == response /\ d.length == length /\ d.fin == fin /\
      U64.v d.generation == U64.v issued + 1 /\
      (exists (j:nat). j < U32.v c.M.cc_num /\ j < S.length slots /\
        S.index slots j == d.context /\
        ((G.reveal state) d.context).P.sc_id == id /\
        (forall (k:nat). k < j ==> ((G.reveal state) (S.index slots k)).P.sc_id <> id))))
ensures pure (None? result <==> exhausted issued \/
  (forall (j:nat). j < U32.v c.M.cc_num /\ j < S.length slots ==>
    ((G.reveal state) (S.index slots j)).P.sc_id <> id))

fn inspect_pending (slot:send_slot) (cp:R.ref M.connection_context)
  (#d:G.erased descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot)
requires reserved_connection slot cp d saved c slots pool state
returns result:descriptor
ensures reserved_connection slot cp d saved c slots pool state ** pure (result == d)

fn find_while_pending (slot:send_slot) (cp:R.ref M.connection_context) (id:U64.t)
  (#d:G.erased descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot)
requires reserved_connection slot cp d saved c slots pool state
returns result:U32.t
ensures reserved_connection slot cp d saved c slots pool state **
  pure (lookup_result c slots state id result)

fn allocate_while_pending (slot:send_slot) (cp:R.ref M.connection_context) (id:U64.t)
  (#d:G.erased descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot)
requires reserved_connection slot cp d saved c slots pool state
returns result:U32.t
ensures exists* (count:U32.t) (next:M.snapshot).
  reserved_connection slot cp d saved ({c with M.cc_num = count}) slots pool next **
  pure (allocation_result c slots pool state id result count next)

fn close_other (slot:send_slot) (cp:R.ref M.connection_context) (id:U64.t)
  (#d:G.erased descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot)
requires reserved_connection slot cp d saved c slots pool state
returns closed:bool
ensures exists* (count:U32.t) (order:S.seq M.slot).
  reserved_connection slot cp d saved ({c with M.cc_num = count}) order pool state **
  pure (other_close_result d c slots pool state id closed count order)

noextract
let ingress_target (c:M.connection_context) (slots:S.seq M.slot) (state:M.snapshot)
  (target:M.slot) (id:U64.t) : prop =
  (state target).P.sc_id == id /\
  (exists (j:nat). j < U32.v c.M.cc_num /\ j < S.length slots /\ S.index slots j == target /\
    (forall (k:nat). k < j ==> (state (S.index slots k)).P.sc_id <> id))

noextract
let guarded_ingress_result (d:descriptor) (target:M.slot) (fragment:I.authenticated_stream_fragment)
  (state next:M.snapshot) (before input after:S.seq U8.t)
  (result:option DNS.QUIC.StreamModel.stream_phase) : prop =
  next d.context == state d.context /\
  (forall p. p =!= target ==> next p == state p) /\
  (if fragment.I.msif_stream_id == d.stream_id then
    result == None /\ next == state /\ after == before
   else exists phase. result == Some phase /\
     next == M.updated state target {state target with P.sc_phase = phase} /\
     I.fragment_result (state target).P.sc_phase fragment.I.msif_len fragment.I.msif_fin before input after phase)

(* The caller supplies the first active context for the fragment ID.
   The guard rejects the reserved ID without mutation, including duplicate IDs.
   Protocol rejection can still copy the prefix specified by the ingress model.
   The pending response stays sealed throughout the call. *)
noextract
fn ingress_while_pending (slot:send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (fragment:I.authenticated_stream_fragment)
  (#d:G.erased descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #input #response_bytes:G.erased (S.seq U8.t))
requires pending slot d response_bytes ** reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to fragment.I.msif_data input
requires pure (ingress_target c slots state target fragment.I.msif_stream_id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\
  U32.v fragment.I.msif_len <= S.length input)
returns result:option DNS.QUIC.StreamModel.stream_phase
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  pending slot d response_bytes ** reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after ** A.pts_to fragment.I.msif_data input **
  pure (guarded_ingress_result d target fragment state next before input after result)

(* Both ID and generation must match. Rejected notifications preserve every
   resource. Truthful completion/drop after release remains a caller obligation. *)
fn finish_send (slot:send_slot) (cp:R.ref M.connection_context)
  (n:notification) (outcome:outcome)
  (#d:G.erased descriptor) (#bytes:G.erased (S.seq U8.t))
  (#saved:G.erased P.stream_context) (#c:G.erased M.connection_context)
  (#slots #pool:G.erased (S.seq M.slot)) (#state:G.erased M.snapshot)
requires pending slot d bytes ** reserved_connection slot cp d saved c slots pool state
returns accepted:bool
ensures pure (accepted <==> matches n d)
ensures (if accepted then
  exists* (count:U32.t) (order:S.seq M.slot).
    idle slot d.generation ** A.pts_to d.data bytes **
    connection_owned cp ({c with M.cc_num = count}) order pool state **
    pure (close_result d c slots pool state count order /\ (G.reveal state) d.context == saved)
  else pending slot d bytes ** reserved_connection slot cp d saved c slots pool state)
