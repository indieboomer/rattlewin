use smallvec::SmallVec;

fn main() {
    let mut v: SmallVec<[u32; 4]> = SmallVec::new();
    for i in 0..3 {
        v.push(i * 10);
    }
    println!("{} {}", v.len(), v.spilled());
    for i in 3..10 {
        v.push(i * 10);
    }
    println!("{} {} {}", v.len(), v.spilled(), v.iter().sum::<u32>());
    v.retain(|x| *x % 20 == 0);
    println!("{:?}", v.as_slice());
}
