fn empty(_: i64) -> i64 { 0 }
fn main() {
    let mut total: i64 = 0;
    for _ in 0..1000 {
        let pending: Vec<_> = (1..4).map(|n| std::thread::spawn(move || empty(n))).collect();
        total += empty(0);
        for h in pending { total += h.join().unwrap(); }
    }
    println!("{total}");
}
