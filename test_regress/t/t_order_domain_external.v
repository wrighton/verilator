// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Logic reading variables written by suspendable code, so sensitive to what that code waits
// on, with and without clocked variables, and logic reading the array it partially writes,
// whose other elements change more often than the index it reads, so sensitive to the array

module t (
    output int y1,
    output int y2,
    output logic [7:0] va_rd
);
  logic clk = 0;
  event e;
  int x = 0;  // Written by suspendable code
  int z = 0;  // Clocked


  // Reads only a variable written by suspendable code
  assign y1 = x + 1;
  // Reads it and a clocked variable
  assign y2 = x + z;

  always @(posedge clk) z <= z + 10;

  // Reads the array it partially writes
  logic clk2 = 0;
  always #1 clk2 = ~clk2;
  int cyc2 = 0;
  logic [31:0] crc = 32'h5aef0c8d;
  logic [1:0] idx = 0;
  always @(posedge clk2) begin
    cyc2 <= cyc2 + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    if (cyc2[1:0] == 2'd3) idx <= idx + 2'd1;
  end
  // verilator lint_off UNOPTFLAT
  logic [7:0] va[4];
  // verilator lint_on UNOPTFLAT
  assign va[2] = crc[23:16];
  assign va[3] = crc[31:24];
  always_comb begin
    va[0] = 8'h11;
    va[1] = 8'h22;
    va_rd = va[idx];
  end
  always @(posedge clk2) begin
    `checkd(va_rd, idx[1] ? (idx[0] ? crc[31:24] : crc[23:16]) : (idx[0] ? 8'h22 : 8'h11));
  end

  initial begin
    #1 x = 5;
    @(e);
    x = 7;
  end

  initial begin
    #2;
    `checkd(y1, 6);
    `checkd(y2, 5);
    clk = 1;
    #1;
    `checkd(y2, 15);
    ->e;
    #1;
    `checkd(y1, 8);
    `checkd(y2, 17);
    // Let the array and its index change for some cycles
    #40;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
