module DNS.Recursive.CacheModel.Tests

open DNS.Protocol
module M = DNS.Recursive.CacheModel
module B = DNS.Recursive.Security
module U32 = FStar.UInt32

let answer : resource_record =
  { B.in_bailiwick_answer with
    rdlen = 4us;
    rdata = FStar.Bytes.init 4ul (fun i -> FStar.List.Tot.index [127uy; 0uy; 0uy; 1uy] (U32.v i)) }

let policy () : Lemma (
  M.can_add 2ul B.www_example_com B.example_com answer /\
  not (M.can_add 2ul B.www_example_com B.example_net answer) /\
  not (M.can_add 2ul B.www_example_com B.example_com B.in_bailiwick_answer) /\
  not (M.can_add 0ul B.www_example_com B.example_com answer)) =
  assert_norm (M.can_add 2ul B.www_example_com B.example_com answer == true);
  assert_norm (M.can_add 2ul B.www_example_com B.example_net answer == false);
  assert_norm (M.can_add 2ul B.www_example_com B.example_com B.in_bailiwick_answer == false)

let uppercase : DNS.Name.qname = [[0x57uy; 0x57uy; 0x57uy]; B.label_example; B.label_com]

let ages () : Lemma (
  M.cached_value (M.new_entry answer 10UL) uppercase 20UL == Some { answer with ttl = 50ul } /\
  M.cached_value (M.new_entry answer 10UL) B.www_example_com 70UL == None) =
  assert_norm (DNS.Name.qname_eq B.www_example_com uppercase == true);
  DNS.Name.lemma_name_equality_reflexive B.www_example_com

let boundaries () : Lemma True =
  let entry = M.new_entry answer 18446744073709551613UL in
  DNS.Name.lemma_name_equality_reflexive B.www_example_com;
  assert (entry.ce_expiry == 18446744073709551615UL);
  M.lookup_new_entry answer 18446744073709551613UL B.www_example_com 18446744073709551614UL;
  assert (M.cached_value entry B.www_example_com 18446744073709551614UL == Some { answer with ttl = 1ul });
  assert (M.cached_value entry B.www_example_com 18446744073709551615UL == None);
  assert (M.cached_value (M.new_entry {answer with ttl = 0ul} 10UL) B.www_example_com 10UL == None);
  M.lookup_new_entry answer 10UL B.www_example_com 5UL;
  assert (M.cached_value (M.new_entry answer 10UL) B.www_example_com 5UL == Some answer);
  assert_norm (M.cached_value (M.new_entry answer 10UL) B.bank_com 20UL == None)

let read_back (before after:M.slots) : Lemma
  (requires (M.insertion before 2ul B.www_example_com B.example_com answer 10UL true after))
  (ensures (M.lookup after 2ul uppercase 20UL == Some {answer with ttl = 50ul} /\
    M.lookup after 2ul B.www_example_com 70UL == None)) =
  ages ();
  assert (FStar.Seq.index after 0 == Some (M.new_entry answer 10UL))
