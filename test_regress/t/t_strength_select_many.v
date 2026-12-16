// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Drivers of a strength of each bit of a wide net, resolved with a driver of each bit

module t;
  localparam int N = 8192;
  logic [N-1:0] d = '0;
  logic [N-1:0] e = '0;
  wire [N-1:0] n;
  for (genvar i = 0; i < N; ++i) begin : g_bit
    assign (weak0, weak1) n[i] = d[i];
    assign n[i] = e[i] ? !d[i] : 1'bz;
  end
  initial begin
    #1;
    `checkh(n, {N{1'b0}});
    e = {N / 2{2'b01}};
    #1;
    `checkh(n, {N / 2{2'b01}});
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
