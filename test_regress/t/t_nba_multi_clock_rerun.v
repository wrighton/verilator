// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Variables written by nonblocking assignments under two clocks. A clock whose block writes
// nothing leaves the variable as it is, and an update is kept when the clock of its block rises
// again in the same time step, together with the other clock (IEEE 1800-2023 4.4, 10.4.2)

module t;
  bit a = 0;
  bit b = 0;
  bit wrA = 0;
  bit wrB = 0;
  bit [7:0] data = 0;
  logic [7:0] kept = 8'h5a;
  logic [7:0] twice = 8'ha5;
  bit d = 0;
  int nD = 0;
  int risesA = 0;
  int risesB = 0;

  always @(posedge a) begin
    ++risesA;
    d = ~d;  // Starts the block below
    if (wrA) kept <= data;
  end
  always @(posedge b) begin
    ++risesB;
    if (wrB) kept[3:0] <= ~data[3:0];
  end

  // Writes only when its clock rises first in a time step
  bit first = 1;
  always @(posedge a) begin
    if (first) twice <= data;
    first = 0;
  end
  always @(posedge b) if (wrB) twice[7:4] <= ~data[7:4];

  always @(d or first) ++nD;

  initial begin
    // Nothing is written yet
    first = 0;
    #1 a = 1;
    #1;
    `checkh(kept, 8'h5a);
    a = 0;
    #1 b = 1;
    #1;
    `checkh(kept, 8'h5a);
    `checkh(twice, 8'ha5);
    b = 0;
    for (int i = 0; i < 20; ++i) begin
      #1;
      data = 8'(i * 37 + 11);
      first = 1;
      wrA = 1;
      wrB = i[1];
      a = 1;
      #0 a = 0;
      wrA = 0;
      #0;
      // The first clock again, with the second one
      a = 1;
      b = 1;
      #1;
      `checkh(kept, (i[1] ? {data[7:4], ~data[3:0]} : data));
      `checkh(twice, (i[1] ? {~data[7:4], data[3:0]} : data));
      a = 0;
      b = 0;
    end
    `checkh(risesA, 41);
    `checkh(risesB, 21);
    if (nD == 0) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
