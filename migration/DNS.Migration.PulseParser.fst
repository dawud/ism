module DNS.Migration.PulseParser
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module G = FStar.Ghost
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module SZ = FStar.SizeT
module P = DNS.Protocol.ParserModel

fn rec read_range (buf:A.array U8.t) (pos stop:U32.t) (#s:G.erased (S.seq U8.t))
requires A.pts_to buf s ** pure (U32.v pos <= U32.v stop /\ U32.v stop <= S.length s)
returns bytes:list U8.t
ensures A.pts_to buf s ** pure (U32.v pos <= U32.v stop /\ U32.v stop <= S.length s /\
  bytes == P.sequence_bytes s (U32.v pos) (U32.v stop - U32.v pos))
decreases (U32.v stop - U32.v pos)
{
  if (U32.eq pos stop) { [] } else {
    A.pts_to_len buf;
    let byte = buf.(SZ.uint32_to_sizet pos);
    let tail = read_range buf (U32.add pos 1ul) stop;
    byte :: tail
  }
}

type validator (decision:P.validator_kind -> list U8.t -> bool) =
  buf:A.array U8.t -> len:U32.t -> kind:P.validator_kind -> bytes:list U8.t ->
  #s:G.erased (S.seq U8.t) ->
  stt bool
    (A.pts_to buf s ** pure (U32.v len <= S.length s /\
       bytes == P.sequence_bytes s 0 (U32.v len) /\ P.select_validator bytes == Some kind))
    (fun ok -> A.pts_to buf s ** pure (ok == decision kind bytes))

fn parse_dns_packet_buffer (#decision:P.validator_kind -> list U8.t -> bool) (check:validator decision)
  (buf:A.array U8.t) (len:U32.t) (#s:G.erased (S.seq U8.t))
requires A.pts_to buf s ** pure (U32.v len <= S.length s)
returns result:option DNS.Protocol.dns_packet
ensures A.pts_to buf s ** pure (U32.v len <= S.length s /\
  (let bytes = P.sequence_bytes s 0 (U32.v len) in
  result == (match P.select_validator bytes with
             | Some kind -> if decision kind bytes then P.parse_dns_packet_bytes bytes else None
             | None -> None)))
{
  let bytes = read_range buf 0ul len;
  match P.select_validator bytes {
  Some kind -> {
    let ok = check buf len kind bytes;
    if (ok) { P.parse_dns_packet_bytes bytes } else { None }
  }
  None -> { None }
  }
}
