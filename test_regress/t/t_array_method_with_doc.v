// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef struct {int id;} entry_t;
  entry_t entries[$];
  entry_t found[$];
  initial found = entries.unique();  // <--- Warning: ARRAYWITH
endmodule
