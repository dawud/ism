#[allow(dead_code)]
#[path = "dns/migration_pulsestreamrust.rs"]
mod stream;

use std::io::{BufReader, Read};
use std::process::{Command, Stdio};
use stream::stream_phase::{self as Phase, *};

fn decode(fields: &[u32]) -> Phase {
    let [tag, high, expected, current] = fields.try_into().unwrap();
    assert!(expected <= 65535);
    match tag {
        0 => ReadingLength,
        1 => ReadingLengthHigh {
            _0: u8::try_from(high).unwrap(),
        },
        2 => ReadingMessage { expected, current },
        3 => AwaitingFin { _0: expected },
        4 => Processing { _0: expected },
        5 => Done,
        _ => unreachable!(),
    }
}

fn main() {
    let oracle = std::env::args_os().nth(1).unwrap();
    let mut child = Command::new(oracle).stdout(Stdio::piped()).spawn().unwrap();
    let mut records = BufReader::new(child.stdout.take().unwrap());
    // Both tests use the same byte pattern after the two prefix bytes.
    let mut input: Vec<u8> = (0..65538).map(|i| (i % 251) as u8).collect();
    let mut expected = vec![0; 65535];
    let mut message = vec![0; 65535];
    let mut counts = [0, 0];
    for index in 0..1071 {
        // The C test sends 12 native u32 fields and the entire message after each call.
        let header: [u32; 12] = std::array::from_fn(|_| {
            let mut word = [0; 4];
            records.read_exact(&mut word).unwrap();
            u32::from_ne_bytes(word)
        });
        records.read_exact(&mut expected).unwrap();
        let phase = decode(&header[..4]);
        let len = header[4];
        let prefix = [
            u8::try_from(header[5]).unwrap(),
            u8::try_from(header[6]).unwrap(),
        ];
        // UINT32_MAX marks a separate FIN call. No data case uses that length.
        let result = if len == u32::MAX {
            counts[1] += 1;
            message.fill(0);
            message[..2].copy_from_slice(&prefix);
            stream::dispatch_fin(7, phase, &message)
        } else {
            counts[0] += 1;
            message.fill(0x79);
            input[..2].copy_from_slice(&prefix);
            assert!(len as usize <= input.len());
            stream::dispatch_data(7, phase, &mut message, &input, len)
        };
        assert_eq!(result.stream_id, 7);
        assert!(
            result.phase == decode(&header[7..11]),
            "phase {index}: {header:?}"
        );
        assert_eq!(
            u32::from(result.code),
            header[11],
            "code {index}: {header:?}"
        );
        assert!(message == expected, "message {index}: {header:?}");
    }
    assert_eq!(counts, [1020, 51]);
    assert_eq!(records.read(&mut [0]).unwrap(), 0);
    assert!(child.wait().unwrap().success());
    println!(
        "Rust and Pulse C matched on {} data calls and {} FIN calls.",
        counts[0], counts[1]
    );
}
