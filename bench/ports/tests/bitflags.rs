bitflags::bitflags! {
    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    struct Access: u32 {
        const READ = 1;
        const WRITE = 2;
        const EXECUTE = 4;
    }
}

fn main() {
    let both = Access::READ | Access::WRITE;
    println!("{}", both.bits());
    println!("{}", both.contains(Access::READ));
    println!("{}", both.contains(Access::EXECUTE));
    println!("{:?}", both);
    println!("{:?}", Access::from_bits(8));
    println!("{}", (Access::all() - Access::WRITE).bits());
}
