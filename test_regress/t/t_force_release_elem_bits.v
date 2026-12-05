// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

// Releasing bit ranges of an unpacked element forced as a whole frees those bits: they take
// the next assignment, the rest stay forced (forces of parts of variables are an extension)
module t;
  logic [7:0] arr[3];
  logic [7:0] cp[3];
  logic [69:0] wide[2];
  logic [7:0] grid[2][2];
  wire [7:0] net[2];
  logic [7:0] drv = 8'h3c;
  assign net[0] = drv;
  assign net[1] = ~drv;
  always_comb cp = arr;  // Reads the whole array

  initial begin
    arr = '{8'h00, 8'h00, 8'h00};
    wide = '{70'h0, 70'h0};
    grid = '{'{8'h00, 8'h00}, '{8'h00, 8'h00}};
    #1;
    // Upper then lower half of an element forced whole
    force arr[1] = 8'h66;
    #1;
    `checkh(arr[1], 8'h66);
    `checkh(cp[1], 8'h66);
    release arr[1][7:4];
    arr[1] = 8'h11;
    #1;
    `checkh(arr[1], 8'h16);
    `checkh(cp[1], 8'h16);
    release arr[1][3:0];
    arr[1] = 8'h22;
    #1;
    `checkh(arr[1], 8'h22);
    `checkh(cp[1], 8'h22);
    // One bit, then the whole element
    force arr[2] = 8'hf0;
    release arr[2][4];
    arr[2] = 8'h00;
    #1;
    `checkh(arr[2], 8'he0);
    `checkh(cp[2], 8'he0);
    release arr[2];
    arr[2] = 8'h05;
    #1;
    `checkh(arr[2], 8'h05);
    // A bit range forced over a whole element, released in the middle
    force arr[0] = 8'haa;
    force arr[0][3:2] = 2'b01;
    #1;
    `checkh(arr[0], 8'ha6);
    release arr[0][5:2];
    arr[0] = 8'h00;
    #1;
    `checkh(arr[0], 8'h82);
    `checkh(cp[0], 8'h82);
    release arr[0];
    arr[0] = 8'h7e;
    #1;
    `checkh(arr[0], 8'h7e);
    `checkh(cp[0], 8'h7e);
    // A wide element, released across a word boundary
    force wide[1] = 70'h3f_ffff_ffff_ffff_ffff;
    release wide[1][40:20];
    wide[1] = '0;
    #1;
    `checkh(wide[1], 70'h3f_ffff_fe00_000f_ffff);
    release wide[1];
    wide[1] = 70'h15;
    #1;
    `checkh(wide[1], 70'h15);
    // An element of a two-dimensional array
    force grid[1][0] = 8'h99;
    release grid[1][0][7:6];
    grid[1][0] = 8'h00;
    #1;
    `checkh(grid[1][0], 8'h19);
    `checkh(grid[1][1], 8'h00);
    release grid[1][0];
    // A net element returns to its driver
    force net[1] = 8'h00;
    #1;
    `checkh(net[1], 8'h00);
    release net[1][3:0];
    #1;
    `checkh(net[1], 8'h03);
    release net[1];
    #1;
    `checkh(net[1], 8'hc3);
    `checkh(net[0], 8'h3c);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
