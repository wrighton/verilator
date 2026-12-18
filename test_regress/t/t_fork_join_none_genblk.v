// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub (
    input clk
);
endmodule

module t;
  logic clk_a = 0;
  logic clk_b = 0;
  int sum[2];
  int top_sum = 0;
  int nested_sum[2];
  string names[2];
  string task_names[2];
  string top;
  initial top = $sformatf("%m");

  // A captured fork of the module, before the generate blocks, stays in the module
  initial begin
    automatic int k = 1;
    fork
      forever @(posedge clk_a) top_sum += k;
    join_none
  end

  // An instance of the module of the same name as those of the blocks, which their
  // references do not resolve to
  sub u (.clk(clk_b));

  // A process of a join_none fork in a generate block, capturing a local, waits on the clock
  // of an instance in its block by a hierarchical reference, also of a join_any fork in a
  // nested block, of an instance of a name the module has not, where %m is the name of its
  // block
  for (genvar i = 0; i < 2; ++i) begin : g
    sub u (.clk(i ? clk_b : clk_a));
    sub v (.clk(i ? clk_b : clk_a));
    task automatic name_task();
      task_names[i] = $sformatf("%m");
    endtask
    initial begin
      automatic int k = i + 10;
      name_task();
      fork
        forever
        @(posedge u.clk) begin
          sum[i] += k;
          names[i] = $sformatf("%m");
        end
      join_none
    end
    for (genvar j = 0; j < 1; ++j) begin : h
      initial begin
        automatic int m = i + 100;
        fork
          @(posedge v.clk) nested_sum[i] += m;
        join_any
      end
    end
  end

  initial begin
    #1 clk_a = 1;
    #1;
    `checkd(nested_sum[0], 100);
    `checkd(nested_sum[1], 0);
    clk_b = 1;
    #1 clk_b = 0;
    #1 clk_b = 1;
    #1;
    `checkd(sum[0], 10);
    `checkd(sum[1], 22);
    `checkd(top_sum, 1);
    `checkd(nested_sum[0], 100);
    `checkd(nested_sum[1], 101);
    `checks(names[0], {top, ".g[0]"});
    `checks(names[1], {top, ".g[1]"});
    `checks(task_names[0], {top, ".g[0].name_task"});
    `checks(task_names[1], {top, ".g[1].name_task"});
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
