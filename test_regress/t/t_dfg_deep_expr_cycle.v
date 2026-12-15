// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A path over 1000 operations long through a combinational cycle verilates
// without warnings, with UNOPTFLAT disabled on the cycle's variable

module t;

  bit clk = 1'b0;
  always #5 clk = ~clk;

  logic [63:0] x = 64'h1234;

  // verilator lint_off UNOPTFLAT
  logic [999:0] v;
  // verilator lint_on UNOPTFLAT

  assign v[0] = x[0];
  assign v[999] = ^v[998:0];
  generate
    for (genvar k = 1; k < 999; ++k) begin : gen_cycle
      if (k % 2 == 0) begin : gen_even
        assign v[k] = v[k-2] ^ x[k%64];
      end else begin : gen_odd
        assign v[k] = v[999] ^ x[k%64];
      end
    end
  endgenerate

  int cyc = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    x <= x * 64'h9e3779b97f4a7c15 + 1;
`ifdef TEST_VERBOSE
    $display("cyc=%0d v=%x", cyc, v[999:936]);
`endif
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
