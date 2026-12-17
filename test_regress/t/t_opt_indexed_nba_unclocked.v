// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Banks of always_ff processes that are not under a clocked sensitivity,
// otherwise in the foldable shape; neither bank may be folded

module t;
  logic rst = 1'b1;
  logic en = 1'b1;
  logic d = 1'b1;
  logic [5:0] idx = 6'd3;

  // Not folded: always_ff @*
  logic [63:0] s;
  for (genvar j = 0; j < 64; ++j) begin : g_s
    always_ff @* begin
      if (rst) s[j] <= 1'b0;
      else if (en && idx == j) s[j] <= d;
    end
  end

  // Not folded: always_ff without an event control
  logic [63:0] n;
  for (genvar j = 0; j < 64; ++j) begin : g_n
    always_ff begin
      if (rst) n[j] <= 1'b0;
      else if (en && idx == j) n[j] <= d;
    end
  end

  initial begin
    #10;
    // Read the whole vectors, so bit blasting does not split them
    $display("%x %x", s, n);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
