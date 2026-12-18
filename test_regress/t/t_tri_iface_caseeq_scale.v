// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An input port of an interface compared with z
interface ifc (
    input wire d
);
endinterface

// Instances each connected to one bit of wide nets, one driven by an input port that nothing
// drives and one with its top bit undriven
module wide #(
    parameter int N = 1
) (
    input wire [128*N-1:0] a
);
  wire [128*N-1:0] w;
  assign w = a;
  wire [128*N-1:0] p;
  assign p[128*N-2:0] = '0;
  wire [N-1:0] wz;
  wire [N-1:0] pz;
  for (genvar j = 0; j < N; ++j) begin : g
    ifc iw (w[j]);
    ifc ip (p[128*N-1-j]);
    assign wz[j] = iw.d === 1'bz;
    assign pz[j] = ip.d === 1'bz;
  end
endmodule

module t;
  localparam int N = 40;
  wire [128*N-1:0] und;
  wide #(.N(N)) u (.a(und));
  initial begin
    #1;
    `checkh(u.wz, '1);
    `checkh(u.pz[0], 1'b1);
    `checkh(u.pz[N-1:1], '0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
