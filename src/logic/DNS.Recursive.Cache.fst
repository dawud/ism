module DNS.Recursive.Cache

open FStar.HyperStack.ST
open LowStar.Buffer
open LowStar.Modifies
open DNS.Name
open DNS.Protocol

include DNS.Recursive.CacheModel

noeq
type dns_cache = {
  c_entries: buffer (option cache_entry);
  c_size:    FStar.UInt32.t;
}

val get_from_cache :
  cache:dns_cache ->
  name:qname ->
  current_time:FStar.UInt64.t ->
  ST (option resource_record)
    (requires (fun h0 ->
      live h0 cache.c_entries /\
      FStar.UInt32.v cache.c_size <= LowStar.Buffer.length cache.c_entries))
    (ensures (fun h0 res h1 -> modifies_none h0 h1 /\
      res == lookup (as_seq h0 cache.c_entries) cache.c_size name current_time))

let get_from_cache cache name current_time =
  if FStar.UInt32.v cache.c_size = 0 then None
  else lookup_slot (LowStar.Buffer.index cache.c_entries 0ul) name current_time

noextract
let add_result (cache:dns_cache) (query zone:qname) (rr:resource_record)
  (now:FStar.UInt64.t) (h0:FStar.Monotonic.HyperStack.mem) (inserted:bool)
  (h1:FStar.Monotonic.HyperStack.mem) : prop =
  live h0 cache.c_entries /\ live h1 cache.c_entries /\
  modifies (loc_buffer cache.c_entries) h0 h1 /\
  (not inserted ==> modifies_none h0 h1) /\
  insertion (as_seq h0 cache.c_entries) cache.c_size query zone rr now inserted
    (as_seq h1 cache.c_entries)

(* Sequential, policy-checked insertion. This suffix check is not a complete
   recursive resolver's referral/ranking/DNSSEC validation policy. *)
val add_to_cache :
  cache:dns_cache ->
  query:qname -> authority_zone:qname ->
  record:resource_record ->
  current_time:FStar.UInt64.t ->
  ST bool
    (requires (fun h0 ->
      live h0 cache.c_entries /\
      FStar.UInt32.v cache.c_size <= LowStar.Buffer.length cache.c_entries))
    (ensures (add_result cache query authority_zone record current_time))

let add_to_cache cache query authority_zone record current_time =
  if can_add cache.c_size query authority_zone record then
    begin
      LowStar.Buffer.upd cache.c_entries 0ul (Some (new_entry record current_time));
      true
    end
  else false

let label_www : label = [0x77uy; 0x77uy; 0x77uy]
let label_example : label = [0x65uy; 0x78uy; 0x61uy; 0x6duy; 0x70uy; 0x6cuy; 0x65uy]
let label_com : label = [0x63uy; 0x6fuy; 0x6duy]
let label_net : label = [0x6euy; 0x65uy; 0x74uy]

let cached_record : resource_record =
  {
    name = [label_www; label_example; label_com];
    rtype = A;
    rclass = 1us;
    ttl = 60ul;
    rdlen = 0us;
    rdata = FStar.Bytes.empty_bytes;
  }

let cached_entry : cache_entry =
  {
    ce_data = cached_record;
    ce_inserted = 10UL;
    ce_expiry = 70UL;
  }

let qname_eq_accepts_equal_name_test =
  assert_norm (qname_eq [label_www; label_example; label_com]
                        [label_www; label_example; label_com] == true)

let qname_eq_rejects_different_name_test =
  assert_norm (qname_eq [label_www; label_example; label_com]
                        [label_www; label_example; label_net] == false)

let cache_entry_matches_valid_name_test =
  assert_norm (cache_entry_matches cached_entry [label_www; label_example; label_com] 20UL == true)

let cache_entry_rejects_expired_name_test =
  assert_norm (cache_entry_matches cached_entry [label_www; label_example; label_com] 70UL == false)

let cache_entry_rejects_different_name_test =
  assert_norm (cache_entry_matches cached_entry [label_www; label_example; label_net] 20UL == false)
