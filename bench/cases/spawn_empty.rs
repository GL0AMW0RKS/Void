fn empty(_: i64) -> i64 { 0 }
fn main() { let pending: Vec<_>=(1..4).map(|n| std::thread::spawn(move || empty(n))).collect(); let mut total=empty(0); for h in pending { total+=h.join().unwrap(); } println!("{total}"); }
