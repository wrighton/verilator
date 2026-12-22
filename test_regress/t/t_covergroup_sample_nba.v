// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// sample() called after a nonblocking update of the sampled variable in the same block samples
// the value from before the update (IEEE 1800-2023 10.4.2), and after a blocking one the new value

module t;
  logic clk = 0;
  initial forever #5 clk = ~clk;
  int cyc = 0;

  logic [3:0] vn = 0;
  covergroup cgn;
    coverpoint vn {
      bins one = {1};
    }
  endgroup
  cgn cgn_inst = new;

  logic [3:0] vb = 0;
  covergroup cgb;
    coverpoint vb {
      bins one = {1};
    }
  endgroup
  cgb cgb_inst = new;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    vn <= 1;
    cgn_inst.sample();
    vb = 1;
    cgb_inst.sample();
  end

  always @(negedge clk) begin
    if (cyc == 1) begin
      `checkr(cgn_inst.get_inst_coverage(), 0.0);
      `checkr(cgb_inst.get_inst_coverage(), 100.0);
    end
    if (cyc == 2) begin
      `checkr(cgn_inst.get_inst_coverage(), 100.0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
