//go:build !windows

package main

import (
	"fmt"
	"os"
)

func main() {
	fmt.Fprintln(os.Stderr, "netguard yalnız Windows'ta çalışır")
	os.Exit(1)
}
