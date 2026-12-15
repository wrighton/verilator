// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef struct {int id;} first_t;
  typedef struct {
    int id;
    int tag;
  } second_t;

  sub #(.T(first_t)) u_first ();
  sub #(.T(second_t)) u_second ();
  remap u_remap ();
endmodule

// Each call site reports once, though parameters and generate blocks are
// elaborated for each specialization
module sub #(
    parameter type T = int
);
  T entries[$];
  localparam int N = $bits(entries.min().size());
  typedef bit [$bits(entries.max().size())-1:0] bits_t;
  bits_t w;
  if ($bits(entries.unique().size()) == 32) begin : g_matched
    wire [N-1:0] v = '0;
  end
endmodule

// Distinct calls that `line maps to the same location each report
module remap;
  typedef struct {int id;} entry_t;
  entry_t entries[$];
  initial begin
`line 501 "generator.sv" 0
    entries.sort();
`line 501 "generator.sv" 0
    entries.rsort();
  end
endmodule
