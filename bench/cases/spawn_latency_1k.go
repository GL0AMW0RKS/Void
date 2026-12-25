package main

import "fmt"

func empty(n int64) int64 { return 0 }
func main() {
	var total int64
	for i := 0; i < 1000; i++ {
		pending := make(chan int64, 3)
		for n := int64(1); n < 4; n++ {
			go func(n int64) { pending <- empty(n) }(n)
		}
		total += empty(0)
		for n := 1; n < 4; n++ {
			total += <-pending
		}
	}
	fmt.Println(total)
}
