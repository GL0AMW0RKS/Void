package main

import "fmt"

func main() {
	limit := 10000000
	marked := make([]int64, limit+1)
	for p := 2; p*p <= limit; p++ {
		if marked[p] == 0 {
			for k := p * p; k <= limit; k += p {
				marked[k] = 1
			}
		}
	}
	count := 0
	for i := 2; i <= limit; i++ {
		if marked[i] == 0 {
			count++
		}
	}
	fmt.Println(count)
}
