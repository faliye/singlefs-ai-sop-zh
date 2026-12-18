use std::fmt;
use std::io;

pub enum LoadError {
    Read(
        io::Error,
    ),
    Format(
        fmt::Error,
    ),
    Window {
        first_block: u64,
    },
}
