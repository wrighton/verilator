// DESCRIPTION: Verilator: Hierarchical block outputs of declared signedness, extended
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024 Antmicro
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%0x exp=%0x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);
  logic signed [31:0] in = 3;
  logic signed [31:0] out;
  // Ports of declared signedness, extended into wider nets
  logic [79:0] time_signed_wide;
  logic [47:0] integer_unsigned_wide;

  // verilator lint_off WIDTH
  sub sub (
      .in(in),
      .out(out),
      .time_signed_out(time_signed_wide),
      .integer_unsigned_out(integer_unsigned_wide)
  );
  // verilator lint_on WIDTH

  always_ff @(posedge clk) begin
    `checkh(time_signed_wide, 80'hffff_ffff_ffff_ffff_fffe);
    `checkh(integer_unsigned_wide, 48'h0000_ffff_fffd);
    if (out == -3) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

module sub (
    input logic signed [31:0] in,
    output logic signed [31:0] out,
    output time signed time_signed_out,
    output integer unsigned integer_unsigned_out
);  /*verilator hier_block*/
  assign out = -in;
  assign time_signed_out = -64'sd2;
  assign integer_unsigned_out = -32'sd3;
endmodule
