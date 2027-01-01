// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Event controls on expressions that never change, so never trigger (IEEE 1800-2023 9.4.2)
module Tied (
    input bit clk,
    input bit low,
    input logic four_low,
    input bit high
);
  int runs = 0;
  always @(low) runs = runs + 1;
  always @(negedge low) runs = runs + 1;
  always @(posedge (high | 1'b1)) runs = runs + 1;
  always @(negedge high) runs = runs + 1;
  // At zero from the start, as 'clk' is, though the port may start at X
  always @(negedge (clk & low)) runs = runs + 1;
  always @(clk & four_low) runs = runs + 1;
  always @(~low) runs = runs + 1;
endmodule

module Child #(
    parameter bit VALUE = 0
);
  localparam bit LOCAL = VALUE;
endmodule

// On parameters of instances in another module
module Other (
    input bit clk
);
  int runs = 0;
  always @(posedge t.child1.LOCAL) runs = runs + 1;
  always @(negedge t.child0.LOCAL) runs = runs + 1;
  always @(t.child0.LOCAL or t.child1.LOCAL) runs = runs + 1;
  always @(posedge (clk | t.child1.LOCAL)) runs = runs + 1;
  always @(negedge (clk & t.child0.LOCAL)) runs = runs + 1;
  // These do change
  int others = 0;
  always @(posedge (clk & t.child1.LOCAL)) others = others + 1;
  always @(posedge (clk | t.child0.LOCAL)) others = others + 1;
endmodule

module t;
  parameter int LIMIT = 3;
  localparam bit ON = LIMIT > 2;
  localparam bit OFF = !ON;

  bit two = 0;
  logic four = 0;
  bit never;
  assign never = 0;
  bit [2:0] part;
  assign part = (3'(two) ^ 3'h1) & 3'h2;

  // Constant whatever the variables are
  int runs[24] = '{default: 0};
  always @(two & 1'b0) runs[0]++;
  always @(posedge (two | 1'b1)) runs[1]++;
  always @(negedge (four & 1'b0)) runs[2]++;
  always @((3'(two) ^ 3'h1) & 3'h2) runs[3]++;
  always @(posedge ON) runs[4]++;
  always @(negedge OFF) runs[5]++;
  always @(ON) runs[6]++;
  always @(posedge (LIMIT > 2)) runs[7]++;
  always @(edge 1'b1) runs[8]++;
  always @(posedge 1'b1) runs[9]++;
  // A variable that starts at zero, and stays so
  always @(never) runs[10]++;
  always @(negedge never) runs[11]++;
  always @(negedge part[1]) runs[17]++;
  // Wider than 64 bits, and not integral
  always @(128'h1_0000_0000_0000_0000) runs[18]++;
  always @({65'h1, two} & 66'h2) runs[19]++;
  always @(1.5) runs[20]++;
  always @(two or 1.5) if (!two) runs[21]++;
  // Through the hierarchy
  always @(tied.low) runs[22]++;
  always @(negedge tied.low) runs[23]++;
  // In a process that waits
  initial @(posedge ON) runs[12]++;
  initial @(two & 1'b0) runs[13]++;
  initial begin
    fork
      @(negedge OFF);
      #3;
    join_any
    if ($time != 3) runs[14]++;
  end
  // The other events of the list still trigger
  int others = 0;
  always @(posedge two or posedge ON) others = others + 1;
  always @(four or ON) others = others + 1;
  // An expression that does change
  always @((3'(two) ^ 3'h1) & 3'h3) runs[15]++;
  always @(posedge (two & ON)) runs[16]++;

  Tied tied (
      .clk(two),
      .low(1'b0),
      .four_low(1'b0),
      .high(1'b1)
  );

  Child #(.VALUE(0)) child0 ();
  Child #(.VALUE(1)) child1 ();
  Other other (.clk(two));

  initial begin
    #1;
    foreach (runs[i]) `checkd(runs[i], 0);
    `checkd(others, 0);
    `checkd(tied.runs, 0);
    `checkd(other.runs, 0);
    `checkd(other.others, 0);
    two = 1;
    four = 1;
    #4;
    for (int i = 0; i < 15; ++i) `checkd(runs[i], 0);
    `checkd(runs[15], 1);
    `checkd(runs[16], 1);
    for (int i = 17; i < 24; ++i) `checkd(runs[i], 0);
    `checkd(others, 2);
    `checkd(tied.runs, 0);
    `checkd(other.runs, 0);
    `checkd(other.others, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
