fn main() {
    let mut rng = fastrand::Rng::with_seed(42);
    println!("{}", rng.u64(..));
    println!("{}", rng.u32(10..20));
    println!("{}", rng.bool());
    let mut v: Vec<u32> = (0..10).collect();
    rng.shuffle(&mut v);
    println!("{:?}", v);
}
