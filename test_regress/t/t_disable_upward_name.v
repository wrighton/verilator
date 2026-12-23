// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Disables by a plain name of blocks, forks and tasks in the module above, or above that (IEEE
// 1800-2023 23.8), each in the instance the disabling one is in
module child (
    input bit clk,
    input bit en
);
  function automatic void kill_func();
    disable b_func;
  endfunction
  always @(posedge clk) begin
    #1;
    if (en) begin
      disable b_block;
      disable f_fork;
      disable tk;
      kill_func();
      disable b_local;
    end
  end
  always @(posedge clk) begin
    #0;
    if (en) disable b_defer;
  end
  // Hides that of the module above
  int n_local = 0;
  always begin : b_local
    @(posedge clk);
    #2;
    ++n_local;
  end
endmodule

module between (
    input bit clk,
    input bit en
);
  child u_child (.*);
endmodule

module parent #(
    parameter int P = 0
) (
    input bit clk
);
  int n_block = 0, n_fork = 0, n_task = 0, n_func = 0, n_defer = 0, n_local = 0;
  always begin : b_block
    @(posedge clk);
    #2;
    ++n_block;
  end
  always @(posedge clk)
    fork : f_fork
      #2 ++n_fork;
    join
  task tk();
    #2;
    ++n_task;
  endtask
  always @(posedge clk) tk();
  always begin : b_func
    @(posedge clk);
    #2;
    ++n_func;
  end
  function automatic void hit_defer();
    ++n_defer;
  endfunction
  always @(posedge clk) begin : b_defer
    assert #0 (0)
    else hit_defer();
  end
  always begin : b_local
    @(posedge clk);
    #2;
    ++n_local;
  end
  if (P < 2) begin : g_child
    child u_child (
        .clk,
        .en(P == 1)
    );
  end
  else begin : g_between
    between u_between (
        .clk,
        .en(P == 3)
    );
  end
endmodule

// In a generate block of the module above, built or not
module gen #(
    parameter bit BUILT = 0
) (
    input bit clk
);
  int n_gen = 0;
  if (BUILT) begin : g_built
    always begin : b_gen
      @(posedge clk);
      #2;
      ++n_gen;
    end
    gen_child u_gen_child (.clk);
  end
endmodule

class Base #(
    int K = 0
);
endclass

module gen_child (
    input bit clk
);
  // In a class with a parameterized base
  class Killer extends Base #(1);
    task kill();
      disable b_gen;
    endtask
  endclass
  Killer killer = new;
  int n_kill = 0;
  always @(posedge clk) begin
    #1;
    ++n_kill;
    if (n_kill == 2) killer.kill();
  end
endmodule

// Below two modules, with a block that is never executing when disabled
module child2 (
    input bit clk
);
  always @(posedge clk) disable b_zero;
endmodule

module above1 (
    input bit clk
);
  int n_zero = 0;
  always @(posedge clk) begin : b_zero
    ++n_zero;
  end
  child2 u_child2 (.clk);
endmodule

module above2 (
    input bit clk
);
  int n_zero = 0;
  always @(posedge clk) begin : b_zero
    n_zero += 10;
  end
  child2 u_child2 (.clk);
endmodule

// The instance in the module above has the name of that module
module same (
    input bit clk,
    input bit en
);
  int n_name = 0, n_path = 0;
  always begin : b_name
    @(posedge clk);
    #2;
    ++n_name;
  end
  always begin : b_path
    @(posedge clk);
    #2;
    ++n_path;
  end
  same_child same (.*);
endmodule

module same_child (
    input bit clk,
    input bit en
);
  always @(posedge clk) begin
    #1;
    if (en) disable b_name;
    if (en) disable same.b_path;
  end
endmodule

module t;
  bit clk = 1'b0;
  always #5 clk = ~clk;  // Rises 3 times

  parent #(.P(0)) u_p0 (.clk);
  parent #(.P(1)) u_p1 (.clk);
  parent #(.P(2)) u_p2 (.clk);
  parent #(.P(3)) u_p3 (.clk);

  gen #(.BUILT(0)) u_gen0 (.clk);
  gen #(.BUILT(1)) u_gen1 (.clk);
  same u_same0 (.clk, .en(1'b1));
  same u_same1 (.clk, .en(1'b0));
  above1 u_above1 (.clk);
  above2 u_above2 (.clk);

  initial begin
    #30;
    `checkd(u_gen0.n_gen, 0);
    `checkd(u_gen1.n_gen, 2);
    `checkd(u_same0.n_name, 0);
    `checkd(u_same0.n_path, 0);
    `checkd(u_same1.n_name, 3);
    `checkd(u_same1.n_path, 3);
    `checkd(u_above1.n_zero, 3);
    `checkd(u_above2.n_zero, 30);
    `checkd(u_p0.n_block, 3);
    `checkd(u_p1.n_block, 0);
    `checkd(u_p2.n_block, 3);
    `checkd(u_p3.n_block, 0);
    `checkd(u_p0.n_fork, 3);
    `checkd(u_p1.n_fork, 0);
    `checkd(u_p2.n_fork, 3);
    `checkd(u_p3.n_fork, 0);
    `checkd(u_p0.n_task, 3);
    `checkd(u_p1.n_task, 0);
    `checkd(u_p2.n_task, 3);
    `checkd(u_p3.n_task, 0);
    `checkd(u_p0.n_func, 3);
    `checkd(u_p1.n_func, 0);
    `checkd(u_p2.n_func, 3);
    `checkd(u_p3.n_func, 0);
    `checkd(u_p0.n_defer, 3);
    `checkd(u_p1.n_defer, 0);
    `checkd(u_p2.n_defer, 3);
    `checkd(u_p3.n_defer, 0);
    `checkd(u_p1.n_local, 3);
    `checkd(u_p1.g_child.u_child.n_local, 0);
    `checkd(u_p0.g_child.u_child.n_local, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
