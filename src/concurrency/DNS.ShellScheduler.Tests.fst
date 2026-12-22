module DNS.ShellScheduler.Tests

open FStar.HyperStack.ST
open LowStar.Buffer
open LowStar.Modifies
open DNS.QUIC.StreamMapping
open DNS.QUIC.Multiplexer
module I = DNS.QUIC.MsQuicIngress
module C = DNS.QUIC.MsQuicSendCompletion
module E = DNS.QUIC.MsQuicEgress
module D = DNS.ShellScheduler
module H = DNS.Worker.MinimalModel
module S = FStar.Seq
module U32 = FStar.UInt32

#set-options "--split_queries always --z3rlimit 30"

let no_space (conn:buffer connection_context) (response:buffer FStar.UInt8.t)
  (capacity:U32.t{U32.v capacity < 12}) (id:FStar.UInt64.t)
  : ST unit
    (requires (fun h -> D.ready_live h conn response capacity))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1)) =
  D.dispatch_shell_event () () () (D.ProcessingReady conn response capacity id)

let empty_table (conn:buffer connection_context) (response:buffer FStar.UInt8.t)
  (capacity:U32.t) (id:FStar.UInt64.t)
  : ST unit
    (requires (fun h -> D.ready_live h conn response capacity /\
      (S.index (as_seq h conn) 0).cc_num == 0ul))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1)) =
  D.dispatch_shell_event () () () (D.ProcessingReady conn response capacity id)

let first_is_done (conn:buffer connection_context) (response:buffer FStar.UInt8.t)
  (capacity:U32.t) (id:FStar.UInt64.t)
  : ST unit
    (requires (fun h -> D.ready_live h conn response capacity /\
      (let c = S.index (as_seq h conn) 0 in
       U32.v c.cc_num > 0 /\
       (let p = S.index (as_seq h c.cc_active) 0 in
        matches_id h id p /\ (S.index (as_seq h p) 0).sc_phase == Done))))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1)) =
  D.dispatch_shell_event () () () (D.ProcessingReady conn response capacity id)

let first_is_ready (conn:buffer connection_context) (response:buffer FStar.UInt8.t)
  (capacity:U32.t{U32.v capacity >= 12}) (id:FStar.UInt64.t)
  : ST unit
    (requires (fun h -> D.ready_live h conn response capacity /\
      (let c = S.index (as_seq h conn) 0 in
       U32.v c.cc_num > 0 /\
       (let p = S.index (as_seq h c.cc_active) 0 in
        matches_id h id p /\ (S.index (as_seq h p) 0).sc_phase == Processing 12ul))))
    (ensures (fun h0 _ h1 ->
      let c = S.index (as_seq h0 conn) 0 in
      let p = S.index (as_seq h0 c.cc_active) 0 in
      let input = (S.index (as_seq h0 p) 0).sc_buf in
      modifies (loc_buffer response) h0 h1 /\ live h1 response /\
      H.response_bytes true (as_seq h0 response) (as_seq h0 input) (as_seq h1 response))) =
  D.dispatch_shell_event () () () (D.ProcessingReady conn response capacity id)

let combined_fin (ptr:buffer stream_context) (fragment:I.authenticated_stream_fragment)
  : ST unit
    (requires (fun h ->
      I.authenticated_stream_fragment_live h ptr fragment /\
      (S.index (as_seq h ptr) 0).sc_phase == ReadingLength /\
      fragment.I.msif_len == 14ul /\ fragment.I.msif_fin /\
      (let input = as_seq h fragment.I.msif_data in
       S.index input 0 == 0uy /\ S.index input 1 == 12uy)))
    (ensures (fun h0 _ h1 ->
      let ctx = S.index (as_seq h0 ptr) 0 in
      let input = as_seq h0 fragment.I.msif_data in
      let after = as_seq h1 ctx.sc_buf in
      let phase = if S.index input 2 = 0uy && S.index input 3 = 0uy then Processing 12ul else Done in
      live h1 ptr /\ S.index (as_seq h1 ptr) 0 == {ctx with sc_phase = phase} /\
      DNS.QUIC.StreamModel.copied_bytes (as_seq h0 ctx.sc_buf) input after 2 0 12)) =
  D.dispatch_shell_event () () () (D.AuthenticatedStreamData ptr fragment)

let send_finished (conn:buffer connection_context) (descriptor:E.msquic_send_descriptor)
  (outcome:C.msquic_send_outcome)
  : ST unit
    (requires (fun h -> D.shell_event_live h (D.ResponseSendFinished conn descriptor outcome)))
    (ensures (fun h0 _ h1 -> close_result h0 conn descriptor.E.mssd_stream_id h1)) =
  D.dispatch_shell_event () () () (D.ResponseSendFinished conn descriptor outcome)
