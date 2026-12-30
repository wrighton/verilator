// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A nonblocking assignment overwrites the blocking assignments of the same time step (IEEE
// 1800-2023 4.4.2, 4.9.4), also those through a virtual interface.

interface ifc;
  int val = 0;
endinterface

module t;
  bit clk = 0;
  int cyc = 1;
  always @(posedge clk) cyc <= cyc + 1;

  // Test: in the process
  for (genvar i = 0; i < 6; ++i) begin : gen_process
    ifc u_ifc ();
    virtual ifc v_ifc = u_ifc;
    always @(posedge clk) v_ifc.val = 170;
    always @(posedge clk) v_ifc.val <= cyc;
    always @(negedge clk) `checkd(u_ifc.val, cyc - 1);
  end

  // Test: in a function it calls
  for (genvar i = 0; i < 1; ++i) begin : gen_func
    ifc u_ifc ();
    virtual ifc v_ifc = u_ifc;
    function automatic void set(int depth);
      if (depth > 0) set(depth - 1);
      else v_ifc.val = 170;
    endfunction
    always @(posedge clk) set(1);
    always @(posedge clk) v_ifc.val <= cyc;
    always @(negedge clk) `checkd(u_ifc.val, cyc - 1);
  end

  initial begin
    repeat (20) begin
      #1 clk = 1;
      #1 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
