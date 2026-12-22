extern "C" { fn c_score(n: i64) -> i64; }
#[no_mangle]
pub extern "C" fn rust_score(n: i64) -> i64 {
    unsafe { c_score(n) + 10 }
}
