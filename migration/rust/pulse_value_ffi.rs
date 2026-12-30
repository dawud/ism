#[allow(dead_code)]
#[forbid(unsafe_code)]
mod dns {
    pub mod migration_pulseshellboundaryref32;
    pub mod migration_pulseshellboundaryvalue;
}

use dns::migration_pulseshellboundaryref32::dispatch_authenticated_bytes_ref;
use dns::migration_pulseshellboundaryvalue as pilot;

pub const DNS_PULSE_PHASE_READING: u32 = 0;
pub const DNS_PULSE_PHASE_PROCESSING: u32 = 1;
pub const DNS_PULSE_PHASE_CLOSED: u32 = 2;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct DnsPulseStreamState {
    pub buffered: u32,
    pub capacity: u32,
    pub phase: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct DnsPulseDispatchResult {
    pub accepted: u8,
    pub next: DnsPulseStreamState,
}

fn to_pilot_phase(phase: u32) -> pilot::shell_phase {
    match phase {
        DNS_PULSE_PHASE_READING => pilot::shell_phase::ValueReading,
        DNS_PULSE_PHASE_PROCESSING => pilot::shell_phase::ValueProcessing,
        _ => pilot::shell_phase::ValueClosed,
    }
}

fn from_pilot_phase(phase: pilot::shell_phase) -> u32 {
    match phase {
        pilot::shell_phase::ValueReading => DNS_PULSE_PHASE_READING,
        pilot::shell_phase::ValueProcessing => DNS_PULSE_PHASE_PROCESSING,
        pilot::shell_phase::ValueClosed => DNS_PULSE_PHASE_CLOSED,
    }
}

fn to_pilot_state(state: DnsPulseStreamState) -> pilot::stream_state {
    pilot::stream_state {
        buffered: state.buffered,
        capacity: state.capacity,
        phase: to_pilot_phase(state.phase),
    }
}

fn from_pilot_state(state: pilot::stream_state) -> DnsPulseStreamState {
    DnsPulseStreamState {
        buffered: state.buffered,
        capacity: state.capacity,
        phase: from_pilot_phase(state.phase),
    }
}

#[no_mangle]
pub extern "C" fn dns_pulse_available(state: DnsPulseStreamState) -> u32 {
    pilot::available(to_pilot_state(state))
}

#[no_mangle]
pub extern "C" fn dns_pulse_accepts_fragment(state: DnsPulseStreamState, len: u32) -> u8 {
    u8::from(pilot::accepts_fragment(to_pilot_state(state), len))
}

#[no_mangle]
pub extern "C" fn dns_pulse_dispatch_authenticated_bytes(
    state: DnsPulseStreamState,
    len: u32,
) -> DnsPulseDispatchResult {
    let mut next = to_pilot_state(state);
    let accepted = dispatch_authenticated_bytes_ref(std::slice::from_mut(&mut next), len);
    DnsPulseDispatchResult {
        accepted: u8::from(accepted),
        next: from_pilot_state(next),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reference_and_value_match_capacity_rule() {
        let limits = [0, 1, 4, 8, 12, u32::MAX - 1, u32::MAX];
        for buffered in limits {
            for capacity in limits {
                let available = capacity.saturating_sub(buffered);
                for len in limits {
                    let accepted = len <= available;
                    let count = if accepted { buffered + len } else { buffered };
                    let phase = if accepted {
                        DNS_PULSE_PHASE_PROCESSING
                    } else {
                        DNS_PULSE_PHASE_CLOSED
                    };
                    for tag in [
                        DNS_PULSE_PHASE_READING,
                        DNS_PULSE_PHASE_PROCESSING,
                        DNS_PULSE_PHASE_CLOSED,
                        u32::MAX,
                    ] {
                        let input = DnsPulseStreamState {
                            buffered,
                            capacity,
                            phase: tag,
                        };
                        let value =
                            pilot::dispatch_authenticated_bytes_value(to_pilot_state(input), len);
                        let result = dns_pulse_dispatch_authenticated_bytes(input, len);
                        assert_eq!(dns_pulse_available(input), available);
                        assert_eq!(dns_pulse_accepts_fragment(input, len), u8::from(accepted));
                        assert_eq!(result.accepted, u8::from(value.accepted));
                        assert_eq!(result.accepted, u8::from(accepted));
                        assert_eq!(result.next.buffered, count);
                        assert_eq!(result.next.capacity, capacity);
                        assert_eq!(result.next.phase, phase);
                        assert!(to_pilot_state(result.next) == value.next);
                    }
                }
            }
        }
    }

    #[test]
    fn phase_codes_round_trip_and_unknown_codes_map_to_closed() {
        let reading = to_pilot_phase(DNS_PULSE_PHASE_READING);
        let processing = to_pilot_phase(DNS_PULSE_PHASE_PROCESSING);
        let closed = to_pilot_phase(DNS_PULSE_PHASE_CLOSED);
        assert!(pilot::uu___is_ValueReading(reading));
        assert!(pilot::uu___is_ValueProcessing(processing));
        assert!(pilot::uu___is_ValueClosed(closed));
        assert_eq!(from_pilot_phase(reading), DNS_PULSE_PHASE_READING);
        assert_eq!(from_pilot_phase(processing), DNS_PULSE_PHASE_PROCESSING);
        assert_eq!(from_pilot_phase(closed), DNS_PULSE_PHASE_CLOSED);
        assert!(pilot::uu___is_ValueClosed(to_pilot_phase(99)));
    }
}
