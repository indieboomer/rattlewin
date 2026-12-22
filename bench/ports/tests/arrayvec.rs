use arrayvec::{ArrayString, ArrayVec};

fn main() {
    let mut v: ArrayVec<u32, 8> = ArrayVec::new();
    for i in 0..8 {
        v.push(i * i);
    }
    println!("{} {}", v.len(), v.is_full());
    println!("{}", v.try_push(99).is_err());
    println!("{:?}", v.pop());
    let mut s: ArrayString<16> = ArrayString::new();
    s.push_str("Rattle");
    s.push_str(" Win64");
    println!("{} {}", s, s.len());
}
