// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  logic clk = 1'b0;
  always #1 clk = ~clk;

  int idx = 0;
  bit a[0:2] = {1, 1, 1};

  always @(posedge clk) begin
    if (idx == 4) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
    else begin
      idx <= idx + 1;
      `checkh(a[idx], idx <= 2 ? 1 : 0);
    end
  end

  // An index with X or Z bits selects no element (IEEE 1800-2023 7.4.5), also one from a
  // parameter, which t_oob_2state_array_nocbd checks with no V3Const pass folding it first
  int arr8[8] = '{10, 11, 12, 13, 14, 15, 16, 17};
  int an[-2:5] = '{98, 99, 100, 101, 102, 103, 104, 105};
  localparam logic [2:0] PX = 3'bx01;
  localparam logic [2:0] PZ = 3'bz10;
  localparam logic [2:0] K1 = 3'd1;
  function automatic logic [2:0] idf(input logic [2:0] a);
    return a;
  endfunction
  // verilator lint_off SELRANGE
  // verilator lint_off WIDTH
  always @(posedge clk) begin
    automatic int wx[8];
    `checkh(arr8[3'bx01], 0);
    `checkh(arr8[3'bz01], 0);
    `checkh(an[3'b1z1], 0);
    `checkh(arr8[PX], 0);
    `checkh(arr8[PZ], 0);
    `checkh(arr8[PX^K1], 0);
    `checkh(an[PZ], 0);
    `checkh(arr8[K1], 11);
    // An index through a function call is not constant; its X bits take --x-assign's value
    `checkh(arr8[idf(PX)], arr8[5]);
    wx[3'bx01] = 4;
    wx[3'bz01] = 5;
    wx[PX] = 6;
    wx[PZ] = 7;
    foreach (wx[k]) `checkh(wx[k], 0);
  end
  // verilator lint_on WIDTH
  // verilator lint_on SELRANGE
endmodule
