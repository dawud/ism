module DNS.Migration.PulseParser.Tests
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module S = FStar.Seq
module G = FStar.Ghost
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module P = DNS.Protocol.ParserModel
module B = DNS.Migration.PulseParser

fn fixed_gate (answer:bool) (buf:A.array U8.t) (len:U32.t) (kind:P.validator_kind) (bytes:list U8.t)
  (#s:G.erased (S.seq U8.t))
requires A.pts_to buf s ** pure (U32.v len <= S.length s /\
  bytes == P.sequence_bytes s 0 (U32.v len) /\ P.select_validator bytes == Some kind)
returns accepted:bool
ensures A.pts_to buf s ** pure (accepted == answer)
{ answer }

fn gate_rejects (buf:A.array U8.t) (len:U32.t) (#s:G.erased (S.seq U8.t))
requires A.pts_to buf s ** pure (U32.v len <= S.length s)
returns result:option DNS.Protocol.dns_packet
ensures A.pts_to buf s ** pure (result == None)
{
  B.parse_dns_packet_buffer #(fun _ _ -> false) (fixed_gate false) buf len
}

fn gate_accepts (buf:A.array U8.t) (len:U32.t) (#s:G.erased (S.seq U8.t))
requires A.pts_to buf s ** pure (U32.v len <= S.length s /\
  P.generated_subset_applicable (P.sequence_bytes s 0 (U32.v len)))
returns result:option DNS.Protocol.dns_packet
ensures A.pts_to buf s ** pure (U32.v len <= S.length s /\ result == P.parse_dns_packet_bytes (P.sequence_bytes s 0 (U32.v len)))
{
  B.parse_dns_packet_buffer #(fun _ _ -> true) (fixed_gate true) buf len
}
