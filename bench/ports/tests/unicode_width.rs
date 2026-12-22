use unicode_width::{UnicodeWidthChar, UnicodeWidthStr};

fn main() {
    println!("{}", "hello".width());
    println!("{}", "héllo 世界".width());
    println!("{:?}", '\u{1F600}'.width());
    println!("{:?}", '\u{0301}'.width());
    println!("{:?}", '\t'.width());
}
