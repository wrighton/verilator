// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forked processes with their own variables, in branches whose conditions depend on nets with
// constant drivers

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  bit clk = 0;
  always #5 clk = !clk;

  int cyc = 0;
  always @(negedge clk) ++cyc;

  wire off;
  assign off = 1'b0;
  wire [1:0] sel;
  assign sel = {off, clk};

  int never = 0;
  int sum = 0;

  always @(posedge clk) begin
    if (sel[1]) begin
      fork
        begin
          automatic int k = cyc;
          @(k or posedge clk) never += k;
        end
      join_none
    end
    if (sel[0]) begin
      fork
        begin
          automatic int k = cyc;
          #1 sum += k;
        end
      join_none
    end
  end

  initial begin
    if (sel[1]) begin
      fork
        begin
          automatic bit go = clk;
          @(posedge go) ++never;
        end
      join_none
    end
    #58;
    `checkd(cyc, 5);
    `checkd(never, 0);
    `checkd(sum, 15);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
