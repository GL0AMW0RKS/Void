fn main() {
    let limit = 10_000_000usize;
    let mut marked = vec![0i64; limit+1];
    let mut p = 2;
    while p*p <= limit { if marked[p] == 0 { let mut k=p*p; while k <= limit { marked[k]=1; k+=p; } } p+=1; }
    println!("{}", (2..=limit).filter(|&i| marked[i]==0).count());
}
