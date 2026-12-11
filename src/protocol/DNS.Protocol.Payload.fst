module DNS.Protocol.Payload

module L = FStar.List.Tot

irreducible
let bytes_of_payload (len:FStar.UInt32.t)
  (data:list FStar.UInt8.t{L.length data == FStar.UInt32.v len})
  : b:FStar.Bytes.lbytes (FStar.UInt32.v len){
      b == FStar.Bytes.init len (fun i -> L.index data (FStar.UInt32.v i)) /\
      (forall (i:nat{i < L.length data}). FStar.Bytes.index b i == L.index data i)} =
  FStar.Bytes.init len (fun i -> L.index data (FStar.UInt32.v i))
