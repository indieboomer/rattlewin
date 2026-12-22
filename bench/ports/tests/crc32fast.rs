fn main() {
    let mut hasher = crc32fast::Hasher::new();
    hasher.update(b"123456789");
    println!("{:08x}", hasher.finalize());
    let data: Vec<u8> = (0..100_000u32).map(|i| (i * 7) as u8).collect();
    println!("{:08x}", crc32fast::hash(&data));
}
