package main

import "fmt"

func sum(start, end int64) int64 {
	var total int64
	for i := start; i < end; i++ {
		total += i ^ (i >> 3)
	}
	return total
}
func main() { fmt.Println(sum(0, 20000000)) }
