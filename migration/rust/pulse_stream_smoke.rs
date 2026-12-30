#[allow(dead_code)]
#[path = "dns/migration_pulsestreamrust.rs"]
mod stream;

use stream::stream_phase::{self as Phase, *};

const CAPACITY: usize = 65535;
const UNTOUCHED: u8 = 0x79;

fn check(result: stream::result, id: u64, phase: Phase, code: u8) {
    assert_eq!(result.stream_id, id);
    assert!(result.phase == phase);
    assert_eq!(result.code, code);
}

fn data(id: u64, phase: Phase, message: &mut [u8], fragment: &[u8]) -> stream::result {
    assert!(message.len() >= CAPACITY);
    let len = u32::try_from(fragment.len()).unwrap();
    stream::dispatch_data(id, phase, message, fragment, len)
}

#[test]
fn every_split_of_minimum_frame() {
    let query = [0, 12, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
    for split in 0..=query.len() {
        let mut message = vec![UNTOUCHED; CAPACITY];
        let first = data(7, ReadingLength, &mut message, &query[..split]);
        let (phase, code) = match split {
            0 => (ReadingLength, 0),
            1 => (ReadingLengthHigh { _0: 0 }, 0),
            14 => (AwaitingFin { _0: 12 }, 4),
            _ => (
                ReadingMessage {
                    expected: 12,
                    current: (split - 2) as u32,
                },
                1,
            ),
        };
        check(first, 7, phase, code);
        let copied = split.saturating_sub(2);
        assert_eq!(&message[..copied], &query[2..2 + copied]);
        assert!(message[copied..].iter().all(|&b| b == UNTOUCHED));
        if split < query.len() {
            check(stream::dispatch_fin(7, first.phase, &message), 7, Done, 3);
        }
        let last = data(7, first.phase, &mut message, &query[split..]);
        check(last, 7, AwaitingFin { _0: 12 }, 4);
        assert_eq!(&message[..12], &query[2..]);
        assert!(message[12..].iter().all(|&b| b == UNTOUCHED));
        let fin = stream::dispatch_fin(7, last.phase, &message);
        check(fin, 7, Processing { _0: 12 }, 2);
        check(
            stream::dispatch_fin(7, fin.phase, &message),
            7,
            fin.phase,
            2,
        );
        check(data(7, last.phase, &mut message, &[1]), 7, Done, 3);
        check(data(7, fin.phase, &mut message, &[1]), 7, Done, 3);
        assert_eq!(&message[..12], &query[2..]);
    }
}

#[test]
fn split_prefix_and_dns_id_across_fragments() {
    for id in [[0, 0], [1, 0], [0, 1]] {
        let mut message = vec![UNTOUCHED; CAPACITY];
        let first = stream::dispatch_data(9, ReadingLength, &mut message, &[1, 255], 1);
        check(first, 9, ReadingLengthHigh { _0: 1 }, 0);
        let empty = data(9, first.phase, &mut message, &[]);
        check(empty, 9, first.phase, 0);
        let high = data(9, empty.phase, &mut message, &[2, id[0]]);
        check(
            high,
            9,
            ReadingMessage {
                expected: 258,
                current: 1,
            },
            1,
        );
        let mut rest = [0x55; 257];
        rest[0] = id[1];
        let last = data(9, high.phase, &mut message, &rest);
        check(last, 9, AwaitingFin { _0: 258 }, 4);
        assert_eq!(&message[..2], &id);
        assert_eq!(&message[2..258], &rest[1..]);
        assert!(message[258..].iter().all(|&b| b == UNTOUCHED));
        let fin = stream::dispatch_fin(9, last.phase, &message);
        if id == [0, 0] {
            check(fin, 9, Processing { _0: 258 }, 2);
        } else {
            check(fin, 9, Done, 3);
        }
    }
}

#[test]
fn fin_reads_both_dns_id_bytes() {
    for id in 0..=u16::MAX {
        let bytes = id.to_be_bytes();
        for phase in [AwaitingFin { _0: 12 }, Processing { _0: 12 }] {
            let fin = stream::dispatch_fin(0, phase, &bytes);
            if id == 0 {
                check(fin, 0, Processing { _0: 12 }, 2);
            } else {
                check(fin, 0, Done, 3);
            }
        }
    }
}

#[test]
fn maximum_frame_and_excess_byte() {
    let mut frame: Vec<u8> = (0..CAPACITY + 3).map(|i| i as u8).collect();
    frame[..4].copy_from_slice(&[255, 255, 0, 0]);
    for split in [0, 1, 2, 32768, CAPACITY + 1] {
        for extra in [0, 1] {
            let mut storage = vec![UNTOUCHED; CAPACITY + 2];
            let message = &mut storage[1..=CAPACITY];
            let first = data(u64::MAX, ReadingLength, message, &frame[..split]);
            let len = u32::try_from(CAPACITY + 2 + extra - split).unwrap();
            let last = stream::dispatch_data(u64::MAX, first.phase, message, &frame[split..], len);
            assert_eq!(message, &frame[2..CAPACITY + 2]);
            let fin = stream::dispatch_fin(u64::MAX, last.phase, message);
            if extra == 0 {
                check(last, u64::MAX, AwaitingFin { _0: 65535 }, 4);
                check(fin, u64::MAX, Processing { _0: 65535 }, 2);
            } else {
                check(last, u64::MAX, Done, 3);
                check(fin, u64::MAX, Done, 3);
            }
            assert_eq!((storage[0], storage[CAPACITY + 1]), (UNTOUCHED, UNTOUCHED));
        }
    }
}

#[test]
fn rejection_preserves_the_bounded_copy() {
    let mut message = vec![UNTOUCHED; CAPACITY];
    let overlong = [0, 3, 0xaa, 0xbb, 0xcc, 0xdd];
    check(data(1, ReadingLength, &mut message, &overlong), 1, Done, 3);
    assert_eq!(&message[..3], &overlong[2..5]);
    assert!(message[3..].iter().all(|&b| b == UNTOUCHED));

    let body = ReadingMessage {
        expected: 12,
        current: 11,
    };
    check(data(1, body, &mut message, &[5, 6]), 1, Done, 3);
    let mut expected = vec![UNTOUCHED; CAPACITY];
    expected[..3].copy_from_slice(&overlong[2..5]);
    expected[11] = 5;
    for phase in [
        Done,
        ReadingMessage {
            expected: 12,
            current: u32::MAX,
        },
    ] {
        check(data(1, phase, &mut message, &[7]), 1, Done, 3);
    }
    assert_eq!(message, expected);
}

#[test]
fn separate_fin_does_not_inject_an_empty_fragment() {
    let mut message = vec![0; CAPACITY];
    let phase = ReadingMessage {
        expected: 12,
        current: 12,
    };
    check(stream::dispatch_fin(8, phase, &message), 8, Done, 3);
    check(
        data(8, phase, &mut message, &[]),
        8,
        AwaitingFin { _0: 12 },
        4,
    );
    check(
        stream::dispatch_fin(8, AwaitingFin { _0: 0 }, &message),
        8,
        Processing { _0: 0 },
        2,
    );
}
