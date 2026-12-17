// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A variable released through VPI keeps its forced value until it is next assigned (IEEE
// 1800-2023 10.6.2), also one that may hold z
module t;
  import "DPI-C" context function void force_pz(int value);
  import "DPI-C" context function void release_pz();

  logic clk = 1'b0;
  logic en = 1'b1;
  logic [1:0] pz  /*verilator public_flat_rw*/  /*verilator forceable*/;
  always_ff @(posedge clk) pz <= en ? 2'b10 : 2'bzz;
  wire isz = pz === 2'bzz;

  initial begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
    `checkh(pz, 2'b10);
    `checkh(isz, 1'b0);
    force_pz(1);
    #1;
    `checkh(pz, 2'b01);
    release_pz();
    #1;
    `checkh(pz, 2'b01);
    clk = 1'b1;
    #1;
    `checkh(pz, 2'b10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
