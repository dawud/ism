module DNS.Migration.PulseIngress.Tests
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module M = DNS.QUIC.StreamModel
module P = DNS.Migration.PulseStream
module I = DNS.Migration.PulseIngress

fn deliver (ctx_ptr:R.ref P.stream_context) (id:U64.t)
  (data:A.array U8.t) (len:U32.t) (fin:bool)
  (#ctx:G.erased P.stream_context) (#before #input:G.erased (S.seq U8.t))
requires R.pts_to ctx_ptr ctx ** A.pts_to ctx.P.sc_buf before ** A.pts_to data input
requires pure (ctx.P.sc_id == id /\ 65535 <= S.length before /\ U32.v len <= S.length input)
returns phase:M.stream_phase
ensures exists* after.
  R.pts_to ctx_ptr ({ctx with P.sc_phase = phase}) ** A.pts_to ctx.P.sc_buf after ** A.pts_to data input **
  pure (I.fragment_result ctx.P.sc_phase len fin before input after phase)
{
  let fragment = { I.msif_stream_id = id; I.msif_data = data; I.msif_len = len; I.msif_fin = fin };
  rewrite A.pts_to data input as A.pts_to fragment.I.msif_data input;
  let code = I.dispatch_authenticated_stream_fragment ctx_ptr fragment;
  rewrite A.pts_to fragment.I.msif_data input as A.pts_to data input;
  let state = !ctx_ptr;
  assert (pure (code == M.shell_phase_code state.P.sc_phase));
  state.P.sc_phase
}

fn dispatch_empty_fin (ctx_ptr:R.ref P.stream_context) (id:U64.t)
  (data:A.array U8.t)
  (#ctx:G.erased P.stream_context) (#before #input:G.erased (S.seq U8.t))
requires R.pts_to ctx_ptr ctx ** A.pts_to ctx.P.sc_buf before ** A.pts_to data input
requires pure (ctx.P.sc_id == id /\ 65535 <= S.length before)
returns code:U8.t
ensures exists* final_state after.
  R.pts_to ctx_ptr final_state ** A.pts_to ctx.P.sc_buf after ** A.pts_to data input **
  pure (2 <= S.length before /\ final_state.P.sc_id == id /\ final_state.P.sc_buf == ctx.P.sc_buf /\
    code == M.shell_phase_code (M.finish_doq_phase ctx.P.sc_phase (S.index before 0) (S.index before 1)) /\
    S.length after == S.length before /\
    (forall (i:nat). i < S.length after ==> S.index after i == S.index before i))
{
  let state = !ctx_ptr;
  M.lemma_shell_fin_matches_separate state.P.sc_phase (S.index before 0) (S.index before 1);
  M.lemma_empty_fragment_copies_nothing state.P.sc_phase;
  if (I.reject_empty_fin state.P.sc_phase) {
    I.shell_phase_code M.Done
  } else {
    let phase = deliver ctx_ptr id data 0ul true;
    I.shell_phase_code phase
  }
}

fn split_prefix_and_combined_fin ()
requires emp
ensures emp
{
  let mut message = [| 0xffuy; 65535sz |];
  let mut high = [| 0uy; 1sz |];
  let mut rest = [| 0uy; 13sz |];
  rest.(0sz) <- 12uy;
  rest.(12sz) <- 0xa5uy;
  let mut unrelated = 42ul;
  let mut context = { P.sc_id = 7uL; P.sc_phase = M.ReadingLength; P.sc_buf = message };
  let p0 = deliver context 7uL high 1ul false;
  assert (pure (p0 == M.ReadingLengthHigh 0uy));
  let p1 = deliver context 7uL rest 13ul true;
  assert (pure (p1 == M.Processing 12ul));
  let hi = message.(0sz);
  let lo = message.(1sz);
  assert (pure (hi == 0uy /\ lo == 0uy));
  let last = message.(11sz);
  let tail = message.(12sz);
  assert (pure (last == 0xa5uy /\ tail == 0xffuy));
  let source = rest.(12sz);
  let other = !unrelated;
  let state = !context;
  assert (pure (source == 0xa5uy /\ other == 42ul /\
    state.P.sc_id == 7uL /\ state.P.sc_buf == message));
  ()
}

fn complete_message_then_empty_fin ()
requires emp
ensures emp
{
  let mut message = [| 0xffuy; 65535sz |];
  let mut input = [| 0uy; 14sz |];
  input.(1sz) <- 12uy;
  let mut empty = [| 0uy; 0sz |];
  let mut context = { P.sc_id = 4uL; P.sc_phase = M.ReadingLength; P.sc_buf = message };
  let waiting = deliver context 4uL input 14ul false;
  assert (pure (waiting == M.AwaitingFin 12ul));
  let ready = deliver context 4uL empty 0ul true;
  let again = deliver context 4uL empty 0ul true;
  let last = message.(11sz);
  let tail = message.(12sz);
  let source = input.(1sz);
  assert (pure (ready == M.Processing 12ul /\ again == M.Processing 12ul /\
    last == 0uy /\ tail == 0xffuy /\ source == 12uy));
  ()
}

fn copied_nonzero_dns_id_rejects_fin ()
requires emp
ensures emp
{
  let mut message = [| 0uy; 65535sz |];
  let mut input = [| 0uy; 14sz |];
  input.(1sz) <- 12uy;
  input.(3sz) <- 1uy;
  let mut context = { P.sc_id = 4uL; P.sc_phase = M.ReadingLength; P.sc_buf = message };
  let phase = deliver context 4uL input 14ul true;
  let id = message.(1sz);
  let tail = message.(12sz);
  let source = input.(3sz);
  assert (pure (phase == M.Done /\ id == 1uy /\ tail == 0uy /\ source == 1uy));
  ()
}

fn premature_fin_and_empty_fragment ()
requires emp
ensures emp
{
  let mut message = [| 0uy; 65535sz |];
  let mut empty = [| 0uy; 0sz |];
  let mut prefix = [| 0uy; 1sz |];
  let mut context = { P.sc_id = 4uL; P.sc_phase = M.ReadingLength; P.sc_buf = message };
  let unchanged = deliver context 4uL empty 0ul false;
  assert (pure (unchanged == M.ReadingLength));
  let rejected = deliver context 4uL empty 0ul true;
  assert (pure (rejected == M.Done));
  context := { P.sc_id = 4uL; P.sc_phase = M.ReadingLength; P.sc_buf = message };
  let partial = deliver context 4uL prefix 1ul true;
  assert (pure (partial == M.Done));
  context := { P.sc_id = 4uL; P.sc_phase = M.ReadingMessage 12ul 11ul; P.sc_buf = message };
  let short_body = deliver context 4uL empty 0ul true;
  assert (pure (short_body == M.Done));
  ()
}

fn malformed_length_preserves_bounded_copy (fin:bool)
requires emp
ensures emp
{
  let mut message = [| 0xffuy; 65535sz |];
  let mut input = [| 0xa5uy; 13sz |];
  input.(0sz) <- 0uy;
  input.(1sz) <- 11uy;
  let mut context = { P.sc_id = 4uL; P.sc_phase = M.ReadingLength; P.sc_buf = message };
  let phase = deliver context 4uL input 13ul fin;
  let first = message.(0sz);
  let last = message.(10sz);
  let tail = message.(11sz);
  let source = input.(12sz);
  assert (pure (phase == M.Done /\ first == 0xa5uy /\ last == 0xa5uy /\
    tail == 0xffuy /\ source == 0xa5uy));
  ()
}

fn excess_body_and_terminal_states (fin:bool)
requires emp
ensures emp
{
  let mut message = [| 0uy; 65535sz |];
  let mut input = [| 0xa5uy; 8sz |];
  let mut context = { P.sc_id = 4uL; P.sc_phase = M.ReadingMessage 12ul 5ul; P.sc_buf = message };
  let excess = deliver context 4uL input 8ul fin;
  let before = message.(4sz);
  let first = message.(5sz);
  let last = message.(11sz);
  let tail = message.(12sz);
  assert (pure (excess == M.Done /\ before == 0uy /\ first == 0xa5uy /\ last == 0xa5uy /\ tail == 0uy));
  let closed = deliver context 4uL input 8ul fin;
  assert (pure (closed == M.Done));
  context := { P.sc_id = 4uL; P.sc_phase = M.Processing 12ul; P.sc_buf = message };
  let terminal = deliver context 4uL input 8ul fin;
  assert (pure (terminal == M.Done));
  let untouched = message.(4sz);
  assert (pure (untouched == 0uy));
  context := { P.sc_id = 4uL; P.sc_phase = M.ReadingMessage 12ul 13ul; P.sc_buf = message };
  let invalid = deliver context 4uL input 8ul fin;
  assert (pure (invalid == M.Done));
  ()
}

fn maximum_length_final_byte ()
requires emp
ensures emp
{
  let mut message = [| 0uy; 65535sz |];
  message.(65533sz) <- 0xffuy;
  let mut input = [| 0xa5uy; 1sz |];
  let mut context = { P.sc_id = 4uL; P.sc_phase = M.ReadingMessage 65535ul 65534ul; P.sc_buf = message };
  let phase = deliver context 4uL input 1ul true;
  let last = message.(65534sz);
  let untouched = message.(65533sz);
  assert (pure (phase == M.Processing 65535ul /\ last == 0xa5uy /\ untouched == 0xffuy));
  ()
}

[@@expect_failure [228]]
fn cannot_alias_input_and_message (ctx_ptr:R.ref P.stream_context)
  (#ctx:G.erased P.stream_context) (#bytes:G.erased (S.seq U8.t))
requires R.pts_to ctx_ptr ctx ** A.pts_to ctx.P.sc_buf bytes ** pure (65535 <= S.length bytes)
ensures exists* state after. R.pts_to ctx_ptr state ** A.pts_to ctx.P.sc_buf after
{
  let state = !ctx_ptr;
  let fragment = { I.msif_stream_id = state.P.sc_id; I.msif_data = state.P.sc_buf;
    I.msif_len = 1ul; I.msif_fin = false };
  let _ = I.handle_authenticated_stream_fragment ctx_ptr fragment;
  ()
}

[@@expect_failure [19]]
fn cannot_use_wrong_stream_id ()
requires emp
ensures emp
{
  let mut message = [| 0uy; 65535sz |];
  let mut input = [| 0uy; 1sz |];
  let mut context = { P.sc_id = 4uL; P.sc_phase = M.ReadingLength; P.sc_buf = message };
  let fragment = { I.msif_stream_id = 8uL; I.msif_data = input; I.msif_len = 1ul; I.msif_fin = false };
  with bytes. assert A.pts_to input bytes;
  rewrite A.pts_to input bytes as A.pts_to fragment.I.msif_data bytes;
  let _ = I.handle_authenticated_stream_fragment context fragment;
  ()
}

[@@expect_failure [19]]
fn cannot_exceed_input_capacity ()
requires emp
ensures emp
{
  let mut message = [| 0uy; 65535sz |];
  let mut input = [| 0uy; 0sz |];
  let mut context = { P.sc_id = 4uL; P.sc_phase = M.ReadingLength; P.sc_buf = message };
  let fragment = { I.msif_stream_id = 4uL; I.msif_data = input; I.msif_len = 1ul; I.msif_fin = false };
  with bytes. assert A.pts_to input bytes;
  rewrite A.pts_to input bytes as A.pts_to fragment.I.msif_data bytes;
  let _ = I.handle_authenticated_stream_fragment context fragment;
  ()
}
