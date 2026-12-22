use base64::Engine;
use base64::engine::general_purpose::STANDARD;

fn main() {
    let encoded = STANDARD.encode(b"Rattle Win64");
    println!("{}", encoded);
    let decoded = STANDARD.decode(&encoded).unwrap();
    println!("{}", String::from_utf8(decoded).unwrap());
    println!("{}", STANDARD.encode([0u8, 255, 128, 1, 2]));
    println!("{}", STANDARD.decode("not base64!").is_err());
}
