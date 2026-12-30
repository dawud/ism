use pulse_stream::{self as stream, Phase, Phase::*, MESSAGE_CAPACITY};
use std::io::{BufReader, Read};
use std::process::{Command, Stdio};

fn decode(fields: &[u32]) -> Phase {
    let [tag, high, expected, current] = fields.try_into().unwrap();
    match tag {
        0 => ReadingLength,
        1 => ReadingLengthHigh(u8::try_from(high).unwrap()),
        2 => ReadingMessage { expected, current },
        3 => AwaitingFin(expected),
        4 => Processing(expected),
        5 => Done,
        _ => unreachable!(),
    }
}

fn read_header(reader: &mut impl Read) -> [u32; 12] {
    std::array::from_fn(|_| {
        let mut word = [0; 4];
        reader.read_exact(&mut word).unwrap();
        u32::from_ne_bytes(word)
    })
}

fn main() {
    let mut args = std::env::args_os().skip(1);
    let spawn = |path| Command::new(path).stdout(Stdio::piped()).spawn().unwrap();
    let mut child = spawn(args.next().unwrap());
    let mut records = BufReader::new(child.stdout.take().unwrap());
    let mut ffi = args.next().map(spawn);
    assert!(args.next().is_none());
    let mut wire = ffi
        .as_mut()
        .map(|p| BufReader::new(p.stdout.take().unwrap()));
    let mut actual = vec![0; MESSAGE_CAPACITY];
    // Both tests use the same byte pattern after the two prefix bytes.
    let mut input: Vec<u8> = (0..65538).map(|i| (i % 251) as u8).collect();
    let mut expected = vec![0; MESSAGE_CAPACITY];
    let mut message = vec![0; MESSAGE_CAPACITY];
    let mut counts = [0, 0];
    for index in 0..1071 {
        // The C test sends 12 native u32 fields and the entire message after each call.
        let header = read_header(&mut records);
        records.read_exact(&mut expected).unwrap();
        if let Some(reader) = &mut wire {
            assert_eq!(read_header(reader), header, "C interface header {index}");
            reader.read_exact(&mut actual).unwrap();
            assert!(actual == expected, "C interface message {index}");
        }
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
            stream::dispatch_fin(7, phase, &message).unwrap()
        } else {
            counts[0] += 1;
            message.fill(0x79);
            input[..2].copy_from_slice(&prefix);
            stream::dispatch_data(7, phase, &mut message, &input, len).unwrap()
        };
        assert_eq!(result.stream_id, 7);
        assert_eq!(
            result.phase,
            decode(&header[7..11]),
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
    if let Some(mut process) = ffi {
        assert_eq!(wire.unwrap().read(&mut [0]).unwrap(), 0);
        assert!(process.wait().unwrap().success());
        println!("The Rust C interface matched every field and message byte.");
    }
    println!(
        "Rust and Pulse C matched on {} data calls and {} FIN calls.",
        counts[0], counts[1]
    );
}
