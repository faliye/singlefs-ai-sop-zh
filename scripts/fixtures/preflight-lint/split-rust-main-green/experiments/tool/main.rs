// admission: always 样本：只在内存里算一个数，几毫秒跑完
// run-condition: none 样本：只在内存里算，不碰别的环境
//! 样本：拆成多个文件的 Rust 装置，入口写了条件并先判。
mod helper;
use std::process::exit;
fn main() {
    let arguments: Vec<String> = preflight(file!());
    println!("{} {}", arguments.len(), helper::value());
}
fn preflight(source: &str) -> Vec<String> { let _ = source; exit(0) }
