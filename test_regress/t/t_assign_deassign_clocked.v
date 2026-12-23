// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A deassigned variable keeps its value until the next assignment, and a procedural assign
// overrides the writes made while it is active (IEEE 1800-2023 10.6.1), also those of clocked code

module t;
  logic clk = 0;
  logic [6:0] src = 7'h17;
  logic [6:0] data = 7'h01;

  logic [6:0] vec = 7'h04;
  logic [94:0] wide = 95'h04;
  logic [6:0] nba = 7'h04;
  logic [6:0] unclocked = 7'h04;
  wire [6:0] vec_inv = ~vec;

  always @(posedge clk) begin
    vec = data;
    wide = 95'(data);
    nba <= data;
  end

  task clock;
    #1 clk = 1;
    #1 clk = 0;
    #1;
  endtask

  task check(logic [6:0] exp);
    #1;
    `checkh(vec, exp);
    `checkh(vec_inv, ~exp);
    `checkh(wide, 95'(exp));
    `checkh(nba, exp);
  endtask

  initial begin
    // Not written by clocked code yet
    #1;
    assign vec = src;
    assign wide = 95'(src);
    assign nba = src;
    assign unclocked = src;
    check(7'h17);
    `checkh(unclocked, 7'h17);
    deassign vec;
    deassign wide;
    deassign nba;
    deassign unclocked;
    check(7'h17);
    `checkh(unclocked, 7'h17);
    src = 7'h22;
    check(7'h17);
    clock;
    check(7'h01);

    // Written while assigned
    assign vec = src;
    assign wide = 95'(src);
    assign nba = src;
    data = 7'h05;
    clock;
    check(7'h22);
    deassign vec;
    deassign wide;
    deassign nba;
    check(7'h22);
    clock;
    check(7'h05);

    // Deassigned while forced
    assign vec = src;
    assign wide = 95'(src);
    assign nba = src;
    force vec = 7'h33;
    force wide = 95'h33;
    force nba = 7'h33;
    deassign vec;
    deassign wide;
    deassign nba;
    clock;
    check(7'h33);
    release vec;
    release wide;
    release nba;
    check(7'h33);
    clock;
    check(7'h05);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
