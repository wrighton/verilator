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

class Cls;
  string fork_name;
  string own_name;
  task automatic run(int k);
    own_name = $sformatf("%m");
    fork
      begin
        #1;
        if (k == 1) fork_name = $sformatf("%m");
      end
    join_none
  endtask
endclass

module t;
  logic clk_a = 0;
  logic clk_b = 0;
  int sum[2];
  int top_sum = 0;
  int nested_sum[2];
  int outer_sum[2];
  string names[2];
  string block_names[2];
  string gen_nested_names[2];
  int gen_nested_edges[2];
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
  // nested generate block, of an instance there of a name the module has not, where %m is the
  // name of the scope of its fork
  for (genvar i = 0; i < 2; ++i) begin : g
    sub u (.clk(i ? clk_b : clk_a));
    sub v (.clk(i ? clk_b : clk_a));
    task automatic name_task();
      task_names[i] = $sformatf("%m");
    endtask
    initial begin
      automatic int k = i + 10;
      block_names[i] = $sformatf("%m");
      name_task();
      fork
        forever
        @(posedge u.clk) begin
          sum[i] += k;
          names[i] = $sformatf("%m");
        end
      join_none
      // Also of a fork capturing a local in such a process
      fork
        begin
          fork
            forever
            @(posedge u.clk) begin
              gen_nested_edges[i] += k;
              gen_nested_names[i] = $sformatf("%m");
            end
          join_none
        end
      join_none
    end
    for (genvar j = 0; j < 1; ++j) begin : h
      sub w (.clk(i ? clk_b : clk_a));
      initial begin
        automatic int m = i + 100;
        fork
          @(posedge w.clk) nested_sum[i] += m;
        join_any
      end
      // Also of an instance of the enclosing block
      initial begin
        automatic int m = i + 1000;
        fork
          @(posedge v.clk) outer_sum[i] += m;
        join_any
      end
    end
  end

  // %m in a process of a fork capturing a local is the name of the scope of the fork, as of a
  // statement there, also in a task, a named block or fork, a block in the process, or a class
  string spawn_name;
  string spawn_fork_name;
  task automatic spawn(int k);
    spawn_name = $sformatf("%m");
    fork
      begin
        #1;
        if (k == 1) spawn_fork_name = $sformatf("%m");
      end
    join_none
  endtask
  string nb_name;
  string nfk_name;
  string inner_name;
  string dfk_name;
  string dfork_name;
  string dfork_plain_name;
  int sfk_cs;
  initial begin : nb
    automatic int k = 1;
    nb_name = $sformatf("%m");
    fork : nfk
      begin
        #1;
        if (k == 1) nfk_name = $sformatf("%m");
      end
    join_none
    fork
      begin : inner
        #1;
        if (k == 1) inner_name = $sformatf("%m");
      end
    join_none
    // Also of a fork of declarations, named or not, as of a process of it capturing none
    fork : dfk
      automatic int q = k;
      begin
        #1;
        if (q == 1) dfk_name = $sformatf("%m");
      end
    join_none
    // A static variable of a fork of declarations is named in its scope
    fork : sfk
      automatic int a = 7;
      static int cs = 8;
      #1 cs = cs + a;
    join
    sfk_cs = nb.sfk.cs;
    for (int i = 0; i < 1; ++i) begin
      fork
        automatic int j = i + 1;
        begin
          #1;
          if (j == 1) dfork_name = $sformatf("%m");
        end
        dfork_plain_name = $sformatf("%m");
      join_none
    end
  end
  string block_name;
  string block_fork_name;
  string nested_fork_name;
  string nested2_fork_name;
  initial begin
    automatic int k = 1;
    block_name = $sformatf("%m");
    fork
      begin
        #1;
        if (k == 1) block_fork_name = $sformatf("%m");
        // Also of forks capturing a local in such processes
        fork
          begin
            #1;
            if (k == 1) nested_fork_name = $sformatf("%m");
            fork
              begin
                #1;
                if (k == 1) nested2_fork_name = $sformatf("%m");
              end
            join_none
          end
        join_none
      end
    join_none
  end
  Cls c = new;
  initial begin
    spawn(1);
    c.run(1);
  end

  initial begin
    #1 clk_a = 1;
    #1;
    `checkd(nested_sum[0], 100);
    `checkd(nested_sum[1], 0);
    `checkd(outer_sum[0], 1000);
    `checkd(outer_sum[1], 0);
    clk_b = 1;
    #1 clk_b = 0;
    #1 clk_b = 1;
    #1;
    `checkd(sum[0], 10);
    `checkd(sum[1], 22);
    `checkd(top_sum, 1);
    `checkd(nested_sum[0], 100);
    `checkd(nested_sum[1], 101);
    `checkd(outer_sum[0], 1000);
    `checkd(outer_sum[1], 1001);
    `checks(names[0], block_names[0]);
    `checks(names[1], block_names[1]);
    `checks(gen_nested_names[0], block_names[0]);
    `checks(gen_nested_names[1], block_names[1]);
    `checkd(gen_nested_edges[0], 10);
    `checkd(gen_nested_edges[1], 22);
    `checks(task_names[0], {top, ".g[0].name_task"});
    `checks(task_names[1], {top, ".g[1].name_task"});
    `checks(spawn_fork_name, spawn_name);
    `checks(spawn_name, {top, ".spawn"});
    `checks(nfk_name, {nb_name, ".nfk"});
    `checks(inner_name, {nb_name, ".inner"});
    `checks(block_fork_name, block_name);
    `checks(nested_fork_name, block_name);
    `checks(nested2_fork_name, block_name);
    `checks(dfk_name, {nb_name, ".dfk"});
    `checks(dfork_name, dfork_plain_name);
    `checkd(sfk_cs, 15);
    `checks(c.fork_name, c.own_name);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
