// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill in combinational logic, also of a task, beside one in the action block of an
// assertion, in either order: each ends the attempts in flight (IEEE 1800-2023 20.11), and builds
// with default warnings
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  int fails_a[41];
  int fails_b[41];
  int passes[41];
  task kill_at(int when_cyc);
    if (cyc == when_cyc) $assertkill;
  endtask
  // Killed before cycles 4 and 27
  always_comb if (cyc == 4) $assertkill;
  always_comb kill_at(27);
  // Killed at the end of cycles 14 and 24
  assert property (@(posedge clk) cyc != 14)
  else $assertkill;
  cover property (@(posedge clk) cyc == 24) $assertkill;
  // Every attempt fails two cycles after its start
  assert property (@(posedge clk) 1 |=> ##1 0)
  else ++fails_a[cyc];
  assert property (@(posedge clk) 1 |-> ##[1:2] 0)
  else ++fails_b[cyc];
  cover property (@(posedge clk) 1 ##2 1) ++passes[cyc];
  always @(negedge clk) begin
    ++cyc;
    // Checking is off from a kill to the next of these
    if (cyc == 10 || cyc == 20 || cyc == 30) $asserton;
    if (cyc == 40) begin
      // The attempts from cycles 0, 10, 20 and 30 on end after two cycles, up to a kill
      for (int i = 0; i < 40; ++i) begin
        automatic int due = int'(i inside {2, 3, [12:14], [22:24], [32:39]});
        `checkd(fails_a[i], due);
        `checkd(fails_b[i], due);
        `checkd(passes[i], due);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
