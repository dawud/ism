module DNS.Security.Context

type supported_alg =
  | AES128_GCM
  | CHACHA20_POLY1305

(* The context records the algorithm and key state. It supplies no thread safety guarantee. *)
type crypto_context = {
  algo: supported_alg;
  static_secret: FStar.Bytes.bytes; // The server's private key
  epoch: FStar.UInt32.t;        // Tracks key rotations in QUIC
  is_handshake_complete: bool;
}
