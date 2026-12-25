package main

import "fmt"

func shard(n int64) int64 {
	start := n * 5000000
	var total int64
	for i := start; i < start+5000000; i++ {
		total += i ^ (i >> 3)
	}
	return total
}
func main() {
	pending := make(chan int64, 3)
	for n := int64(1); n < 4; n++ {
		go func(n int64) { pending <- shard(n) }(n)
	}
	total := shard(0)
	for n := 1; n < 4; n++ {
		total += <-pending
	}
	fmt.Println(total)
}
