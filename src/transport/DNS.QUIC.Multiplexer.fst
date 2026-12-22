module DNS.QUIC.Multiplexer

open FStar.HyperStack.ST
open LowStar.Buffer
open LowStar.Modifies
open Steel.Memory
open Steel.ST.Util
open FStar.UInt32
open FStar.UInt64
open DNS.QUIC.StreamMapping
module S = FStar.Seq
module SP = FStar.Seq.Properties
module TM = DNS.QUIC.TableModel

let distinct_slots (slots:S.seq (buffer stream_context)) : Type0 =
  TM.distinct slots

let lemma_swap_preserves_distinct_slots
  (slots:S.seq (buffer stream_context))
  (i:nat{i < S.length slots}) (j:nat{j < S.length slots})
  : Lemma (distinct_slots slots ==> distinct_slots (SP.swap slots i j)) =
  TM.lemma_swap_distinct slots i j

(* A Connection Context manages multiple streams *)
noeq
type connection_context = {
  cc_active: buffer (buffer stream_context);
  cc_num:    FStar.UInt32.t;
  cc_capacity: FStar.UInt32.t;
}

val active_streams_live :
  h:FStar.Monotonic.HyperStack.mem ->
  active:buffer (buffer stream_context) ->
  count:FStar.UInt32.t ->
  Type0

let active_streams_live h active count =
  live h active /\
  FStar.UInt32.v count <= LowStar.Buffer.length active /\
  LowStar.Buffer.length active < 4294967296 /\
  (forall (i:nat).
    i < LowStar.Buffer.length active ==>
    (let stream_ptr = FStar.Seq.index (LowStar.Buffer.as_seq h active) i in
     live h stream_ptr /\
     LowStar.Buffer.length stream_ptr >= 1 /\
     (let stream = FStar.Seq.index (LowStar.Buffer.as_seq h stream_ptr) 0 in
      live h stream.sc_buf /\
      LowStar.Buffer.length stream.sc_buf >= 65535)))

(* Sequential ownership: the active prefix and available suffix are one
   permutation of disjoint context slots. This is not a concurrency token. *)
let slots_owned (h:FStar.Monotonic.HyperStack.mem)
  (active:buffer (buffer stream_context)) : Type0 =
  distinct_slots (as_seq h active) /\
  (forall (i:nat). i < LowStar.Buffer.length active ==>
    loc_disjoint (loc_buffer active) (loc_buffer (S.index (as_seq h active) i))) /\
  (forall (i:nat) (j:nat).
    i < LowStar.Buffer.length active /\ j < LowStar.Buffer.length active /\ i <> j ==>
    loc_disjoint (loc_buffer (S.index (as_seq h active) i))
                 (loc_buffer (S.index (as_seq h active) j)))

val stream_option_live :
  h:FStar.Monotonic.HyperStack.mem ->
  result:option (buffer stream_context) ->
  Type0

let stream_option_live h result =
  match result with
  | Some stream_ptr ->
      live h stream_ptr /\
      LowStar.Buffer.length stream_ptr >= 1 /\
      (let stream = FStar.Seq.index (LowStar.Buffer.as_seq h stream_ptr) 0 in
       live h stream.sc_buf /\
       LowStar.Buffer.length stream.sc_buf >= 65535)
  | None -> True

noextract
let matches_id (h:FStar.Monotonic.HyperStack.mem) (id:FStar.UInt64.t)
  (p:buffer stream_context) : prop =
  live h p /\ LowStar.Buffer.length p >= 1 /\ (S.index (as_seq h p) 0).sc_id == id

let extend_miss (h:FStar.Monotonic.HyperStack.mem) (active:buffer (buffer stream_context))
  (id:FStar.UInt64.t) (start limit:nat)
  : Lemma
    (requires (live h active /\ start < limit /\ limit <= LowStar.Buffer.length active /\
      ~ (matches_id h id (S.index (as_seq h active) start))))
    (ensures (forall (stop:nat). start < stop /\ stop <= limit /\
      (forall (j:nat). start < j /\ j < stop ==>
        ~ (matches_id h id (S.index (as_seq h active) j))) ==>
      (forall (j:nat). start <= j /\ j < stop ==>
        ~ (matches_id h id (S.index (as_seq h active) j))))) = ()

val find_stream_from :
  active:buffer (buffer stream_context) ->
  capacity:FStar.UInt32.t ->
  count:FStar.UInt32.t ->
  id:FStar.UInt64.t ->
  idx:FStar.UInt32.t{FStar.UInt32.v idx <= FStar.UInt32.v count} ->
  Stack (option (buffer stream_context))
    (requires (fun h0 ->
      active_streams_live h0 active capacity /\
      FStar.UInt32.v count <= FStar.UInt32.v capacity))
    (ensures (fun h0 result h1 ->
      modifies_none h0 h1 /\
      stream_option_live h1 result /\
      (match result with
       | Some ptr ->
           matches_id h0 id ptr /\
           (exists (i:nat). FStar.UInt32.v idx <= i /\ i < FStar.UInt32.v count /\
             S.index (as_seq h0 active) i == ptr /\
             (forall (j:nat). FStar.UInt32.v idx <= j /\ j < i ==>
               ~ (matches_id h0 id (S.index (as_seq h0 active) j))))
       | None -> forall (i:nat). FStar.UInt32.v idx <= i /\ i < FStar.UInt32.v count ==>
           (S.index (as_seq h0 (S.index (as_seq h0 active) i)) 0).sc_id <> id)))
    (decreases (FStar.UInt32.v count - FStar.UInt32.v idx))

let rec find_stream_from active capacity count id idx =
  if FStar.UInt32.eq idx count then
    None
  else
    begin
      assert (FStar.UInt32.v idx < FStar.UInt32.v count);
      let stream_ptr = LowStar.Buffer.index active idx in
      let stream = LowStar.Buffer.index stream_ptr 0ul in
      if stream.sc_id = id then
        Some stream_ptr
      else
        begin
          assert (FStar.UInt32.v idx + 1 <= FStar.UInt32.v count);
          assert (FStar.UInt32.v idx + 1 < 4294967296);
          let next_idx = FStar.UInt32.add idx 1ul in
          assert (FStar.UInt32.v next_idx = FStar.UInt32.v idx + 1);
          let h0 = FStar.HyperStack.ST.get () in
          extend_miss h0 active id (FStar.UInt32.v idx) (FStar.UInt32.v count);
          find_stream_from active capacity count id next_idx
        end
    end

val close_stream_from :
  active:buffer (buffer stream_context) ->
  capacity:FStar.UInt32.t ->
  count:FStar.UInt32.t{FStar.UInt32.v count > 0} ->
  id:FStar.UInt64.t ->
  idx:FStar.UInt32.t{FStar.UInt32.v idx <= FStar.UInt32.v count} ->
  ST bool
    (requires (fun h0 ->
      active_streams_live h0 active capacity /\
      FStar.UInt32.v count <= FStar.UInt32.v capacity))
    (ensures (fun h0 closed h1 ->
      modifies (loc_buffer active) h0 h1 /\
      live h1 active /\
      (distinct_slots (as_seq h0 active) ==> distinct_slots (as_seq h1 active)) /\
      (if closed then
        (exists (removed:nat). FStar.UInt32.v idx <= removed /\
          removed < FStar.UInt32.v count /\
          matches_id h0 id (S.index (as_seq h0 active) removed) /\
          (forall (j:nat). FStar.UInt32.v idx <= j /\ j < removed ==>
            ~ (matches_id h0 id (S.index (as_seq h0 active) j))) /\
          as_seq h1 active == SP.swap (as_seq h0 active) removed (FStar.UInt32.v count - 1))
       else modifies_none h0 h1 /\
         (forall (j:nat). FStar.UInt32.v idx <= j /\ j < FStar.UInt32.v count ==>
            ~ (matches_id h0 id (S.index (as_seq h0 active) j))))))
    (decreases (FStar.UInt32.v count - FStar.UInt32.v idx))

let rec close_stream_from active capacity count id idx =
  if FStar.UInt32.eq idx count then
    false
  else
    begin
      let stream_ptr = LowStar.Buffer.index active idx in
      let stream = LowStar.Buffer.index stream_ptr 0ul in
      if stream.sc_id = id then
        begin
          let h0 = FStar.HyperStack.ST.get () in
          assert (FStar.UInt32.v count > 0);
          let last_idx = FStar.UInt32.sub count 1ul in
          assert (FStar.UInt32.v last_idx = FStar.UInt32.v count - 1);
          let last_ptr = LowStar.Buffer.index active last_idx in
          LowStar.Buffer.upd active last_idx stream_ptr;
          LowStar.Buffer.upd active idx last_ptr;
          let h1 = FStar.HyperStack.ST.get () in
          assert (as_seq h1 active == SP.swap (as_seq h0 active) (FStar.UInt32.v idx) (FStar.UInt32.v last_idx));
          lemma_swap_preserves_distinct_slots (as_seq h0 active) (FStar.UInt32.v idx) (FStar.UInt32.v last_idx);
          assert (exists (removed:nat). FStar.UInt32.v idx <= removed /\
            removed < FStar.UInt32.v count /\
            as_seq h1 active == SP.swap (as_seq h0 active) removed (FStar.UInt32.v count - 1));
          true
        end
      else
        begin
          assert (FStar.UInt32.v idx + 1 <= FStar.UInt32.v count);
          assert (FStar.UInt32.v idx + 1 < 4294967296);
          let next_idx = FStar.UInt32.add idx 1ul in
          assert (FStar.UInt32.v next_idx = FStar.UInt32.v idx + 1);
          let h0 = FStar.HyperStack.ST.get () in
          extend_miss h0 active id (FStar.UInt32.v idx) (FStar.UInt32.v count);
          close_stream_from active capacity count id next_idx
        end
    end

noextract
let lookup_result (h:FStar.Monotonic.HyperStack.mem) (conn:buffer connection_context)
  (id:FStar.UInt64.t) (result:option (buffer stream_context)) : prop =
  live h conn /\ LowStar.Buffer.length conn >= 1 /\ stream_option_live h result /\
  (let c = S.index (as_seq h conn) 0 in
   let count = FStar.UInt32.v c.cc_num in
   if count = 0 then None? result else
     live h c.cc_active /\ count <= LowStar.Buffer.length c.cc_active /\
     (let slots = as_seq h c.cc_active in
      match result with
      | None -> forall (i:nat). i < count ==> ~ (matches_id h id (S.index slots i))
      | Some ptr ->
          matches_id h id ptr /\
          (exists (i:nat). i < count /\ S.index slots i == ptr /\
            (forall (j:nat). j < i ==> ~ (matches_id h id (S.index slots j))))))

(* Find an existing stream context or return None *)
val find_stream : 
    conn:buffer connection_context -> 
    id:FStar.UInt64.t -> 
    ST (option (buffer stream_context))
      (requires (fun h0 ->
        live h0 conn /\
        LowStar.Buffer.length conn >= 1 /\
        (let c = FStar.Seq.index (LowStar.Buffer.as_seq h0 conn) 0 in
         FStar.UInt32.v c.cc_num <= FStar.UInt32.v c.cc_capacity /\
         (FStar.UInt32.v c.cc_num > 0 ==>
          active_streams_live h0 c.cc_active c.cc_capacity))))
    (ensures (fun h0 result h1 ->
        modifies_none h0 h1 /\
        stream_option_live h1 result /\
        lookup_result h0 conn id result /\
        (match result with
         | Some ptr -> (S.index (as_seq h0 ptr) 0).sc_id == id
         | None -> let c = S.index (as_seq h0 conn) 0 in
             forall (i:nat). i < FStar.UInt32.v c.cc_num ==>
               (S.index (as_seq h0 (S.index (as_seq h0 c.cc_active) i)) 0).sc_id <> id)))

let find_stream conn_ptr id =
  let conn = LowStar.Buffer.index conn_ptr 0ul in
  if FStar.UInt32.eq conn.cc_num 0ul then
    None
  else
    find_stream_from conn.cc_active conn.cc_capacity conn.cc_num id 0ul

(* Allocate a new stream context for a new Stream ID *)
val allocate_stream : 
    conn:buffer connection_context -> 
    id:FStar.UInt64.t -> 
    ST (option (buffer stream_context))
      (requires (fun h0 ->
        live h0 conn /\
        LowStar.Buffer.length conn >= 1 /\
        (let c = FStar.Seq.index (LowStar.Buffer.as_seq h0 conn) 0 in
         active_streams_live h0 c.cc_active c.cc_capacity /\
         slots_owned h0 c.cc_active /\
         loc_disjoint (loc_buffer conn) (loc_buffer c.cc_active) /\
         (forall (i:nat). i < LowStar.Buffer.length c.cc_active ==>
           loc_disjoint (loc_buffer conn) (loc_buffer (S.index (as_seq h0 c.cc_active) i))) /\
         FStar.UInt32.v c.cc_num <= FStar.UInt32.v c.cc_capacity)))
      (ensures (fun h0 result h1 ->
        let c = S.index (as_seq h0 conn) 0 in
        live h1 conn /\ live h1 c.cc_active /\
        as_seq h1 c.cc_active == as_seq h0 c.cc_active /\
        distinct_slots (as_seq h1 c.cc_active) /\
        (match result with
         | None -> modifies_none h0 h1
         | Some ptr ->
             FStar.UInt32.v c.cc_num < FStar.UInt32.v c.cc_capacity /\
             FStar.UInt32.v c.cc_num + 1 < 4294967296 /\
             ptr == S.index (as_seq h0 c.cc_active) (FStar.UInt32.v c.cc_num) /\
             modifies (loc_union (loc_buffer conn) (loc_buffer ptr)) h0 h1 /\
             (S.index (as_seq h1 conn) 0).cc_num == FStar.UInt32.add c.cc_num 1ul /\
             (S.index (as_seq h1 ptr) 0) ==
               { (S.index (as_seq h0 ptr) 0) with sc_id = id; sc_phase = ReadingLength } /\
             (forall (i:nat). i < FStar.UInt32.v c.cc_num ==>
               as_seq h1 (S.index (as_seq h0 c.cc_active) i) ==
               as_seq h0 (S.index (as_seq h0 c.cc_active) i)))))

#push-options "--split_queries always"
let allocate_stream conn_ptr id =
  let conn = LowStar.Buffer.index conn_ptr 0ul in
  let existing = find_stream conn_ptr id in
  if Some? existing then None
  else if FStar.UInt32.lt conn.cc_num conn.cc_capacity &&
     FStar.UInt32.lt conn.cc_num 0xfffffffful then
    let stream_ptr = LowStar.Buffer.index conn.cc_active conn.cc_num in
    let stream = LowStar.Buffer.index stream_ptr 0ul in
    let next_stream = { stream with sc_id = id; sc_phase = ReadingLength } in
    assert (FStar.UInt32.v conn.cc_num + 1 < 4294967296);
    let next_count = FStar.UInt32.add conn.cc_num 1ul in
    assert (FStar.UInt32.v next_count = FStar.UInt32.v conn.cc_num + 1);
    LowStar.Buffer.upd stream_ptr 0ul next_stream;
    LowStar.Buffer.upd conn_ptr 0ul { conn with cc_num = next_count };
    Some stream_ptr
  else
    None
#pop-options

noextract
let close_result (h0:FStar.Monotonic.HyperStack.mem) (conn:buffer connection_context)
  (id:FStar.UInt64.t) (h1:FStar.Monotonic.HyperStack.mem) : prop =
  live h0 conn /\ LowStar.Buffer.length conn >= 1 /\ live h1 conn /\
  (let c = S.index (as_seq h0 conn) 0 in
   let after = S.index (as_seq h1 conn) 0 in
   let count = FStar.UInt32.v c.cc_num in
   let next = FStar.UInt32.v after.cc_num in
   after.cc_active == c.cc_active /\ after.cc_capacity == c.cc_capacity /\
   (next == count ==> modifies_none h0 h1) /\
   (if count = 0 then next == 0 else
      live h0 c.cc_active /\ live h1 c.cc_active /\
      modifies (loc_union (loc_buffer conn) (loc_buffer c.cc_active)) h0 h1 /\
      (distinct_slots (as_seq h0 c.cc_active) ==> distinct_slots (as_seq h1 c.cc_active)) /\
      TM.close_result (as_seq h0 c.cc_active) count (matches_id h0 id)
        (as_seq h1 c.cc_active) next))

(* Cleanup a finished stream *)
val close_stream : 
    conn:buffer connection_context -> 
    id:FStar.UInt64.t -> 
    ST unit
      (requires (fun h0 ->
        live h0 conn /\
        LowStar.Buffer.length conn >= 1 /\
        (let c = FStar.Seq.index (LowStar.Buffer.as_seq h0 conn) 0 in
         FStar.UInt32.v c.cc_num <= FStar.UInt32.v c.cc_capacity /\
         (FStar.UInt32.v c.cc_num > 0 ==>
          active_streams_live h0 c.cc_active c.cc_capacity /\
          loc_disjoint (loc_buffer conn) (loc_buffer c.cc_active)))))
      (ensures (fun h0 _ h1 -> close_result h0 conn id h1))

#push-options "--split_queries always --z3rlimit 30"
let close_stream conn_ptr id =
  let h0 = FStar.HyperStack.ST.get () in
  let conn = LowStar.Buffer.index conn_ptr 0ul in
  if FStar.UInt32.eq conn.cc_num 0ul then
    begin
      assert (close_result h0 conn_ptr id h0);
      ()
    end
  else
    let next_count = FStar.UInt32.sub conn.cc_num 1ul in
    assert (FStar.UInt32.v next_count = FStar.UInt32.v conn.cc_num - 1);
    let closed = close_stream_from conn.cc_active conn.cc_capacity conn.cc_num id 0ul in
    let h = FStar.HyperStack.ST.get () in
    if closed then
      begin
        assert (TM.close_result (as_seq h0 conn.cc_active) (FStar.UInt32.v conn.cc_num)
          (matches_id h0 id)
          (as_seq h conn.cc_active) (FStar.UInt32.v next_count));
        LowStar.Buffer.upd conn_ptr 0ul { conn with cc_num = next_count };
        let h1 = FStar.HyperStack.ST.get () in
        assert (as_seq h1 conn.cc_active == as_seq h conn.cc_active);
        assert (modifies (loc_union (loc_buffer conn_ptr) (loc_buffer conn.cc_active)) h0 h1);
        assert (S.index (as_seq h1 conn_ptr) 0 == {conn with cc_num = next_count});
        ()
      end
    else
      begin
        assert (as_seq h conn.cc_active == as_seq h0 conn.cc_active);
        assert (close_result h0 conn_ptr id h);
        ()
      end
#pop-options
