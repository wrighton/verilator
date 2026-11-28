// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A signed constant with an X or Z sign bit extends that bit (IEEE 1800-2023 11.8.2)
module t;
  // verilator lint_off WIDTH
  localparam logic signed [3:0] PX = 3'sbx01;
  localparam logic signed [3:0] PZ = 3'sbz10;
  localparam logic [5:0] CX = 6'(3'sbx01);
  localparam logic signed [3:0] PU = 3'bx01;  // Unsigned, so zero-extended
  localparam logic [7:0] UZ = 4'bz;  // Unsigned, so zero-extended
  localparam logic [7:0] UZ1 = 1'bz;
  // verilator lint_on WIDTH

  logic signed [3:0] q;

  initial begin
    `checkh(PX, 4'bxx01);
    `checkh(PZ, 4'bzz10);
    `checkh(CX, 6'bxxxx01);
    `checkh(PU, 4'b0x01);
    `checkh(UZ, 8'b0000_zzzz);
    `checkh(UZ1, 8'b0000_000z);
    `checkh(UZ === 8'b0000_zzzz, 1'b1);
    `checkh(8'(2'bz1) === 8'b0000_00z1, 1'b1);
    q = 4'sb1101;
    // verilator lint_off WIDTH
    `checkh(q ==? 3'sbx01, 1'b1);
    `checkh(q inside {3'sbx01}, 1'b1);
    `checkh(q ==? 3'sbz11, 1'b0);
    `checkh(5'sb00010 inside {1'sbx}, 1'b1);
    // verilator lint_on WIDTH
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
