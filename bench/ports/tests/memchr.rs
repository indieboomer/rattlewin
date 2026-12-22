fn main() {
    let haystack = b"the quick brown fox jumps over the lazy dog";
    println!("{:?}", memchr::memchr(b'q', haystack));
    println!("{:?}", memchr::memrchr(b'o', haystack));
    println!("{:?}", memchr::memchr2(b'z', b'x', haystack));
    println!("{:?}", memchr::memchr(b'!', haystack));
    println!("{}", memchr::memchr_iter(b'o', haystack).count());
    let long = [7u8; 1000];
    println!("{:?}", memchr::memchr(8, &long));
}
