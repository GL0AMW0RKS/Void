fn sum(start: i64, end: i64) -> i64 { (start..end).map(|i| i ^ (i >> 3)).sum() }
fn main() { println!("{}", sum(0, 20_000_000)); }
