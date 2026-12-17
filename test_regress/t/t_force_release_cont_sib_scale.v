// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Releases of members of elements of a variable whose other members are continuously assigned,
// as many of each as the elements

module t #(
    parameter int N = 16
);
  typedef struct {
    logic [6:0] a;
    logic [32:0] b;
  } s_t;
  s_t e[N];
  logic [32:0] d = 33'h1;
  for (genvar i = 0; i < N; ++i) begin : g
    assign e[i].b = d + 33'(i);
    initial begin
      e[i].a = 7'h1;
      force e[i].a = 7'h3;
      #1 release e[i].a;
      #1 if (e[i].a !== 7'h3 || e[i].b !== 33'(i + 1)) $stop;
    end
  end
  initial begin
    #3 $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
