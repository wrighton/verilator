// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t #(
    parameter int N = 64
) (
    input [15:0] a,
    input [16:0] b,
    output [N*16-1:0] o,
    output [N*17-1:0] p
);
  // Copies within words, and copies straddling them
  assign o = {N{a}};
  assign p = {N{b}};
endmodule

// Checks each copy against the operand, with copies in a last word partly used
module t_check #(
    parameter int N = 65
);
  logic [15:0] a = 16'h3a5c;
  logic [16:0] b = 17'h16c93;
  wire [N*16-1:0] o;
  wire [N*17-1:0] p;
  t #(N) u (
      .a(a),
      .b(b),
      .o(o),
      .p(p)
  );
  initial begin
    repeat (4) begin
      #1;
      for (int i = 0; i < N; ++i) begin
        `checkh(o[i*16+:16], a);
        `checkh(p[i*17+:17], b);
      end
      a = {a[14:0], a[15] ^ a[4]};
      b = {b[15:0], b[16] ^ b[13]};
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
