//! Experimental stream and ingress interfaces for x86-64 Linux.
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
extern "C" fn ism_pulse_ingress_abi_version() -> u32 {
    2
}

#[no_mangle]
extern "C" fn ism_pulse_ingress_phase_code(phase: WirePhase) -> u8 {
    decode(phase)
        .and_then(|p| pulse_stream::phase_code(p).ok())
        .unwrap_or(3)
}

#[no_mangle]
extern "C" fn ism_pulse_ingress_reject_empty_fin(phase: WirePhase) -> u8 {
    u8::from(
        decode(phase)
            .and_then(|p| pulse_stream::reject_empty_fin(p).ok())
            .unwrap_or(true),
    )
}

struct Buffers {
    message: *mut u8,
    message_capacity: usize,
    input: *const u8,
    input_capacity: usize,
    len: u32,
}

// The caller must provide initialized storage and exclusive access for the entire call.
// The closure cannot return a borrow of either buffer.
unsafe fn with_buffers<T>(buffers: Buffers, call: impl FnOnce(&mut [u8], &[u8]) -> T) -> Option<T> {
    let Buffers {
        message,
        message_capacity,
        input,
        input_capacity,
        len,
    } = buffers;
    let message_end = end(message, message_capacity, MESSAGE_CAPACITY)?;
    let data = if len == 0 {
        &[]
    } else {
        let input_end = end(input, input_capacity, len as usize)?;
        if message.addr() < input_end && input.addr() < message_end {
            return None;
        }
        // SAFETY The caller guarantees a live allocation. The checked prefix fits in u32 and isize.
        unsafe { slice::from_raw_parts(input, len as usize) }
    };
    // SAFETY The caller grants exclusive access. The full ranges are disjoint for nonempty input.
    // The checked message allocation covers all 65,535 bytes.
    let buffer = unsafe { slice::from_raw_parts_mut(message, MESSAGE_CAPACITY) };
    Some(call(buffer, data))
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
    let buffers = Buffers {
        message,
        message_capacity,
        input,
        input_capacity,
        len,
    };
    // SAFETY The stream ABI requires exclusive access to both live arrays.
    unsafe {
        with_buffers(buffers, |buf, data| {
            result(dispatch_data(id, initial, buf, data, len))
        })
    }
    .unwrap_or_else(rejected)
}

#[no_mangle]
unsafe extern "C" fn ism_pulse_ingress_fragment(
    phase: WirePhase,
    context_id: u64,
    fragment_id: u64,
    message: *mut u8,
    message_capacity: usize,
    input: *const u8,
    input_capacity: usize,
    len: u32,
    fin: u8,
) -> WireResult {
    if context_id != fragment_id || fin > 1 {
        return rejected();
    }
    let Some(initial) = decode(phase) else {
        return rejected();
    };
    let buffers = Buffers {
        message,
        message_capacity,
        input,
        input_capacity,
        len,
    };
    // SAFETY The ingress ABI has the same buffer requirements as the stream ABI.
    unsafe {
        with_buffers(buffers, |buf, data| {
            result(pulse_stream::dispatch_fragment(
                context_id,
                initial,
                buf,
                data,
                len,
                fin != 0,
            ))
        })
    }
    .unwrap_or_else(rejected)
}

#[repr(C)]
struct PendingResult {
    phase: WirePhase,
    applied: u8,
}

const _: () = {
    assert!(size_of::<PendingResult>() == 16 && align_of::<PendingResult>() == 4);
    assert!(offset_of!(PendingResult, applied) == 12);
};

#[no_mangle]
unsafe extern "C" fn ism_rust_pending_fragment(
    reserved: u64,
    id: u64,
    phase: WirePhase,
    message: *mut u8,
    input: *const u8,
    len: u32,
    fin: u8,
) -> PendingResult {
    let refused = PendingResult {
        phase: encode(Phase::Done),
        applied: 0,
    };
    let Some(initial) = decode(phase) else {
        return refused;
    };
    if fin > 1 {
        return refused;
    }
    let buffers = Buffers {
        message,
        message_capacity: MESSAGE_CAPACITY,
        input,
        input_capacity: len as usize,
        len,
    };
    // SAFETY The C session checks the full input range against every slot and the pending response.
    // The session supplies a live message of at least MESSAGE_CAPACITY bytes.
    let outcome = unsafe {
        with_buffers(buffers, |buf, data| {
            pulse_stream::dispatch_pending(reserved, id, initial, buf, data, len, fin != 0)
        })
    };
    match outcome {
        Some(Ok(Some(d))) => PendingResult {
            phase: encode(d.phase),
            applied: 1,
        },
        _ => refused,
    }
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
