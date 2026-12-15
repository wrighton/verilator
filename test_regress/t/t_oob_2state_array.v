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

  // Index bits beyond those addressing an element still select out of range (IEEE 1800-2023 7.4.5)
  int arr8[8] = '{10, 11, 12, 13, 14, 15, 16, 17};
  int arr10[10] = '{20, 21, 22, 23, 24, 25, 26, 27, 28, 29};
  int an[-2:5] = '{98, 99, 100, 101, 102, 103, 104, 105};
  function automatic int nine();
    return 9;
  endfunction
  // verilator lint_off WIDTH
  // An index narrower than one addressing every element still selects elements past its own
  // range's end, of arrays whose size is not a power of two
  int a3[3] = '{30, 31, 32};
  int a5[5] = '{50, 51, 52, 53, 54};
  int a10[10] = '{60, 61, 62, 63, 64, 65, 66, 67, 68, 69};
  int nb5[5];
  always @(posedge clk) begin
    automatic bit n1 = idx[0];
    automatic bit [1:0] n2 = 2'(idx);
    automatic bit [2:0] n3 = 3'(idx + 5);
    automatic int w5[5];
    automatic int w10[10];
    `checkh(a3[n1], 30 + 32'(n1));
    `checkh(a5[n1], 50 + 32'(n1));
    `checkh(a5[n2], 50 + 32'(n2));
    `checkh(a10[n2], 60 + 32'(n2));
    `checkh(a10[n3], 60 + 32'(n3));
    w5[n2] = 7;
    `checkh(w5[n2], 7);
    w10[n3] = 8;
    `checkh(w10[n3], 8);
    w5[2'(unsigned'(idx+1))] = 9;
    `checkh(w5[2'(unsigned'(idx+1))], 9);
    nb5[n2] <= idx + 100;
  end
  always @(negedge clk) begin
    if (idx > 0) `checkh(nb5[2'(unsigned'(idx-1))], idx + 99);
  end

  always @(posedge clk) begin
    automatic logic [99:0] widx = 100'(idx) << 64;
    automatic logic signed [2:0] sidx = 3'(idx - 4);
    automatic int wr8[8];
    automatic int wrs[8];
    automatic bit signed [1:0] s2 = 2'(idx - 2);
    automatic int unsigned uwrap = 32'hffff_fffe + idx;
    `checkh(arr8[idx+9], 0);
    `checkh(arr8[8'(idx+8)], 0);
    `checkh(arr8[64'(idx)+64'h1_0000_0000], 0);
    `checkh(arr8[widx], idx == 0 ? 10 : 0);
    `checkh(arr10[idx+16], 0);
    `checkh(an[sidx], sidx >= -2 ? 100 + 32'(sidx) : 0);
    `checkh(arr8[64'(idx)], 10 + idx);
    // A negative index, and an index past the end once offset by the low bound, select no element
    `checkh(arr8[s2], s2 >= 0 ? 10 + 32'(s2) : 0);
    `checkh(an[uwrap], uwrap <= 5 ? 100 + uwrap : 0);
    wrs[s2] = 3;
    `checkh(wrs[2], 0);
    `checkh(wrs[3], 0);
    // Indices that are not constant, though no variable is read
    `checkh(arr8[$urandom_range(9, 9)], 0);
    `checkh(arr8[$stime+9], 0);
    `checkh(arr8[nine()], 0);
`ifdef VERILATOR
    begin
      int fromC;
      fromC = arr8[$c32("9")];
      `checkh(fromC, 0);
    end
`endif
    wr8[idx+8] = 1;
    wr8[widx+100'(idx)] = 2;
    `checkh(wr8[idx], idx == 0 ? 2 : 0);
  end
  // verilator lint_on WIDTH

  // An index with X or Z bits selects no element (IEEE 1800-2023 7.4.6), also one from a
  // parameter, which t_oob_2state_array_nocbd checks with no V3Const pass folding it first
  localparam logic [2:0] PX = 3'bx01;
  localparam logic [2:0] PZ = 3'bz10;
  localparam logic [2:0] K1 = 3'd1;
  // verilator lint_off SELRANGE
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
    wx[3'bx01] = 4;
    wx[3'bz01] = 5;
    wx[PX] = 6;
    wx[PZ] = 7;
    foreach (wx[k]) `checkh(wx[k], 0);
  end
  // verilator lint_on SELRANGE
endmodule
