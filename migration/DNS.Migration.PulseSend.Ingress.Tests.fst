module DNS.Migration.PulseSend.Ingress.Tests
#lang-pulse
#set-options "--z3rlimit 100"

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module P = DNS.Migration.PulseStream
module M = DNS.Migration.PulseMultiplexer
module T = DNS.Migration.PulseMultiplexer.Tests
module F = DNS.QUIC.StreamModel
module I = DNS.Migration.PulseIngress
module E = DNS.Migration.PulseSend

[@@expect_failure [228]]
fn cannot_bypass_guard (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (fragment:I.authenticated_stream_fragment)
  (d:E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #source #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to fragment.I.msif_data source
requires pure (E.ingress_target c slots state target fragment.I.msif_stream_id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\
  U32.v fragment.I.msif_len <= S.length source)
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after ** A.pts_to fragment.I.msif_data source
{
  rewrite A.pts_to message before as A.pts_to ((G.reveal state) target).P.sc_buf before;
  let _ = I.handle_authenticated_stream_fragment target fragment
    #(G.hide ((G.reveal state) target)) #before #source;
  ()
}

[@@expect_failure [19]]
fn cannot_accept_reserved_id (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (fragment:I.authenticated_stream_fragment)
  (d:E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #source #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to fragment.I.msif_data source
requires pure (E.ingress_target c slots state target fragment.I.msif_stream_id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\
  U32.v fragment.I.msif_len <= S.length source)

requires pure (fragment.I.msif_stream_id == d.E.stream_id)
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after ** A.pts_to fragment.I.msif_data source
{
  let result = E.ingress_while_pending slot cp target message fragment;
  assert (pure (Some? result));
  ()
}

[@@expect_failure [228]]
fn cannot_write_response_after_ingress (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (fragment:I.authenticated_stream_fragment)
  (d:E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #source #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to fragment.I.msif_data source
requires pure (E.ingress_target c slots state target fragment.I.msif_stream_id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\
  U32.v fragment.I.msif_len <= S.length source)

requires pure (S.length response_bytes > 0)
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after ** A.pts_to fragment.I.msif_data source
{
  let _ = E.ingress_while_pending slot cp target message fragment;
  d.E.data.(0sz) <- 0uy;
}

[@@expect_failure [19]]
fn cannot_use_wrong_context (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (fragment:I.authenticated_stream_fragment)
  (d:E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #source #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to fragment.I.msif_data source
requires pure (E.ingress_target c slots state target fragment.I.msif_stream_id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\
  U32.v fragment.I.msif_len <= S.length source)

  requires pure (fragment.I.msif_stream_id <> d.E.stream_id)
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after ** A.pts_to fragment.I.msif_data source
{
  let _ = E.ingress_while_pending slot cp d.E.context message fragment;
  ()
}

[@@expect_failure [228]]
fn cannot_use_pending_response_as_input (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (id:U64.t)
  (d:E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before
requires pure (E.ingress_target c slots state target id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\ S.length response_bytes > 0)
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after
{
  let fragment = {I.msif_stream_id = id; I.msif_data = d.E.data; I.msif_len = 1ul; I.msif_fin = false};
  let _ = E.ingress_while_pending slot cp target message fragment;
  ()
}

[@@expect_failure [228]]
fn cannot_alias_message_and_input (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (id:U64.t)
  (d:E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before
requires pure (E.ingress_target c slots state target id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before)
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after
{
  let fragment = {I.msif_stream_id = id; I.msif_data = message; I.msif_len = 1ul; I.msif_fin = false};
  let _ = E.ingress_while_pending slot cp target message fragment;
  ()
}

[@@expect_failure [19]]
fn cannot_exceed_fragment_capacity (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (fragment:I.authenticated_stream_fragment)
  (d:E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #source #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to fragment.I.msif_data source
requires pure (E.ingress_target c slots state target fragment.I.msif_stream_id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\
  U32.v fragment.I.msif_len <= S.length source)

requires pure (S.length source == 0)
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after ** A.pts_to fragment.I.msif_data source
{
  let oversized = {fragment with I.msif_len = 1ul};
  rewrite A.pts_to fragment.I.msif_data source as A.pts_to oversized.I.msif_data source;
  let _ = E.ingress_while_pending slot cp target message oversized;
  rewrite A.pts_to oversized.I.msif_data source as A.pts_to fragment.I.msif_data source;
  ()
}

fn deliver (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message input:A.array U8.t) (id:U64.t) (len:U32.t) (fin:bool)
  (#d:G.erased E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #source #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to input source
requires pure (E.ingress_target c slots state target id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\ U32.v len <= S.length source)
returns result:option F.stream_phase
ensures exists* (next:M.snapshot) (after:S.seq U8.t).
  E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool next **
  A.pts_to message after ** A.pts_to input source **
  pure (E.guarded_ingress_result d target
    {I.msif_stream_id = id; I.msif_data = input; I.msif_len = len; I.msif_fin = fin}
    state next before source after result /\
    (next target).P.sc_id == ((G.reveal state) target).P.sc_id /\
    (next target).P.sc_buf == message)
{
  let fragment = {I.msif_stream_id = id; I.msif_data = input; I.msif_len = len; I.msif_fin = fin};
  rewrite A.pts_to input source as A.pts_to fragment.I.msif_data source;
  let result = E.ingress_while_pending slot cp target message fragment;
  rewrite A.pts_to fragment.I.msif_data source as A.pts_to input source;
  result
}

fn fragmented_ingress_and_completion (combined:bool) (outcome:E.outcome)
requires emp
ensures emp
{
  let mut ma = [| 0xa5uy; 65535sz |];
  let mut mb = [| 0xffuy; 65535sz |];
  let mut high = [| 0uy; 1sz |];
  let mut rest = [| 0uy; 13sz |];
  rest.(0sz) <- 12uy;
  rest.(12sz) <- 0x79uy;
  let mut empty = [| 0uy; 0sz |];
  let mut a = {P.sc_id = 4uL; P.sc_phase = F.Processing 12ul; P.sc_buf = ma};
  let mut b = {P.sc_id = 8uL; P.sc_phase = F.ReadingLength; P.sc_buf = mb};
  T.distinct_from_ids a b;
  let mut table = [| a; 2sz |];
  table.(1sz) <- b;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 2ul; M.cc_capacity = 2ul};
  let slot = E.create_slot 0uL;
  let mut response = [| 0x17uy; 64sz |];
  let started = E.begin_send slot conn response 14ul 4uL true;
  assert (pure (Some? started));
  match started {
    None -> { unreachable(); }
    Some d -> {
      let blocked = deliver slot conn a ma high 4uL 1ul false;
      assert (pure (blocked == None));
      let first = deliver slot conn b mb high 8uL 1ul false;
      assert (pure (first == Some (F.ReadingLengthHigh 0uy)));
      let body = deliver slot conn b mb rest 8uL 13ul combined;
      assert (pure (body == Some (if combined then F.Processing 12ul else F.AwaitingFin 12ul)));
      let ready = deliver slot conn b mb empty 8uL 0ul true;
      let duplicate = deliver slot conn b mb empty 8uL 0ul true;
      assert (pure (ready == Some (F.Processing 12ul) /\ duplicate == ready));
      let view = E.inspect_pending slot conn;
      assert (pure (view == d));
      let stale = E.finish_send slot conn {E.notified_id = 4uL; E.notified_generation = 0uL} outcome;
      assert (pure (not stale));
      if (stale) { unreachable(); } else {
        let completed = E.finish_send slot conn (E.notification_for d) outcome;
        assert (pure completed);
        if (completed) {
          with bytes. assert A.pts_to d.E.data bytes;
          rewrite A.pts_to d.E.data bytes as A.pts_to response bytes;
          let first_response = response.(0sz);
          let tail_response = response.(63sz);
          assert (pure (first_response == 0x17uy /\ tail_response == 0x17uy));
          E.destroy_slot slot;
          with state. assert M.contexts (T.pair a b) state;
          T.release_pair a b #state;
          with va_before vb_before. assert R.pts_to a va_before ** R.pts_to b vb_before;
          rewrite R.pts_to a va_before as
            R.pts_to a ({P.sc_id = 4uL; P.sc_phase = F.Processing 12ul; P.sc_buf = ma});
          rewrite R.pts_to b vb_before as
            R.pts_to b ({P.sc_id = 8uL; P.sc_phase = F.Processing 12ul; P.sc_buf = mb});
          let va = !a;
          let vb = !b;
          let remaining = table.(0sz);
          let count = !conn;
          let reserved_byte = ma.(65534sz);
          let id = mb.(0sz);
          let last = mb.(11sz);
          let tail = mb.(12sz);
          let far_tail = mb.(65534sz);
          let source = rest.(12sz);
          assert (pure (remaining == b /\ count.M.cc_num == 1ul /\
            va.P.sc_id == 4uL /\ va.P.sc_phase == F.Processing 12ul /\ va.P.sc_buf == ma /\
            vb.P.sc_id == 8uL /\ vb.P.sc_phase == F.Processing 12ul /\ vb.P.sc_buf == mb /\
            reserved_byte == 0xa5uy /\ id == 0uy /\ last == 0x79uy /\
            tail == 0xffuy /\ far_tail == 0xffuy /\ source == 0x79uy));
          ()
        } else { unreachable(); }
      }
    }
  }
}

fn compact_reopen_and_reject (outcome:E.outcome)
requires emp
ensures emp
{
  let mut ma = [| 0xa5uy; 65535sz |];
  let mut mb = [| 0xffuy; 65535sz |];
  let mut input = [| 0x79uy; 13sz |];
  input.(0sz) <- 0uy;
  input.(1sz) <- 11uy;
  let mut a = {P.sc_id = 4uL; P.sc_phase = F.Processing 12ul; P.sc_buf = ma};
  let mut b = {P.sc_id = 8uL; P.sc_phase = F.ReadingLength; P.sc_buf = mb};
  T.distinct_from_ids a b;
  let mut table = [| b; 2sz |];
  table.(1sz) <- a;
  T.own_pair a b;
  let mut conn = {M.cc_active = table; M.cc_num = 2ul; M.cc_capacity = 2ul};
  let slot = E.create_slot 0uL;
  let mut response = [| 0x17uy; 64sz |];
  let started = E.begin_send slot conn response 14ul 4uL true;
  assert (pure (Some? started));
  match started {
    None -> { unreachable(); }
    Some d -> {
      let closed = E.close_other slot conn 8uL;
      assert (pure closed);
      let moved = E.find_while_pending slot conn 4uL;
      assert (pure (moved == 0ul));
      let opened = E.allocate_while_pending slot conn 12uL;
      assert (pure (opened == 1ul));
      let rejected = deliver slot conn b mb input 12uL 13ul true;
      assert (pure (rejected == Some F.Done));
      let blocked = deliver slot conn a ma input 4uL 13ul true;
      assert (pure (blocked == None));
      let view = E.inspect_pending slot conn;
      assert (pure (view == d));
      let completed = E.finish_send slot conn (E.notification_for d) outcome;
      assert (pure completed);
      if (completed) {
        with bytes. assert A.pts_to d.E.data bytes;
        rewrite A.pts_to d.E.data bytes as A.pts_to response bytes;
        let tail_response = response.(63sz);
        assert (pure (tail_response == 0x17uy));
        E.destroy_slot slot;
        with state. assert M.contexts (T.pair a b) state;
        T.release_pair a b #state;
        with va vb. assert R.pts_to a va ** R.pts_to b vb;
        rewrite R.pts_to a va as
          R.pts_to a ({P.sc_id = 4uL; P.sc_phase = F.Processing 12ul; P.sc_buf = ma});
        rewrite R.pts_to b vb as
          R.pts_to b ({P.sc_id = 12uL; P.sc_phase = F.Done; P.sc_buf = mb});
        let remaining = table.(0sz);
        let current = !conn;
        let reserved = ma.(0sz);
        let copied = mb.(10sz);
        let tail = mb.(11sz);
        let source = input.(12sz);
        assert (pure (remaining == b /\ current.M.cc_num == 1ul /\ reserved == 0xa5uy /\
          copied == 0x79uy /\ tail == 0xffuy /\ source == 0x79uy));
        ()
      } else { unreachable(); }
    }
  }
}

fn duplicate_reserved_id_rejects (slot:E.send_slot) (cp:R.ref M.connection_context)
  (target:M.slot) (message:A.array U8.t) (fragment:I.authenticated_stream_fragment)
  (#d:G.erased E.descriptor) (#saved:G.erased P.stream_context)
  (#c:G.erased M.connection_context) (#slots #pool:G.erased (S.seq M.slot))
  (#state:G.erased M.snapshot) (#before #source #response_bytes:G.erased (S.seq U8.t))
requires E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to fragment.I.msif_data source
requires pure (E.ingress_target c slots state target fragment.I.msif_stream_id /\
  target =!= d.E.context /\ fragment.I.msif_stream_id == d.E.stream_id /\
  ((G.reveal state) target).P.sc_buf == message /\ 65535 <= S.length before /\
  U32.v fragment.I.msif_len <= S.length source)
ensures E.pending slot d response_bytes ** E.reserved_connection slot cp d saved c slots pool state **
  A.pts_to message before ** A.pts_to fragment.I.msif_data source
{
  let result = E.ingress_while_pending slot cp target message fragment;
  assert (pure (result == None));
}

fn all_outcomes ()
requires emp
ensures emp
{
  fragmented_ingress_and_completion true E.SendCompleted;
  fragmented_ingress_and_completion false E.SendCompleted;
  fragmented_ingress_and_completion true E.SendDropped;
  fragmented_ingress_and_completion false E.SendDropped;
  compact_reopen_and_reject E.SendCompleted;
  compact_reopen_and_reject E.SendDropped;
}
