module DNS.Name

module L = FStar.List.Tot
module LP = FStar.List.Tot.Properties
module LPP = FStar.List.Pure.Properties

private let rec byte_length_from (count:nat) (bytes:list FStar.UInt8.t)
  : Tot (n:nat{n == count + L.length bytes}) (decreases bytes) =
  match bytes with
  | [] -> count
  | _ :: tail -> byte_length_from (count + 1) tail

let byte_length (bytes:list FStar.UInt8.t) : n:nat{n == L.length bytes} =
  byte_length_from 0 bytes

private let rec split_bytes_from (n:nat) (bytes reversed:list FStar.UInt8.t)
  : Tot (out:(list FStar.UInt8.t & list FStar.UInt8.t){
      let prefix, suffix = L.splitAt n bytes in
      out == (L.rev_acc reversed prefix, suffix)}) (decreases bytes) =
  if n = 0 then (L.rev reversed, bytes)
  else match bytes with
    | [] -> (L.rev reversed, [])
    | byte :: tail -> split_bytes_from (n - 1) tail (byte :: reversed)

let split_bytes (n:nat) (bytes:list FStar.UInt8.t)
  : out:(list FStar.UInt8.t & list FStar.UInt8.t){out == L.splitAt n bytes} =
  split_bytes_from n bytes []

(* A label is a list of bytes with length between 1 and 63 *)
type label = l:list FStar.UInt8.t{L.length l >= 1 && L.length l <= 63}

(* A QNAME is logically a list of labels. 
   Termination is guaranteed because the list is finite. *)
type qname = list label

(* DNS names keep wire/presentation order and spelling. Only comparisons fold
   ASCII letters; arbitrary label octets are preserved. *)
let fold_ascii (b:FStar.UInt8.t) : FStar.UInt8.t =
  if FStar.UInt8.v b >= 65 && FStar.UInt8.v b <= 90 then
    FStar.UInt8.uint_to_t (FStar.UInt8.v b + 32)
  else b

let rec canonical_bytes (bs:list FStar.UInt8.t)
  : Tot (out:list FStar.UInt8.t{L.length out == L.length bs}) =
  match bs with
  | [] -> []
  | b :: rest -> fold_ascii b :: canonical_bytes rest

let canonical_label (l:label) : label = canonical_bytes l
let rec canonical_name (name:qname) : Tot qname =
  match name with
  | [] -> []
  | l :: rest -> canonical_label l :: canonical_name rest

let label_eq (a:label) (b:label) : bool = canonical_label a = canonical_label b
let qname_eq (a:qname) (b:qname) : bool = canonical_name a = canonical_name b

let lemma_name_equality_reflexive (a:qname) : Lemma (qname_eq a a) = ()
let lemma_name_equality_symmetric (a:qname) (b:qname)
  : Lemma (qname_eq a b == qname_eq b a) = ()
let lemma_name_equality_transitive (a:qname) (b:qname) (c:qname)
  : Lemma (requires (qname_eq a b /\ qname_eq b c))
          (ensures (qname_eq a c)) = ()

(* Traversal keys are deliberately distinct from names used on the wire. *)
type tree_key = | TreeKey of qname
let name_to_tree_key (name:qname) : tree_key = TreeKey (L.rev name)

(* Helper to check if a byte is a pointer (starts with 11) *)
let is_pointer (b: FStar.UInt8.t) : bool =
  FStar.UInt8.v b >= 192

let pointer_offset (hi:FStar.UInt8.t{FStar.UInt8.v hi >= 192}) (lo:FStar.UInt8.t) : nat =
  let hi_part = FStar.UInt8.v hi - 192 in
  FStar.Int.mul #64 hi_part 256 + FStar.UInt8.v lo

val suffix_at :
  offset:nat ->
  input:list FStar.UInt8.t ->
  Tot (option (list FStar.UInt8.t)) (decreases offset)

let rec suffix_at offset input =
  if offset = 0 then
    Some input
  else
    match input with
    | [] -> None
    | _ :: tl -> suffix_at (offset - 1) tl

let take_label (len:nat{len >= 1 && len <= 63}) (rest:list FStar.UInt8.t{L.length rest >= len})
  : ((lbl:label{L.length lbl == len}) & list FStar.UInt8.t)
  =
  let (l_list, next_input) = split_bytes len rest in
  LPP.splitAt_length len rest;
  (l_list, next_input)

let rec dns_name_length (l: qname) : nat =
  match l with
  | [] -> 1
  | hd :: tl -> byte_length hd + 1 + dns_name_length tl

type parsed_qname (remaining:nat) = ((name:qname{dns_name_length name <= remaining}) & list FStar.UInt8.t)

(* EverParse-style combinator for a compressed name *)
val parse_qname_bounded (fuel: nat) (remaining:nat) (input: list FStar.UInt8.t) :
  Tot (option (parsed_qname remaining)) (decreases fuel)

let rec parse_qname_bounded fuel remaining input =
  if fuel = 0 then 
    None (* Pointer loop or excessive recursion detected *)
  else
    match input with
    | [] -> None
    | b :: rest ->
        if b = 0uy then
          if remaining >= 1 then Some ([], rest) else None (* End of name *)
        else if is_pointer b then
          None 
        else
          (* Normal label: b is the length *)
          let len = FStar.UInt8.v b in
          if len < 1 || len > 63 then
            None 
          else if byte_length rest < len then
            None
          else if len + 1 >= remaining then
            None
          else
            let (l, next_input) = take_label len rest in
            match parse_qname_bounded (fuel - 1) (remaining - (len + 1)) next_input with
            | Some (tl, final_input) -> Some (l :: tl, final_input)
            | None -> None

val parse_qname (fuel: nat) (input: list FStar.UInt8.t) :
  Tot (option (qname & list FStar.UInt8.t)) (decreases fuel)

let parse_qname fuel input =
  match parse_qname_bounded fuel 255 input with
  | Some (name, rest) -> Some (name, rest)
  | None -> None

(* A structural pass records only label/root/pointer boundaries reached while
   walking DNS name fields. It never searches for name-shaped bytes in payloads.
   Pointer resolution below checks membership and strictly decreases its limit. *)
let wire_u16 (hi:FStar.UInt8.t) (lo:FStar.UInt8.t) : nat =
  FStar.Int.mul #64 (FStar.UInt8.v hi) 256 + FStar.UInt8.v lo

private noextract let rec scan_wire_name_model (fuel:nat) (pos:nat) (input:list FStar.UInt8.t)
  : Tot (out:option (list nat & nat & list FStar.UInt8.t){
      match out with
      | None -> True
      | Some (_, next, rest) -> next + L.length rest == pos + L.length input}) (decreases fuel) =
  if fuel = 0 then None else
  match input with
  | [] -> None
  | b :: rest ->
      if b = 0uy then Some ([pos], pos + 1, rest)
      else if is_pointer b then
        (match rest with
         | _ :: tail -> Some ([pos], pos + 2, tail)
         | _ -> None)
      else if FStar.UInt8.v b > 63 || byte_length rest < FStar.UInt8.v b then None
      else
        let _ = LPP.splitAt_length (FStar.UInt8.v b) rest in
        let (_, tail) = split_bytes (FStar.UInt8.v b) rest in
        match scan_wire_name_model (fuel - 1) (pos + 1 + FStar.UInt8.v b) tail with
        | Some (offsets, next, remaining) -> Some (pos :: offsets, next, remaining)
        | None -> None

(* The model uses a separate payload list. The executable scan keeps the end position and the original tail. *)
let rec skip_bytes (n:nat) (input:list FStar.UInt8.t{n <= L.length input})
  : Tot (tail:list FStar.UInt8.t{tail == snd (L.splitAt n input)}) (decreases n) =
  if n = 0 then input else
  match input with
  | _ :: rest -> skip_bytes (n - 1) rest

let rec lemma_skip_window (n:nat) (size:nat{n <= size})
  (input:list FStar.UInt8.t{size <= L.length input})
  : Lemma (ensures (fst (L.splitAt (size - n) (skip_bytes n input)) ==
                     snd (L.splitAt n (fst (L.splitAt size input)))))
    (decreases n) =
  if n = 0 then () else
  match input with
  | _ :: rest -> lemma_skip_window (n - 1) (size - 1) rest

private let rec scan_wire_name_until (fuel pos limit:nat)
  (input:list FStar.UInt8.t{limit <= pos + L.length input})
  : Tot (out:option (list nat & nat & list FStar.UInt8.t){
      match out with
      | None -> True
      | Some (_, next, rest) -> limit <= next + L.length rest}) (decreases fuel) =
  if fuel = 0 || pos >= limit then None else
  match input with
  | [] -> None
  | b :: rest ->
      if b = 0uy then Some ([pos], pos + 1, rest)
      else if is_pointer b then
        (match rest with
         | _ :: tail -> if pos + 2 <= limit then Some ([pos], pos + 2, tail) else None
         | _ -> None)
      else
        let len = FStar.UInt8.v b in
        if len > 63 || pos + 1 + len > limit then None
        else
          let _ = LPP.splitAt_length len rest in
          let tail = skip_bytes len rest in
          match scan_wire_name_until (fuel - 1) (pos + 1 + len) limit tail with
          | Some (offsets, next, remaining) -> Some (pos :: offsets, next, remaining)
          | None -> None

private let rec lemma_skip_prefix (n:nat) (bytes:list FStar.UInt8.t{n <= L.length bytes})
  (later:list FStar.UInt8.t)
  : Lemma (ensures (snd (L.splitAt n (L.append bytes later)) == L.append (snd (L.splitAt n bytes)) later))
    (decreases n) =
  if n = 0 then () else
  match bytes with
  | _ :: rest -> lemma_skip_prefix (n - 1) rest later

private let rec lemma_scan_window (fuel pos:nat) (bytes later:list FStar.UInt8.t)
  : Lemma (ensures (
      (let _ = LP.append_length bytes later in
       scan_wire_name_until fuel pos (pos + L.length bytes) (L.append bytes later)) ==
        (match scan_wire_name_model fuel pos bytes with
         | None -> None
         | Some (offsets, next, rest) -> Some (offsets, next, L.append rest later))))
    (decreases fuel) =
  LP.append_length bytes later;
  if fuel = 0 then () else
  match bytes with
  | [] -> ()
  | b :: rest ->
      if b = 0uy then ()
      else if is_pointer b then (match rest with | [] -> () | _ :: _ -> ())
      else
        let len = FStar.UInt8.v b in
        if len > 63 || L.length rest < len then () else
        let _ = LP.append_length rest later in
        let _ = lemma_skip_prefix len rest later in
        let _ = LPP.splitAt_length len rest in
        let tail = snd (L.splitAt len rest) in
        let _ = lemma_scan_window (fuel - 1) (pos + 1 + len) tail later in
        match scan_wire_name_model (fuel - 1) (pos + 1 + len) tail with
        | None -> ()
        | Some _ -> ()

private let lemma_scan_full (fuel pos:nat) (input:list FStar.UInt8.t)
  : Lemma (scan_wire_name_until fuel pos (pos + L.length input) input == scan_wire_name_model fuel pos input) =
  lemma_scan_window fuel pos input [];
  LP.append_l_nil input;
  match scan_wire_name_model fuel pos input with
  | None -> ()
  | Some (_, _, rest) -> LP.append_l_nil rest

let scan_wire_name (fuel pos:nat) (input:list FStar.UInt8.t)
  : out:option (list nat & nat & list FStar.UInt8.t){out == scan_wire_name_model fuel pos input} =
  lemma_scan_full fuel pos input;
  scan_wire_name_until fuel pos (pos + byte_length input) input

private noextract let rdata_name_offsets_model (rtype:nat) (pos:nat) (payload:list FStar.UInt8.t) : list nat =
  let start = if rtype = 15 then 2 else if rtype = 33 then 6 else 0 in
  if rtype = 2 || rtype = 5 || rtype = 12 || rtype = 15 || rtype = 33 || rtype = 6 then
    match suffix_at start payload with
    | None -> []
    | Some name_bytes ->
        (match scan_wire_name_model 128 (pos + start) name_bytes with
         | None -> []
         | Some (first, next, rest) ->
             if rtype = 6 then
               (match scan_wire_name_model 128 next rest with
                | Some (second, _, timers) ->
                    if byte_length timers = 20 then L.append first second else []
                | None -> [])
             else if byte_length rest = 0 then first else [])
  else []

private let rec lemma_skip_suffix (n:nat) (bytes:list FStar.UInt8.t)
  : Lemma (ensures (suffix_at n bytes ==
      (if n <= L.length bytes then Some (snd (L.splitAt n bytes)) else None)))
    (decreases n) =
  if n = 0 then () else
  match bytes with
  | [] -> ()
  | _ :: rest -> lemma_skip_suffix (n - 1) rest

private let rdata_window (rtype pos size:nat) (body:list FStar.UInt8.t{size <= L.length body}) : list nat =
  let start = if rtype = 15 then 2 else if rtype = 33 then 6 else 0 in
  if start > size then [] else
  if rtype = 2 || rtype = 5 || rtype = 12 || rtype = 15 || rtype = 33 || rtype = 6 then
    let limit = pos + size in
    let _ = LPP.splitAt_length start body in
    match scan_wire_name_until 128 (pos + start) limit (skip_bytes start body) with
    | None -> []
    | Some (first, next, rest) ->
        if rtype = 6 then
          (match scan_wire_name_until 128 next limit rest with
           | Some (second, stop, _) ->
               if stop + 20 = limit then L.append first second else []
           | None -> [])
        else if next = limit then first else []
  else []

private let lemma_rdata_window (rtype pos:nat) (payload later:list FStar.UInt8.t)
  : Lemma (ensures (
      (let _ = LP.append_length payload later in
       rdata_window rtype pos (L.length payload) (L.append payload later)) ==
         rdata_name_offsets_model rtype pos payload)) =
  let start = if rtype = 15 then 2 else if rtype = 33 then 6 else 0 in
  LP.append_length payload later;
  lemma_skip_suffix start payload;
  if not (rtype = 2 || rtype = 5 || rtype = 12 || rtype = 15 || rtype = 33 || rtype = 6) then () else
  if start > L.length payload then () else
  let _ = lemma_skip_prefix start payload later in
  let _ = LPP.splitAt_length start payload in
  let bytes = snd (L.splitAt start payload) in
  let _ = lemma_scan_window 128 (pos + start) bytes later in
  let _ = assert (suffix_at start payload == Some bytes) in
  let _ = assert (skip_bytes start (L.append payload later) == L.append bytes later) in
  let _ = assert (pos + start + L.length bytes == pos + L.length payload) in
  match scan_wire_name_model 128 (pos + start) bytes with
  | None -> assert (rdata_window rtype pos (L.length payload) (L.append payload later) == [])
  | Some (first, next, rest) ->
      let _ = assert (next + L.length rest == pos + L.length payload) in
      let _ = LP.append_length bytes later in
      let _ = assert (scan_wire_name_until 128 (pos + start) (pos + L.length payload)
         (L.append bytes later) == Some (first,next,L.append rest later)) in
      if rtype <> 6 then (if next = pos + L.length payload then () else ()) else
      let _ = lemma_scan_window 128 next rest later in
      match scan_wire_name_model 128 next rest with
      | None -> ()
      | Some (second, stop, timers) ->
          assert (stop + L.length timers == pos + L.length payload);
          if L.length timers = 20 then () else ()

let rdata_name_offsets (rtype pos:nat) (payload:list FStar.UInt8.t)
  : out:list nat{out == rdata_name_offsets_model rtype pos payload} =
  lemma_rdata_window rtype pos payload [];
  LP.append_l_nil payload;
  rdata_window rtype pos (byte_length payload) payload

private let rdata_offsets_until (rtype pos size:nat) (body:list FStar.UInt8.t{size <= L.length body})
  : out:list nat{out == rdata_name_offsets_model rtype pos (fst (L.splitAt size body))} =
  LPP.lemma_splitAt_append size body;
  LPP.splitAt_length size body;
  lemma_rdata_window rtype pos (fst (L.splitAt size body)) (snd (L.splitAt size body));
  rdata_window rtype pos size body

private noextract let rec scan_wire_records_model (count:nat) (pos:nat) (input:list FStar.UInt8.t)
  : Tot (option (list nat)) (decreases count) =
  if count = 0 then (if byte_length input = 0 then Some [] else None) else
  match scan_wire_name_model 128 pos input with
  | None -> None
  | Some (owner, header_pos, rest) ->
      (match rest with
       | th :: tl :: _ :: _ :: _ :: _ :: _ :: _ :: lh :: ll :: body ->
           let size = wire_u16 lh ll in
           if byte_length body < size then None else
           let (payload, tail) = split_bytes size body in
           let data_pos = header_pos + 10 in
           (match scan_wire_records_model (count - 1) (data_pos + size) tail with
            | None -> None
            | Some later -> Some (L.append owner
                (L.append (rdata_name_offsets_model (wire_u16 th tl) data_pos payload) later)))
       | _ -> None)

let rec scan_wire_records (count:nat) (pos:nat) (input:list FStar.UInt8.t)
  : Tot (out:option (list nat){out == scan_wire_records_model count pos input}) (decreases count) =
  if count = 0 then (if byte_length input = 0 then Some [] else None) else
  match scan_wire_name 128 pos input with
  | None -> None
  | Some (owner, header_pos, rest) ->
      (match rest with
       | th :: tl :: _ :: _ :: _ :: _ :: _ :: _ :: lh :: ll :: body ->
           let size = wire_u16 lh ll in
           if byte_length body < size then None else
           let tail = skip_bytes size body in
           let data_pos = header_pos + 10 in
           (match scan_wire_records (count - 1) (data_pos + size) tail with
            | None -> None
            | Some later -> Some (L.append owner
                (L.append (rdata_offsets_until (wire_u16 th tl) data_pos size body) later)))
       | _ -> None)

private noextract let rec scan_wire_questions_model (count:nat) (records:nat) (pos:nat) (input:list FStar.UInt8.t)
  : Tot (option (list nat)) (decreases count) =
  if count = 0 then scan_wire_records_model records pos input else
  match scan_wire_name_model 128 pos input with
  | None -> None
  | Some (offsets, next, rest) ->
      (match rest with
       | _ :: _ :: _ :: _ :: tail ->
           (match scan_wire_questions_model (count - 1) records (next + 4) tail with
            | Some later -> Some (L.append offsets later)
            | None -> None)
       | _ -> None)

private noextract let message_name_offsets_model (original:list FStar.UInt8.t) : list nat =
  match original with
  | _ :: _ :: _ :: _ :: qh :: ql :: ah :: al :: nh :: nl :: rh :: rl :: rest ->
      (match scan_wire_questions_model (wire_u16 qh ql)
          (wire_u16 ah al + wire_u16 nh nl + wire_u16 rh rl) 12 rest with
       | Some offsets -> offsets
       | None -> [])
  | _ -> []

let rec scan_wire_questions (count:nat) (records:nat) (pos:nat) (input:list FStar.UInt8.t)
  : Tot (out:option (list nat){out == scan_wire_questions_model count records pos input}) (decreases count) =
  if count = 0 then scan_wire_records records pos input else
  match scan_wire_name 128 pos input with
  | None -> None
  | Some (offsets, next, rest) ->
      (match rest with
       | _ :: _ :: _ :: _ :: tail ->
           (match scan_wire_questions (count - 1) records (next + 4) tail with
            | Some later -> Some (L.append offsets later)
            | None -> None)
       | _ -> None)

let message_name_offsets (original:list FStar.UInt8.t)
  : out:list nat{out == message_name_offsets_model original} =
  match original with
  | _ :: _ :: _ :: _ :: qh :: ql :: ah :: al :: nh :: nl :: rh :: rl :: rest ->
      (match scan_wire_questions (wire_u16 qh ql)
          (wire_u16 ah al + wire_u16 nh nl + wire_u16 rh rl) 12 rest with
       | Some offsets -> offsets
       | None -> [])
  | _ -> []

let valid_pointer_target (known:list nat) (limit:nat) (target:nat) : bool =
  target >= 12 && target < limit && L.mem target known

let lemma_pointer_target_is_name (known:list nat) (limit:nat) (target:nat)
  : Lemma (requires (valid_pointer_target known limit target))
          (ensures (target >= 12 /\ target < limit /\ L.mem target known)) = ()

val parse_qname_compressed_bounded :
  fuel:nat ->
  remaining:nat ->
  original:list FStar.UInt8.t ->
  known_offsets:list nat ->
  pointer_limit:nat ->
  input:list FStar.UInt8.t ->
  Tot (option (parsed_qname remaining)) (decreases fuel)

let rec parse_qname_compressed_bounded fuel remaining original known_offsets pointer_limit input =
  if fuel = 0 then
    None
  else
    match input with
    | [] -> None
    | b :: rest ->
        if b = 0uy then
          if remaining >= 1 then Some ([], rest) else None
        else if is_pointer b then
          begin match rest with
          | lo :: tail ->
              let offset = pointer_offset b lo in
              if not (valid_pointer_target known_offsets pointer_limit offset) then
                None
              else
                begin match suffix_at offset original with
                | None -> None
                | Some target ->
                    begin match parse_qname_compressed_bounded
                            (fuel - 1)
                            remaining
                            original
                            known_offsets
                            offset
                            target with
                    | Some (name, _) ->
                        if dns_name_length name <= remaining then
                          Some (name, tail)
                        else
                          None
                    | None -> None
                    end
                end
          | [] -> None
          end
        else
          let len = FStar.UInt8.v b in
          if len < 1 || len > 63 then
            None
          else if byte_length rest < len then
            None
          else if len + 1 >= remaining then
            None
          else
            let (l, next_input) = take_label len rest in
            match parse_qname_compressed_bounded
                    (fuel - 1)
                    (remaining - (len + 1))
                    original
                    known_offsets
                    pointer_limit
                    next_input with
            | Some (tl, final_input) -> Some (l :: tl, final_input)
            | None -> None

private let rec lemma_compressed_wire_length (fuel:nat) (remaining:nat{remaining > 0})
  (original:list FStar.UInt8.t) (known:list nat) (limit:nat) (input:list FStar.UInt8.t)
  : Lemma (ensures (match parse_qname_compressed_bounded fuel remaining original known limit input with
      | None -> True
      | Some (_, rest) -> L.length input <= remaining + 1 + L.length rest))
    (decreases fuel) =
  if fuel = 0 then () else
  match input with
  | [] -> ()
  | b :: rest ->
      if b = 0uy then ()
      else if is_pointer b then (match rest with | [] -> () | _ :: _ -> ())
      else
        let len = FStar.UInt8.v b in
        if len < 1 || len > 63 || L.length rest < len || len + 1 >= remaining then () else
        let (_, tail) = take_label len rest in
        LPP.splitAt_length len rest;
        lemma_compressed_wire_length (fuel - 1) (remaining - (len + 1)) original known limit tail

val parse_qname_compressed :
  fuel:nat ->
  original:list FStar.UInt8.t ->
  pointer_limit:nat ->
  input:list FStar.UInt8.t ->
  Tot (out:option (qname & list FStar.UInt8.t){
    match out with
    | None -> True
    | Some (_, rest) -> L.length input <= 256 + L.length rest}) (decreases fuel)

let parse_qname_compressed fuel original pointer_limit input =
  let known = message_name_offsets original in
  lemma_compressed_wire_length fuel 255 original known pointer_limit input;
  match parse_qname_compressed_bounded fuel 255 original known pointer_limit input with
  | Some (name, rest) -> Some (name, rest)
  | None -> None

(* --- Safety and Termination Proofs --- *)

let lemma_parse_qname_empty_input (fuel: nat) :
  Lemma (requires (fuel > 0))
        (ensures (parse_qname fuel [] == None))
  = ()

val lemma_parse_qname_bounded_consumption :
  fuel:nat ->
  remaining:nat ->
  input:list FStar.UInt8.t ->
  Lemma (ensures (match parse_qname_bounded fuel remaining input with
                  | Some (_, rest) -> L.length rest < L.length input
                  | None -> True))
        (decreases fuel)

let rec lemma_parse_qname_bounded_consumption fuel remaining input =
  if fuel = 0 then ()
  else match input with
  | [] -> ()
  | b :: rest ->
      if b = 0uy then ()
      else if is_pointer b then ()
      else
        let len = FStar.UInt8.v b in
        if len < 1 || len > 63 then ()
        else if L.length rest < len then ()
        else if len + 1 >= remaining then ()
        else
          let (_, next_input) = take_label len rest in
          LPP.splitAt_length len rest;
          lemma_parse_qname_bounded_consumption (fuel - 1) (remaining - (len + 1)) next_input

let lemma_parse_qname_consumption (fuel: nat) (input: list FStar.UInt8.t) :
  Lemma (ensures (match parse_qname fuel input with
                  | Some (_, rest) -> L.length rest < L.length input
                  | None -> True))
  =
  lemma_parse_qname_bounded_consumption fuel 255 input

val lemma_parser_rejecting : fuel:nat -> input:list FStar.UInt8.t -> 
  Lemma (ensures (match parse_qname fuel input with
                  | Some (name, _) -> dns_name_length name <= 255
                  | None -> True))
let lemma_parser_rejecting fuel input =
  ()
