module DNS.Cache.Sharded.Tests

open FStar.HyperStack.ST
open LowStar.Buffer
open LowStar.Modifies
open DNS.Recursive.Cache
open DNS.Cache.Sharded
module B = DNS.Recursive.Security
module T = DNS.Recursive.CacheModel.Tests
module S = FStar.Seq
module U32 = FStar.UInt32

let empty_table (sc:sharded_cache{sc.sc_num == 0ul})
  : ST unit
    (requires (fun h -> live h sc.sc_shards))
    (ensures (fun h0 _ h1 -> modifies_none h0 h1)) =
  let added = concurrent_add sc B.www_example_com B.example_com T.answer 10UL in
  let result = concurrent_get sc B.www_example_com 20UL in
  assert (added == false /\ result == None)

let first_shard (sc:sharded_cache)
  : ST unit
    (requires (fun h ->
      live h sc.sc_shards /\ 0 < U32.v sc.sc_num /\
      U32.v sc.sc_num <= LowStar.Buffer.length sc.sc_shards /\
      (let shard = S.index (as_seq h sc.sc_shards) 0 in
       live h shard.c_entries /\ shard.c_size == 2ul /\
       2 <= LowStar.Buffer.length shard.c_entries /\
       loc_disjoint (loc_buffer sc.sc_shards) (loc_buffer shard.c_entries))))
    (ensures (fun h0 _ h1 ->
      as_seq h1 sc.sc_shards == as_seq h0 sc.sc_shards /\
      (let shard = S.index (as_seq h0 sc.sc_shards) 0 in
       S.index (as_seq h1 shard.c_entries) 1 == S.index (as_seq h0 shard.c_entries) 1))) =
  T.policy ();
  let h0 = FStar.HyperStack.ST.get () in
  let shard = LowStar.Buffer.index sc.sc_shards 0ul in
  let added = concurrent_add sc B.www_example_com B.example_com T.answer 10UL in
  assert added;
  let h1 = FStar.HyperStack.ST.get () in
  insertion_frame (as_seq h0 shard.c_entries) 2ul B.www_example_com B.example_com T.answer
    10UL true (as_seq h1 shard.c_entries) 1;
  let rejected = concurrent_add sc B.www_example_com B.example_net T.answer 11UL in
  assert (not rejected);
  T.read_back (as_seq h0 shard.c_entries) (as_seq h1 shard.c_entries);
  let result = concurrent_get sc T.uppercase 20UL in
  assert (result == Some { T.answer with DNS.Protocol.ttl = 50ul });
  let expired = concurrent_get sc B.www_example_com 70UL in
  assert (expired == None)
