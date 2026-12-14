//! 样本：拆成多个文件的 Rust 装置，入口没写准入与运行条件，也没先判。
mod helper;
fn main() {
    println!("{}", helper::value());
}
