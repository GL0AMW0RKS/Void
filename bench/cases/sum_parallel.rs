fn shard(n: i64) -> i64 { let start=n*5_000_000; (start..start+5_000_000).map(|i| i ^ (i>>3)).sum() }
fn main() { let pending: Vec<_>=(1..4).map(|n| std::thread::spawn(move || shard(n))).collect(); let mut total=shard(0); for h in pending { total+=h.join().unwrap(); } println!("{total}"); }
