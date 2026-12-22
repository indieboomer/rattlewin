use std::collections::hash_map::DefaultHasher;
use std::hash::BuildHasherDefault;

type Map = hashbrown::HashMap<u64, u64, BuildHasherDefault<DefaultHasher>>;

fn main() {
    let mut map = Map::default();
    for i in 0..1000u64 {
        map.insert(i, i * i);
    }
    println!("{}", map.len());
    println!("{:?}", map.get(&31));
    let mut total = 0u64;
    for (_, v) in &map {
        total = total.wrapping_add(*v);
    }
    println!("{}", total);
    for i in 0..500u64 {
        map.remove(&(i * 2));
    }
    println!("{} {:?}", map.len(), map.get(&2));
}
