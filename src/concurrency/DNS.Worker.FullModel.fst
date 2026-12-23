module DNS.Worker.FullModel

module S = FStar.Seq
module L = FStar.List.Tot
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module P = DNS.Protocol.ParserModel
module Z = DNS.Zone.RadixTree
module SER = DNS.Protocol.Serializer

let build (root:Z.tree_node) (request:DNS.Protocol.dns_packet)
  : Tot (result:option (list U8.t){
    match result with
    | Some bytes -> exists response. Z.build_authoritative_response_packet root request == Some response /\
        P.parse_dns_packet_bytes bytes == Some response
    | None -> True}) =
  match Z.build_authoritative_response_packet root request with
  | Some response -> SER.serialize_dns_packet_bytes response
  | None -> None

let from_packet (root:Z.tree_node) (packet:option DNS.Protocol.dns_packet) =
  match packet with
  | Some request -> build root request
  | None -> None

noextract
let from_input (root:Z.tree_node) (input:S.seq U8.t) (len:U32.t) (accepted:bool) =
  if U32.v len <= S.length input && accepted then
    let bytes = P.sequence_bytes input 0 (U32.v len) in
    if P.generated_subset_applicable bytes then from_packet root (P.parse_dns_packet_bytes bytes)
    else None
  else None

let sound (root:Z.tree_node) (input:S.seq U8.t) (len:U32.t) (accepted:bool) (bytes:list U8.t)
  : Lemma
    (requires (U32.v len <= S.length input /\ from_input root input len accepted == Some bytes))
    (ensures (accepted /\
      (let request_bytes = P.sequence_bytes input 0 (U32.v len) in
       P.generated_subset_applicable request_bytes /\
       (exists request response.
         P.parse_dns_packet_bytes request_bytes == Some request /\
         Z.build_authoritative_response_packet root request == Some response /\
         P.parse_dns_packet_bytes bytes == Some response)))) =
  match P.parse_dns_packet_bytes (P.sequence_bytes input 0 (U32.v len)) with
  | None -> ()
  | Some request -> let _ = build root request in ()

noextract
let copied (before after:S.seq U8.t) (pos:nat) (bytes:list U8.t) : prop =
  S.length after == S.length before /\
  pos + L.length bytes <= S.length after /\
  P.sequence_bytes after pos (L.length bytes) == bytes /\
  (forall (i:nat). i < S.length after /\ (i < pos \/ pos + L.length bytes <= i) ==>
    S.index after i == S.index before i)

let copy_step (before after:S.seq U8.t) (pos:nat) (byte:U8.t) (rest:list U8.t)
  : Lemma
    (requires (pos < S.length before /\ copied (S.upd before pos byte) after (pos + 1) rest))
    (ensures (copied before after pos (byte :: rest))) =
  assert (S.index after pos == byte)

noextract
let written (built:option (list U8.t)) (before after:S.seq U8.t) (capacity:U32.t)
  (length:option U32.t) : prop =
  match built with
  | Some bytes -> if L.length bytes <= U32.v capacity then
      (match length with
       | Some n -> U32.v n == L.length bytes /\ copied before after 0 bytes
       | None -> False)
    else length == None /\ after == before
  | None -> length == None /\ after == before

let sent_packet (root:Z.tree_node) (input before after:S.seq U8.t) (len capacity n:U32.t)
  (accepted:bool)
  : Lemma
    (requires (U32.v len <= S.length input /\
      written (from_input root input len accepted) before after capacity (Some n)))
    (ensures (accepted /\ U32.v n <= U32.v capacity /\ U32.v n <= S.length after /\
      S.length after == S.length before /\
      (forall (i:nat). U32.v n <= i /\ i < S.length after ==> S.index after i == S.index before i) /\
      (exists request response.
        P.parse_dns_packet_bytes (P.sequence_bytes input 0 (U32.v len)) == Some request /\
        Z.build_authoritative_response_packet root request == Some response /\
        P.parse_dns_packet_bytes (P.sequence_bytes after 0 (U32.v n)) == Some response))) =
  match from_input root input len accepted with
  | None -> ()
  | Some bytes -> sound root input len accepted bytes
