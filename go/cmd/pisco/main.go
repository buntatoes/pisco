// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package main

import (
	"os"

	"github.com/buntatoes/pisco/internal/launcher"
)

func main() {
	os.Exit(launcher.Main(os.Args))
}
