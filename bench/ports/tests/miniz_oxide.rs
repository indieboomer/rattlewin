fn main() {
    let mut data = Vec::new();
    for i in 0..5000u32 {
        data.extend_from_slice(format!("line {} of the text\n", i % 97).as_bytes());
    }
    let packed = miniz_oxide::deflate::compress_to_vec(&data, 6);
    println!("{} -> {}", data.len(), packed.len());
    let unpacked = miniz_oxide::inflate::decompress_to_vec(&packed).unwrap();
    println!("{}", unpacked == data);
}
