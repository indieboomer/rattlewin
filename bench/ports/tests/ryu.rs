fn main() {
    let mut buffer = ryu::Buffer::new();
    println!("{}", buffer.format(1.5f64));
    println!("{}", buffer.format(0.1f64 + 0.2f64));
    println!("{}", buffer.format(1e300f64));
    println!("{}", buffer.format(3.14159f32));
    println!("{}", buffer.format(-0.0f64));
    println!("{}", buffer.format(5e-324f64));
}
