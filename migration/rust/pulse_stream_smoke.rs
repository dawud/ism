use pulse_stream::{
    self as stream, Dispatch, DispatchError, Phase, Phase::*, MESSAGE_CAPACITY as CAPACITY,
};

const UNTOUCHED: u8 = 0x79;

fn check(result: Dispatch, id: u64, phase: Phase, code: u8) {
    assert_eq!(result.stream_id, id);
    assert_eq!(result.phase, phase);
    assert_eq!(result.code, code);
}

fn data(id: u64, phase: Phase, message: &mut [u8], fragment: &[u8]) -> Dispatch {
    let len = u32::try_from(fragment.len()).unwrap();
    stream::dispatch_data(id, phase, message, fragment, len).unwrap()
}

#[test]
fn every_split_of_minimum_frame() {
    let query = [0, 12, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
    for split in 0..=query.len() {
        let mut message = vec![UNTOUCHED; CAPACITY];
        let first = data(7, ReadingLength, &mut message, &query[..split]);
        let (phase, code) = match split {
            0 => (ReadingLength, 0),
            1 => (ReadingLengthHigh(0), 0),
            14 => (AwaitingFin(12), 4),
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
            check(
                stream::dispatch_fin(7, first.phase, &message).unwrap(),
                7,
                Done,
                3,
            );
        }
        let last = data(7, first.phase, &mut message, &query[split..]);
        check(last, 7, AwaitingFin(12), 4);
        assert_eq!(&message[..12], &query[2..]);
        assert!(message[12..].iter().all(|&b| b == UNTOUCHED));
        let fin = stream::dispatch_fin(7, last.phase, &message).unwrap();
        check(fin, 7, Processing(12), 2);
        check(
            stream::dispatch_fin(7, fin.phase, &message).unwrap(),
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
        let first = stream::dispatch_data(9, ReadingLength, &mut message, &[1, 255], 1).unwrap();
        check(first, 9, ReadingLengthHigh(1), 0);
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
        check(last, 9, AwaitingFin(258), 4);
        assert_eq!(&message[..2], &id);
        assert_eq!(&message[2..258], &rest[1..]);
        assert!(message[258..].iter().all(|&b| b == UNTOUCHED));
        let fin = stream::dispatch_fin(9, last.phase, &message).unwrap();
        if id == [0, 0] {
            check(fin, 9, Processing(258), 2);
        } else {
            check(fin, 9, Done, 3);
        }
    }
}

#[test]
fn fin_reads_both_dns_id_bytes() {
    for id in 0..=u16::MAX {
        let bytes = id.to_be_bytes();
        for phase in [AwaitingFin(12), Processing(12)] {
            let fin = stream::dispatch_fin(0, phase, &bytes).unwrap();
            if id == 0 {
                check(fin, 0, Processing(12), 2);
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
            let last = stream::dispatch_data(u64::MAX, first.phase, message, &frame[split..], len)
                .unwrap();
            assert_eq!(message, &frame[2..CAPACITY + 2]);
            let fin = stream::dispatch_fin(u64::MAX, last.phase, message).unwrap();
            if extra == 0 {
                check(last, u64::MAX, AwaitingFin(65535), 4);
                check(fin, u64::MAX, Processing(65535), 2);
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
    check(
        stream::dispatch_fin(8, phase, &message).unwrap(),
        8,
        Done,
        3,
    );
    check(data(8, phase, &mut message, &[]), 8, AwaitingFin(12), 4);
    check(
        stream::dispatch_fin(8, AwaitingFin(0), &message).unwrap(),
        8,
        Processing(0),
        2,
    );
}

#[test]
fn short_message_fails_before_any_copy() {
    assert_eq!(CAPACITY, 65535);
    let mut storage = vec![UNTOUCHED; CAPACITY];
    for size in [0, 1, 2, CAPACITY - 1] {
        let message = &mut storage[..size];
        for len in [0, 3] {
            assert_eq!(
                stream::dispatch_data(7, ReadingLength, message, &[0, 12, 1], len),
                Err(DispatchError::MessageTooShort)
            );
        }
        assert!(storage.iter().all(|&b| b == UNTOUCHED));
    }
    for message in [&[][..], &[0][..]] {
        assert_eq!(
            stream::dispatch_fin(7, AwaitingFin(12), message),
            Err(DispatchError::MessageTooShort)
        );
    }
    check(
        stream::dispatch_fin(7, AwaitingFin(12), &[0, 0]).unwrap(),
        7,
        Processing(12),
        2,
    );
}

#[test]
fn declared_length_must_fit_input_even_in_terminal_states() {
    let mut message = vec![UNTOUCHED; CAPACITY];
    let input = [0, 12, 3];
    for phase in [
        ReadingLength,
        ReadingMessage {
            expected: 12,
            current: 0,
        },
        Done,
    ] {
        for size in 0..=input.len() {
            for len in [size as u32 + 1, u32::MAX] {
                assert_eq!(
                    stream::dispatch_data(7, phase, &mut message, &input[..size], len),
                    Err(DispatchError::InputTooShort)
                );
                assert!(message.iter().all(|&b| b == UNTOUCHED));
            }
        }
    }
}

#[test]
fn expected_length_bound_applies_to_data_and_fin() {
    let mut message = vec![UNTOUCHED; CAPACITY + 1];
    for expected in [65536, u32::MAX] {
        for phase in [
            ReadingMessage {
                expected,
                current: 0,
            },
            AwaitingFin(expected),
            Processing(expected),
        ] {
            assert_eq!(
                stream::dispatch_data(7, phase, &mut message, &[0, 1], 2),
                Err(DispatchError::ExpectedTooLarge)
            );
            assert_eq!(
                stream::dispatch_fin(7, phase, &[0, 0]),
                Err(DispatchError::ExpectedTooLarge)
            );
            assert!(message.iter().all(|&b| b == UNTOUCHED));
        }
    }
    let body = ReadingMessage {
        expected: 65535,
        current: 65534,
    };
    let last = stream::dispatch_data(7, body, &mut message, &[1, 2], 1).unwrap();
    check(last, 7, AwaitingFin(65535), 4);
    assert_eq!(&message[CAPACITY - 1..], &[1, UNTOUCHED]);
    let fin = stream::dispatch_fin(7, last.phase, &[0, 0]).unwrap();
    check(fin, 7, Processing(65535), 2);
    check(data(7, fin.phase, &mut message, &[]), 7, fin.phase, 2);
}

#[test]
fn combined_fin_uses_the_copied_dns_id_and_declared_prefix() {
    let mut frame = [0; 15];
    frame[1] = 12;
    frame[14] = 0xff;
    let mut message = vec![UNTOUCHED; CAPACITY];
    for id in [[0, 0], [1, 0], [0, 1]] {
        frame[2..4].copy_from_slice(&id);
        message.fill(if id == [0, 0] { UNTOUCHED } else { 0 });
        let result =
            stream::dispatch_fragment(7, ReadingLength, &mut message, &frame, 14, true).unwrap();
        if id == [0, 0] {
            check(result, 7, Processing(12), 2);
        } else {
            check(result, 7, Done, 3);
        }
        assert_eq!(&message[..12], &frame[2..14]);
        assert_ne!(message[12], frame[14]);
    }
    let body = ReadingMessage {
        expected: 12,
        current: 12,
    };
    message.fill(0);
    assert_eq!(stream::reject_empty_fin(body), Ok(true));
    let raw = stream::dispatch_fragment(7, body, &mut message, &[], 0, true).unwrap();
    check(raw, 7, Processing(12), 2);
}

#[test]
fn pending_distinguishes_reserved_id_from_protocol_rejection() {
    let input = [0, 12, 0, 0, 0xa5];
    let mut message = vec![UNTOUCHED; CAPACITY];
    let id = u64::MAX;
    let blocked = stream::dispatch_pending(id, id, ReadingLength, &mut message, &input, 5, true);
    assert_eq!(blocked, Ok(None));
    assert!(message.iter().all(|&b| b == UNTOUCHED));
    let other = u64::from(u32::MAX);
    let rejected =
        stream::dispatch_pending(id, other, ReadingLength, &mut message, &input, 5, true);
    check(rejected.unwrap().unwrap(), other, Done, 3);
    assert_eq!(&message[..3], &input[2..]);
    assert!(message[3..].iter().all(|&b| b == UNTOUCHED));
}

#[test]
fn combined_bounds_precede_dispatch() {
    use DispatchError::*;
    let mut storage = vec![UNTOUCHED; CAPACITY];
    for (phase, size, len, error) in [
        (AwaitingFin(12), CAPACITY - 1, 0, MessageTooShort),
        (ReadingLength, CAPACITY, u32::MAX, InputTooShort),
        (Processing(65536), CAPACITY, 0, ExpectedTooLarge),
    ] {
        let message = &mut storage[..size];
        assert_eq!(
            stream::dispatch_fragment(4, phase, message, &[], len, true),
            Err(error)
        );
        for id in [4, 7] {
            assert_eq!(
                stream::dispatch_pending(4, id, phase, message, &[], len, true),
                Err(error)
            );
        }
        assert!(storage.iter().all(|&b| b == UNTOUCHED));
    }
    assert_eq!(
        stream::phase_code(AwaitingFin(65536)),
        Err(ExpectedTooLarge)
    );
    assert_eq!(
        stream::reject_empty_fin(Processing(u32::MAX)),
        Err(ExpectedTooLarge)
    );
}
