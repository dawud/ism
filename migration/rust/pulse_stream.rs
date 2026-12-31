//! This experimental interface borrows the buffers only for the duration of a call.
//! The caller authenticates the input and selects the matching stream.
//!
//! ```
//! use pulse_stream::{dispatch_data, dispatch_fin, Phase, MESSAGE_CAPACITY};
//! let mut message = [0; MESSAGE_CAPACITY];
//! let mut frame = [0; 14];
//! frame[1] = 12;
//! let result = dispatch_data(7, Phase::ReadingLength, &mut message, &frame, 14).unwrap();
//! assert_eq!(result.phase, Phase::AwaitingFin(12));
//! let fin = dispatch_fin(7, result.phase, &message).unwrap();
//! assert_eq!(fin.phase, Phase::Processing(12));
//! ```
//!
//! The library keeps the generated entry points private.
//! ```compile_fail,E0603
//! use pulse_stream::generated::dispatch_data;
//! ```
//!
//! Use separate storage for the message and input.
//! ```compile_fail,E0502
//! use pulse_stream::{dispatch_data, Phase, MESSAGE_CAPACITY};
//! let mut message = [0; MESSAGE_CAPACITY];
//! let _ = dispatch_data(7, Phase::ReadingLength, &mut message, &message, 1);
//! ```

#![no_std]
#![forbid(unsafe_code)]

#[allow(dead_code)]
#[path = "dns/migration_pulsestreamrust_dns_migration_pulseingressrust.rs"]
mod generated;

/// The minimum message capacity for data calls.
pub const MESSAGE_CAPACITY: usize = u16::MAX as usize;

/// The interface accepts all 32-bit current counts. The expected length must fit in 16 bits.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Phase {
    ReadingLength,
    ReadingLengthHigh(u8),
    ReadingMessage { expected: u32, current: u32 },
    AwaitingFin(u32),
    Processing(u32),
    Done,
}

/// The result contains the original stream ID, the next phase, and its shell code.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Dispatch {
    pub stream_id: u64,
    pub phase: Phase,
    pub code: u8,
}

/// The library returns these errors before it calls the generated code.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum DispatchError {
    /// The message has fewer than 65,535 bytes for data or fewer than two for FIN.
    MessageTooShort,
    /// The input slice does not cover the declared length.
    InputTooShort,
    /// The expected length exceeds 65,535.
    ExpectedTooLarge,
}

use generated::stream_phase as RawPhase;

fn checked_phase(phase: Phase) -> Result<RawPhase, DispatchError> {
    // The F* type bounds the expected length. The model handles every current count.
    fn bounded(expected: u32) -> Result<u32, DispatchError> {
        if expected > u32::from(u16::MAX) {
            return Err(DispatchError::ExpectedTooLarge);
        }
        Ok(expected)
    }

    Ok(match phase {
        Phase::ReadingLength => RawPhase::ReadingLength,
        Phase::ReadingLengthHigh(high) => RawPhase::ReadingLengthHigh { _0: high },
        Phase::ReadingMessage { expected, current } => RawPhase::ReadingMessage {
            expected: bounded(expected)?,
            current,
        },
        Phase::AwaitingFin(n) => RawPhase::AwaitingFin { _0: bounded(n)? },
        Phase::Processing(n) => RawPhase::Processing { _0: bounded(n)? },
        Phase::Done => RawPhase::Done,
    })
}

fn decode(result: generated::result) -> Dispatch {
    Dispatch {
        stream_id: result.stream_id,
        code: result.code,
        phase: match result.phase {
            RawPhase::ReadingLength => Phase::ReadingLength,
            RawPhase::ReadingLengthHigh { _0: high } => Phase::ReadingLengthHigh(high),
            RawPhase::ReadingMessage { expected, current } => {
                Phase::ReadingMessage { expected, current }
            }
            RawPhase::AwaitingFin { _0: n } => Phase::AwaitingFin(n),
            RawPhase::Processing { _0: n } => Phase::Processing(n),
            RawPhase::Done => Phase::Done,
        },
    }
}

fn checked_data(
    phase: Phase,
    capacity: usize,
    input: &[u8],
    len: u32,
) -> Result<(RawPhase, &[u8]), DispatchError> {
    let initial = checked_phase(phase)?;
    if capacity < MESSAGE_CAPACITY {
        return Err(DispatchError::MessageTooShort);
    }
    let count = usize::try_from(len).map_err(|_| DispatchError::InputTooShort)?;
    let fragment = input.get(..count).ok_or(DispatchError::InputTooShort)?;
    Ok((initial, fragment))
}

pub fn phase_code(phase: Phase) -> Result<u8, DispatchError> {
    Ok(generated::phase_code(checked_phase(phase)?))
}

/// The shell applies this guard before a combined call with an empty FIN.
pub fn reject_empty_fin(phase: Phase) -> Result<bool, DispatchError> {
    Ok(generated::empty_fin_rejected(checked_phase(phase)?))
}

/// Copy the fragment before the optional FIN checks the DNS ID.
/// The caller selects the matching stream and supplies separate storage.
pub fn dispatch_fragment(
    id: u64,
    phase: Phase,
    message: &mut [u8],
    input: &[u8],
    len: u32,
    fin: bool,
) -> Result<Dispatch, DispatchError> {
    let (initial, data) = checked_data(phase, message.len(), input, len)?;
    Ok(decode(generated::dispatch_fragment(
        id, initial, message, data, len, fin,
    )))
}

/// Return None for the reserved stream. A protocol rejection returns Some with phase Done.
/// The caller protects the pending response and selects the first matching stream.
pub fn dispatch_pending(
    reserved: u64,
    id: u64,
    phase: Phase,
    message: &mut [u8],
    input: &[u8],
    len: u32,
    fin: bool,
) -> Result<Option<Dispatch>, DispatchError> {
    use generated::pending_result::{Applied, Reserved};
    let (initial, data) = checked_data(phase, message.len(), input, len)?;
    Ok(
        match generated::dispatch_pending(reserved, id, initial, message, data, len, fin) {
            Reserved => None,
            Applied { _0: r } => Some(decode(r)),
        },
    )
}

/// Process the first `len` bytes of `input`. Supply at least `MESSAGE_CAPACITY` bytes in `message`.
/// An error leaves the message intact. A successful call can return `Phase::Done` after a partial copy.
pub fn dispatch_data(
    id: u64,
    phase: Phase,
    message: &mut [u8],
    input: &[u8],
    len: u32,
) -> Result<Dispatch, DispatchError> {
    let (initial, fragment) = checked_data(phase, message.len(), input, len)?;
    Ok(decode(generated::dispatch_data(
        id, initial, message, fragment, len,
    )))
}

/// Process a separate FIN. Supply at least two message bytes for the DNS ID.
pub fn dispatch_fin(id: u64, phase: Phase, message: &[u8]) -> Result<Dispatch, DispatchError> {
    let initial = checked_phase(phase)?;
    if message.len() < 2 {
        return Err(DispatchError::MessageTooShort);
    }
    Ok(decode(generated::dispatch_fin(id, initial, message)))
}
