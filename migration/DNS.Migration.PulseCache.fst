module DNS.Migration.PulseCache
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
open DNS.Name
open DNS.Protocol
module A = Pulse.Lib.Array
module G = FStar.Ghost
module S = FStar.Seq
module U32 = FStar.UInt32
module U64 = FStar.UInt64
module M = DNS.Recursive.CacheModel

noeq
type dns_cache = {
  c_entries: A.array (option M.cache_entry);
  c_size: U32.t;
}

fn get_from_cache (cache:dns_cache) (name:qname) (now:U64.t)
  (#before:G.erased M.slots)
requires A.pts_to cache.c_entries before ** pure (U32.v cache.c_size <= S.length before)
returns result:option resource_record
ensures A.pts_to cache.c_entries before ** pure (result == M.lookup before cache.c_size name now)
{
  if (U32.eq cache.c_size 0ul) { None }
  else {
    A.pts_to_len cache.c_entries;
    let slot = cache.c_entries.(0sz);
    M.lookup_slot slot name now
  }
}

fn add_to_cache (cache:dns_cache) (query zone:qname) (rr:resource_record) (now:U64.t)
  (#before:G.erased M.slots)
requires A.pts_to cache.c_entries before ** pure (U32.v cache.c_size <= S.length before)
returns inserted:bool
ensures exists* after. A.pts_to cache.c_entries after **
  pure (M.insertion before cache.c_size query zone rr now inserted after)
{
  if (M.can_add cache.c_size query zone rr) {
    A.pts_to_len cache.c_entries;
    cache.c_entries.(0sz) <- Some (M.new_entry rr now);
    true
  } else { false }
}

noeq
type sharded_cache = {
  sc_shards: A.array dns_cache;
  sc_num: U32.t;
}

noextract
let first_size (sc:sharded_cache) (table:S.seq dns_cache) : U32.t =
  if U32.v sc.sc_num > 0 && S.length table > 0 then (S.index table 0).c_size else 0ul

let first (sc:sharded_cache) (table:S.seq dns_cache) (slots:M.slots) : slprop =
  if U32.v sc.sc_num > 0 && S.length table > 0 then
    A.pts_to (S.index table 0).c_entries slots
  else emp

noextract
let bounds (sc:sharded_cache) (table:S.seq dns_cache) (slots:M.slots) : prop =
  U32.v sc.sc_num <= S.length table /\ U32.v (first_size sc table) <= S.length slots

fn get (sc:sharded_cache) (name:qname) (now:U64.t)
  (#table:G.erased (S.seq dns_cache)) (#before:G.erased M.slots)
requires A.pts_to sc.sc_shards table ** first sc table before ** pure (bounds sc table before)
returns result:option resource_record
ensures A.pts_to sc.sc_shards table ** first sc table before **
  pure (result == M.lookup before (first_size sc table) name now)
{
  if (U32.eq sc.sc_num 0ul) { None }
  else {
    A.pts_to_len sc.sc_shards;
    let shard = sc.sc_shards.(0sz);
    rewrite first sc table before as A.pts_to shard.c_entries before;
    let result = get_from_cache shard name now;
    rewrite A.pts_to shard.c_entries before as first sc table before;
    result
  }
}

fn add (sc:sharded_cache) (query zone:qname) (rr:resource_record) (now:U64.t)
  (#table:G.erased (S.seq dns_cache)) (#before:G.erased M.slots)
requires A.pts_to sc.sc_shards table ** first sc table before ** pure (bounds sc table before)
returns inserted:bool
ensures exists* after. A.pts_to sc.sc_shards table ** first sc table after **
  pure (M.insertion before (first_size sc table) query zone rr now inserted after)
{
  if (U32.eq sc.sc_num 0ul) { false }
  else {
    A.pts_to_len sc.sc_shards;
    let shard = sc.sc_shards.(0sz);
    rewrite first sc table before as A.pts_to shard.c_entries before;
    let inserted = add_to_cache shard query zone rr now;
    with after. assert A.pts_to shard.c_entries after;
    rewrite A.pts_to shard.c_entries after as first sc table after;
    inserted
  }
}
