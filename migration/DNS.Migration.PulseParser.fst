module DNS.Migration.PulseParser
#lang-pulse

open Pulse.Lib.Pervasives
open Pulse.Lib.Array
module A = Pulse.Lib.Array
module R = Pulse.Lib.Reference
module G = FStar.Ghost
module S = FStar.Seq
module U8 = FStar.UInt8
module U32 = FStar.UInt32
module SZ = FStar.SizeT
module P = DNS.Protocol.ParserModel

fn read_range (buf:A.array U8.t) (pos stop:U32.t) (#s:G.erased (S.seq U8.t))
requires A.pts_to buf s ** pure (U32.v pos <= U32.v stop /\ U32.v stop <= S.length s)
returns bytes:list U8.t
ensures A.pts_to buf s ** pure (U32.v pos <= U32.v stop /\ U32.v stop <= S.length s /\
  bytes == P.sequence_bytes s (U32.v pos) (U32.v stop - U32.v pos))
{
  A.pts_to_len buf;
  let mut cursor = stop;
  let mut suffix = Prims.Nil #U8.t;
  while (U32.lt pos !cursor)
  invariant exists* (i:U32.t) (bytes:list U8.t).
    R.pts_to cursor i ** R.pts_to suffix bytes ** A.pts_to buf s **
    pure (U32.v pos <= U32.v i /\ U32.v i <= U32.v stop /\
      bytes == P.sequence_bytes s (U32.v i) (U32.v stop - U32.v i))
  decreases (U32.v !cursor - U32.v pos)
  {
    let i = !cursor;
    let prev = U32.sub i 1ul;
    let byte = buf.(SZ.uint32_to_sizet prev);
    let bytes = !suffix;
    suffix := byte :: bytes;
    cursor := prev;
  };
  !suffix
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
