// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
// Variables written by blocking assignments in class functions called by procedures, and by
// nonblocking assignments in another process in the same time step. V3Order does not see writes
// in functions, so such procedures get no ordering edges, as before: none is counted as ordered
// before the commit, and the values are as before (IEEE 1800-2023 4.9.3, 4.9.4)
class C;
  static logic [7:0] y;
  static logic [7:0] n[2];
  static function void f(logic [7:0] v);
    y = v;
  endfunction
  static function void g(int i);
    n[i] = 2;
  endfunction
endclass

module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] a = 0;
  logic [7:0] c = 0;
  logic [7:0] x = 0;
  logic [7:0] m[2];
  int i = 1;

  // Also calling a function combinational logic calls, with BLKANDNBLK waived
  always @(a) begin
    x = 8'h22;
    C::f(a);
  end
  always_comb C::f(c);

  // Clocked
  always @(posedge clk) begin
    m[i] = 2;
    C::g(i);
  end

  initial begin
    #STEP;
    a = 8'hff;
    clk = 1;
    x <= 8'h11;
    C::y <= 8'h44;
    m[1] <= 1;
    C::n[1] <= 1;
    #STEP;
    if (x !== 8'h11 || C::y !== 8'h44) $fatal(1, "got x=%h y=%h, expected 11 44", x, C::y);
    if (m[1] !== 8'h01 || C::n[1] !== 8'h01) begin
      $fatal(1, "got m=%h n=%h, expected 01 01", m[1], C::n[1]);
    end
    $info("PASSED");
  end
endmodule
