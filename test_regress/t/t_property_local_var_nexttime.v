// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A local variable read in a nexttime, a fixed number of cycles after its assignment, has the
// value of its attempt (IEEE 1800-2023 16.10, 16.12.10)
module t (
    input clk
);
  int cyc = 0;
  logic req;
  logic [7:0] id;
  int fails = 0;
  int failCyc = 0;

  always_comb begin
    req = cyc == 3 || cyc == 7;
    id = cyc == 3 ? 8'd5 : cyc == 5 ? 8'd5 : cyc == 7 ? 8'd9 : cyc == 9 ? 8'd4 : 8'd0;
  end

  property p_nexttime;
    logic [7:0] v;
    @(posedge clk) (req, v = id) |-> nexttime [2] (id == v);
  endproperty
  assert property (p_nexttime)
  else begin
    ++fails;
    failCyc = $sampled(cyc);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 20) begin
      `checkd(fails, 1);
      `checkd(failCyc, 9);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
