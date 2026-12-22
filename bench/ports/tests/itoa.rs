fn main() {
    let mut buffer = itoa::Buffer::new();
    println!("{}", buffer.format(123456789u64));
    println!("{}", buffer.format(-42i32));
    println!("{}", buffer.format(u64::MAX));
    println!("{}", buffer.format(i128::MIN));
    println!("{}", buffer.format(0u8));
}
