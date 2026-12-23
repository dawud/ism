module DNS.Migration.PulseCache.Tests
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
open DNS.Protocol
module A = Pulse.Lib.Array
module S = FStar.Seq
module G = FStar.Ghost
module B = DNS.Recursive.Security
module M = DNS.Recursive.CacheModel
module T = DNS.Recursive.CacheModel.Tests
module C = DNS.Migration.PulseCache

[@@expect_failure [228]]
fn cannot_write_without_entries (sc:C.sharded_cache) (#table:G.erased (S.seq C.dns_cache))
  (#slots:G.erased M.slots)
requires A.pts_to sc.C.sc_shards table ** pure (sc.C.sc_num == 1ul /\ C.bounds sc table slots)
ensures A.pts_to sc.C.sc_shards table
{
  let _ = C.add sc B.www_example_com B.example_com T.answer 10uL #table #slots;
  ()
}

fn empty_table (sc:C.sharded_cache{sc.C.sc_num == 0ul}) (#table:G.erased (S.seq C.dns_cache))
requires A.pts_to sc.C.sc_shards table
ensures A.pts_to sc.C.sc_shards table
{
  rewrite emp as C.first sc table S.empty;
  let inserted = C.add sc B.www_example_com B.example_com T.answer 10uL;
  with after. assert C.first sc table after;
  let result = C.get sc B.www_example_com 20uL;
  assert (pure (inserted == false /\ result == None));
  rewrite C.first sc table after as emp;
}

fn disabled_cache (cache:C.dns_cache{cache.C.c_size == 0ul}) (#before:G.erased M.slots)
requires A.pts_to cache.C.c_entries before
ensures A.pts_to cache.C.c_entries before
{
  let inserted = C.add_to_cache cache B.www_example_com B.example_com T.answer 10uL;
  with after. assert A.pts_to cache.C.c_entries after;
  let result = C.get_from_cache cache B.www_example_com 20uL;
  assert (pure (inserted == false /\ result == None /\ before == after));
  rewrite A.pts_to cache.C.c_entries after as A.pts_to cache.C.c_entries before;
}

fn first_shard ()
requires emp
ensures emp
{
  T.policy ();
  let fallback = Some (M.new_entry { T.answer with ttl = 120ul } 5uL);
  let mut entries = [| fallback; 2sz |];
  entries.(0sz) <- None;
  let mut other = [| fallback; 1sz |];
  let cache = { C.c_entries = entries; C.c_size = 2ul };
  let mut shards = [| cache; 2sz |];
  shards.(1sz) <- { C.c_entries = other; C.c_size = 1ul };
  let sc = { C.sc_shards = shards; C.sc_num = 2ul };
  with table. assert A.pts_to shards table;
  rewrite A.pts_to shards table as A.pts_to sc.C.sc_shards table;
  with before. assert A.pts_to entries before;
  rewrite A.pts_to entries before as C.first sc table before;
  let miss = C.get sc B.www_example_com 10uL;
  assert (pure (miss == None));
  let inserted = C.add sc B.www_example_com B.example_com T.answer 10uL;
  with stored. assert C.first sc table stored;
  assert (pure inserted);
  M.insertion_frame before 2ul B.www_example_com B.example_com T.answer 10uL true stored 1;
  let wrong_zone = C.add sc B.www_example_com B.example_net T.answer 11uL;
  with unchanged. assert C.first sc table unchanged;
  assert (pure (wrong_zone == false /\ unchanged == stored));
  let malformed = C.add sc B.www_example_com B.example_com B.in_bailiwick_answer 12uL;
  with after. assert C.first sc table after;
  assert (pure (malformed == false /\ after == stored));
  T.read_back before after;
  let hit = C.get sc T.uppercase 20uL;
  let expired = C.get sc B.www_example_com 70uL;
  assert (pure (hit == Some { T.answer with ttl = 50ul } /\ expired == None));
  rewrite C.first sc table after as A.pts_to entries after;
  rewrite A.pts_to sc.C.sc_shards table as A.pts_to shards table;
  let tail = entries.(1sz);
  let untouched = other.(0sz);
  assert (pure (tail == fallback /\ untouched == fallback));
}
