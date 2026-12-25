fn is_prime(n: i64) -> bool { n >= 2 && (2..n).all(|d| n % d != 0) }
fn main() { println!("{}", (2..100).filter(|&n| is_prime(n)).count()); }
