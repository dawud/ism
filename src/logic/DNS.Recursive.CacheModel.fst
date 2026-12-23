module DNS.Recursive.CacheModel

open DNS.Name
open DNS.Protocol
module S = FStar.Seq
module U32 = FStar.UInt32
module U64 = FStar.UInt64

val label_bytes_eq :
  a:list FStar.UInt8.t ->
  b:list FStar.UInt8.t ->
  Tot bool (decreases a)

let label_bytes_eq a b =
  DNS.Name.canonical_bytes a = DNS.Name.canonical_bytes b

val label_eq : label -> label -> Tot bool
let label_eq a b = DNS.Name.label_eq a b

val qname_eq : qname -> qname -> Tot bool
let qname_eq a b = DNS.Name.qname_eq a b

(* A Cache Entry with verified TTL and metadata *)
noeq
type cache_entry = {
  ce_data:     resource_record;
  ce_inserted: FStar.UInt64.t;
  ce_expiry:   FStar.UInt64.t;
}

val is_valid : entry:cache_entry -> current_time:FStar.UInt64.t -> Tot bool
let is_valid entry current_time =
  FStar.UInt64.v current_time < FStar.UInt64.v entry.ce_expiry

val cache_entry_matches :
  entry:cache_entry ->
  name:qname ->
  current_time:FStar.UInt64.t ->
  Tot bool

let cache_entry_matches entry name current_time =
  is_valid entry current_time && qname_eq entry.ce_data.name name

let cached_value (entry:cache_entry) (name:qname) (now:FStar.UInt64.t)
  : Tot (option resource_record) =
  if not (cache_entry_matches entry name now) then None else
  let remaining = FStar.UInt64.v entry.ce_expiry - FStar.UInt64.v now in
  let ttl = U32.uint_to_t (min (U32.v entry.ce_data.ttl) remaining) in
  Some { entry.ce_data with ttl = ttl }

let lemma_cached_value_is_fresh (entry:cache_entry) (name:qname) (now:FStar.UInt64.t)
  : Lemma (match cached_value entry name now with
    | None -> True
    | Some rr -> DNS.Name.qname_eq rr.name name /\
        FStar.UInt64.v now < FStar.UInt64.v entry.ce_expiry /\
        FStar.UInt32.v rr.ttl <= FStar.UInt32.v entry.ce_data.ttl /\
        FStar.UInt32.v rr.ttl <= FStar.UInt64.v entry.ce_expiry - FStar.UInt64.v now) = ()

let lookup_slot (slot:option cache_entry) (name:qname) (now:FStar.UInt64.t)
  : Tot (option resource_record) =
  match slot with | None -> None | Some entry -> cached_value entry name now

let new_entry (record:resource_record) (now:FStar.UInt64.t) : cache_entry =
  let expiry = min (U64.v now + U32.v record.ttl) 18446744073709551615 in
  { ce_data = record; ce_inserted = now; ce_expiry = FStar.UInt64.uint_to_t expiry }

type slots = S.seq (option cache_entry)

noextract
let lookup (before:slots) (size:U32.t) (name:qname) (now:U64.t) =
  if U32.v size = 0 || S.length before = 0 then None
  else lookup_slot (S.index before 0) name now

let can_add (size:U32.t) (query authority_zone:qname) (rr:resource_record) : bool =
  U32.v size > 0 &&
  DNS.Recursive.Security.validate_answer query authority_zone rr &&
  DNS.Protocol.Serializer.well_formed_record rr

noextract
let updated (before:slots) (inserted:bool) (rr:resource_record) (now:U64.t) =
  if inserted && S.length before > 0 then S.upd before 0 (Some (new_entry rr now))
  else before

noextract
let insertion (before:slots) (size:U32.t) (query zone:qname) (rr:resource_record)
  (now:U64.t) (inserted:bool) (after:slots) : prop =
  U32.v size <= S.length before /\
  inserted == can_add size query zone rr /\
  after == updated before inserted rr now /\
  (inserted ==> U32.v size > 0 /\ DNS.Recursive.Security.is_subdomain rr.name zone /\
    DNS.Protocol.Serializer.well_formed_record rr)

let insertion_frame (before:slots) (size:U32.t) (query zone:qname) (rr:resource_record)
  (now:U64.t) (inserted:bool) (after:slots) (i:nat)
  : Lemma
    (requires (insertion before size query zone rr now inserted after /\ i < S.length before))
    (ensures (S.length after == S.length before /\
      (not inserted \/ i <> 0 ==> S.index after i == S.index before i))) = ()

let lookup_new_entry (rr:resource_record) (start:U64.t) (name:qname) (now:U64.t)
  : Lemma
    (ensures (
      let expiry = min (U64.v start + U32.v rr.ttl) 18446744073709551615 in
      let result = cached_value (new_entry rr start) name now in
      if DNS.Name.qname_eq rr.name name && U64.v now < expiry then
        result == Some { rr with ttl = U32.uint_to_t (min (U32.v rr.ttl) (expiry - U64.v now)) }
      else result == None)) =
  let entry = new_entry rr start in
  assert (U64.v entry.ce_expiry == min (U64.v start + U32.v rr.ttl) 18446744073709551615);
  assert (cache_entry_matches entry name now ==
    (DNS.Name.qname_eq rr.name name && U64.v now < U64.v entry.ce_expiry))

let lookup_after_insert (before:slots) (size:U32.t) (query zone:qname) (rr:resource_record)
  (start:U64.t) (after:slots) (name:qname) (now:U64.t)
  : Lemma
    (requires (insertion before size query zone rr start true after))
    (ensures (
      let expiry = min (U64.v start + U32.v rr.ttl) 18446744073709551615 in
      let result = lookup after size name now in
      if DNS.Name.qname_eq rr.name name && U64.v now < expiry then
        result == Some { rr with ttl = U32.uint_to_t (min (U32.v rr.ttl) (expiry - U64.v now)) }
      else result == None)) =
  let entry = new_entry rr start in
  assert (S.index after 0 == Some entry);
  assert (lookup after size name now == cached_value entry name now);
  lookup_new_entry rr start name now
