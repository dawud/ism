//! Experimental implementation of migration/c/ism_pulse_stream.h for x86-64 Linux.
//! The caller owns live, initialized buffers with accurate capacities.
//! Give the call exclusive access to both buffers. Keep them separate from other state.

#![deny(unsafe_op_in_unsafe_fn)]

use pulse_stream::{dispatch_data, dispatch_fin, Dispatch, DispatchError, Phase, MESSAGE_CAPACITY};
use std::mem::{align_of, offset_of, size_of};
use std::slice;

#[repr(C)]
#[derive(Default)]
struct WirePhase {
    expected: u32,
    current: u32,
    tag: u8,
    high: u8,
}

#[repr(C)]
struct WireResult {
    phase: WirePhase,
    code: u8,
}

const _: () = {
    assert!(size_of::<usize>() == 8);
    assert!(size_of::<WirePhase>() == 12 && align_of::<WirePhase>() == 4);
    assert!(offset_of!(WirePhase, expected) == 0 && offset_of!(WirePhase, current) == 4);
    assert!(offset_of!(WirePhase, tag) == 8 && offset_of!(WirePhase, high) == 9);
    assert!(size_of::<WireResult>() == 16 && align_of::<WireResult>() == 4);
    assert!(offset_of!(WireResult, phase) == 0 && offset_of!(WireResult, code) == 12);
};

const LENGTH: u8 = 0;
const LENGTH_HIGH: u8 = 1;
const BODY: u8 = 2;
const AWAITING_FIN: u8 = 3;
const PROCESSING: u8 = 4;
const DONE: u8 = 5;

fn decode(p: WirePhase) -> Option<Phase> {
    let fits = p.expected <= u32::from(u16::MAX);
    Some(match p.tag {
        LENGTH => Phase::ReadingLength,
        LENGTH_HIGH => Phase::ReadingLengthHigh(p.high),
        BODY if fits => Phase::ReadingMessage {
            expected: p.expected,
            current: p.current,
        },
        AWAITING_FIN if fits => Phase::AwaitingFin(p.expected),
        PROCESSING if fits => Phase::Processing(p.expected),
        DONE => Phase::Done,
        _ => return None,
    })
}

fn encode(phase: Phase) -> WirePhase {
    let mut p = WirePhase::default();
    p.tag = match phase {
        Phase::ReadingLength => LENGTH,
        Phase::ReadingLengthHigh(high) => {
            p.high = high;
            LENGTH_HIGH
        }
        Phase::ReadingMessage { expected, current } => {
            p.expected = expected;
            p.current = current;
            BODY
        }
        Phase::AwaitingFin(n) => {
            p.expected = n;
            AWAITING_FIN
        }
        Phase::Processing(n) => {
            p.expected = n;
            PROCESSING
        }
        Phase::Done => DONE,
    };
    p
}

fn rejected() -> WireResult {
    WireResult {
        phase: encode(Phase::Done),
        code: 3,
    }
}

fn result(dispatch: Result<Dispatch, DispatchError>) -> WireResult {
    match dispatch {
        Ok(d) => WireResult {
            phase: encode(d.phase),
            code: d.code,
        },
        Err(_) => rejected(),
    }
}

fn end(ptr: *const u8, capacity: usize, needed: usize) -> Option<usize> {
    if ptr.is_null() || needed > capacity {
        return None;
    }
    ptr.addr().checked_add(capacity)
}

#[no_mangle]
extern "C" fn ism_pulse_stream_abi_version() -> u32 {
    1
}

#[no_mangle]
unsafe extern "C" fn ism_pulse_stream_data(
    phase: WirePhase,
    id: u64,
    message: *mut u8,
    message_capacity: usize,
    input: *const u8,
    input_capacity: usize,
    len: u32,
) -> WireResult {
    let Some(initial) = decode(phase) else {
        return rejected();
    };
    let Some(message_end) = end(message, message_capacity, MESSAGE_CAPACITY) else {
        return rejected();
    };
    let data = if len == 0 {
        &[]
    } else {
        let Some(input_end) = end(input, input_capacity, len as usize) else {
            return rejected();
        };
        if message.addr() < input_end && input.addr() < message_end {
            return rejected();
        }
        // SAFETY The caller guarantees a live allocation. The checked prefix fits in u32 and isize.
        unsafe { slice::from_raw_parts(input, len as usize) }
    };
    // SAFETY The caller grants exclusive access. The full ranges are disjoint for nonempty input.
    // The checked message allocation covers all 65,535 bytes.
    let buffer = unsafe { slice::from_raw_parts_mut(message, MESSAGE_CAPACITY) };
    result(dispatch_data(id, initial, buffer, data, len))
}

#[no_mangle]
unsafe extern "C" fn ism_pulse_stream_fin(
    phase: WirePhase,
    id: u64,
    message: *const u8,
    message_capacity: usize,
) -> WireResult {
    let Some(initial) = decode(phase) else {
        return rejected();
    };
    if end(message, message_capacity, 2).is_none() {
        return rejected();
    }
    // SAFETY The caller guarantees a live allocation. The checked range covers both DNS ID bytes.
    let buffer = unsafe { slice::from_raw_parts(message, 2) };
    result(dispatch_fin(id, initial, buffer))
}
