// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Disables from inside a block, fork or task of one of another instance of the same module, or with
// the same name, end that and not the one they are in (IEEE 1800-2023 9.6.2, 23.6)
module sub #(
    parameter int ID = 0
) (
    input bit clk
);
  int n_block = 0, n_fork = 0, n_task = 0, n_infork = 0, n_zero = 0, n_defer = 0, n_name = 0;
  // Each adds 10 after, so what is around the target goes on
  always @(posedge clk) begin
    begin : b_block
      #1;
      if (ID == 0) disable t.u_sub1.b_block;
      #1;
      ++n_block;
    end
    n_block += 10;
  end
  always @(posedge clk) begin
    fork : f_fork
      begin
        #1;
        if (ID == 0) disable t.u_sub1.f_fork;
        #1;
        ++n_fork;
      end
      #3;
    join
    n_fork += 10;
  end
  task tk();
    #1;
    if (ID == 0) disable t.u_sub1.tk;
    #1;
    ++n_task;
  endtask
  always @(posedge clk) begin
    tk();
    n_task += 10;
  end
  always @(posedge clk) begin
    begin : b_infork
      fork
        begin
          #1;
          if (ID == 0) disable t.u_sub1.b_infork;
          #1;
          ++n_infork;
        end
        #3;
      join
    end
    n_infork += 10;
  end
  // Never executing when another process disables it
  always @(posedge clk) begin
    begin : b_zero
      if (ID == 0) disable t.u_sub1.b_zero;
      ++n_zero;
    end
    n_zero += 10;
  end
  function automatic void hit_defer();
    ++n_defer;
  endfunction
  always @(posedge clk) begin : b_defer
    assert #0 (0)
    else hit_defer();
    #0;
    if (ID == 0) disable t.u_sub1.b_defer;
  end
  // By the name of the module, always the own instance
  always @(posedge clk) begin
    begin : b_name
      #1;
      if (ID == 0) disable sub.b_name;
      #1;
      ++n_name;
    end
    n_name += 10;
  end
endmodule

// The same paths, but of the own instance
module own #(
    parameter int ID = 0
) (
    input bit clk
);
  int n_block = 0, n_fork = 0, n_task = 0, n_zero = 0;
  always @(posedge clk) begin
    begin : b_block
      #1;
      if (ID == 1) disable t.u_own1.b_block;
      #1;
      ++n_block;
    end
    n_block += 10;
  end
  always @(posedge clk) begin
    fork : f_fork
      begin
        #1;
        if (ID == 1) disable t.u_own1.f_fork;
        #1;
        ++n_fork;
      end
      #3;
    join
    n_fork += 10;
  end
  task tk();
    #1;
    if (ID == 1) disable t.u_own1.tk;
    #1;
    ++n_task;
  endtask
  always @(posedge clk) begin
    tk();
    n_task += 10;
  end
  always @(posedge clk) begin
    begin : b_zero
      if (ID == 1) disable t.u_own1.b_zero;
      ++n_zero;
    end
    n_zero += 10;
  end
endmodule

// Blocks and a task that cannot suspend, of the own instance and of another
module comb #(
    parameter int ID = 0
) (
    input bit clk,
    input bit en,
    input bit [7:0] a,
    output bit [7:0] y_own,
    output bit [7:0] y_other,
    output bit [7:0] y_latch
);
  int n_task = 0;
  always_comb begin : b_own
    y_own = a;
    if (en) disable t.u_comb0.b_own;
    y_own = a + 8'd1;
  end
  bit [7:0] y_next;
  task calc();
    y_next = a + 8'd1;
  endtask
  always_comb begin : b_other
    calc();
    y_other = a;
    if (en && ID == 0) disable t.u_comb1.b_other;
    y_other = y_next;
  end
  always_latch begin : b_latch
    if (!clk) begin
      y_latch = a;
      if (en) disable t.u_comb0.b_latch;
      y_latch = a + 8'd1;
    end
  end
  task tk();
    ++n_task;
    if (en) disable t.u_comb0.tk;
    n_task += 10;
  endtask
  always @(posedge clk) tk();
endmodule

// A path to its own instance from each needs no process for the block, so a 'wait fork' after the
// block still waits for processes made in it
module self (
    input bit en
);
  int n = 0;
  int t_waited = 0;
  initial begin
    begin : b
      fork
        #5 ++n;
      join_none
      #1;
      if (en) disable u_self.b;
      n += 10;
    end
    wait fork;
    t_waited = int'($time);
  end
endmodule

module self_above (
    input bit en
);
  self u_self (.en);
endmodule

// Instances whose paths differ only in what is an escaped identifier
module escaped (
    input bit en
);
  int n = 0;
  initial begin : b
    #1;
    if (en) disable t.p.q.b;
    #1;
    ++n;
  end
endmodule

module escaped_above;
  escaped q (.en(1'b0));
endmodule

// The path leads to the instance in the module of that name, not in the instance of that name
module named_leaf (
    input bit en
);
  int n = 0;
  initial begin : b
    #1;
    if (en) disable named.leaf.b;
    #1;
    ++n;
  end
endmodule

module named_inner (
    input bit en
);
  named_leaf leaf (.en);
endmodule

module named (
    input bit en
);
  named_inner named (.en);
  named_leaf leaf (.en(1'b0));
endmodule

module t;
  named u_named (.en(1'b1));
  escaped \p.q (.en(1'b1));
  escaped_above p ();
  self_above u_self0 (.en(1'b0));
  self_above u_self1 (.en(1'b1));
  bit clk = 1'b0;
  bit en = 1'b0;
  bit [7:0] a = 8'd5;
  bit [7:0] y_own0, y_own1, y_other0, y_other1, y_latch0, y_latch1;
  comb #(
      .ID(0)
  ) u_comb0 (
      .clk,
      .en,
      .a,
      .y_own(y_own0),
      .y_other(y_other0),
      .y_latch(y_latch0)
  );
  comb #(
      .ID(1)
  ) u_comb1 (
      .clk,
      .en,
      .a,
      .y_own(y_own1),
      .y_other(y_other1),
      .y_latch(y_latch1)
  );
  sub #(.ID(0)) u_sub0 (.clk);
  sub #(.ID(1)) u_sub1 (.clk);
  own #(.ID(0)) u_own0 (.clk);
  own #(.ID(1)) u_own1 (.clk);

  // Blocks with the same name in different processes
  int n_from = 0, n_named = 0;
  always @(posedge clk) begin : p_from
    begin : same
      #1;
      disable p_named.same;
      #1;
      ++n_from;
    end
  end
  always @(posedge clk) begin : p_named
    begin : same
      #2;
      ++n_named;
    end
    n_named += 10;
  end

  // And one in the other
  int n_inner = 0, n_mid = 0;
  always @(posedge clk) begin : outer
    begin : mid
      begin : outer
        #1;
        disable t.outer;
        ++n_inner;
      end
      ++n_mid;
    end
    ++n_mid;
  end

  initial begin
    for (int i = 0; i < 3; ++i) begin
      en = (i == 1);
      a = 8'd5 + 8'(i);
      #5 clk = 1'b1;
      `checkd(y_own0, a + (en ? 8'd0 : 8'd1));
      `checkd(y_own1, a + 8'd1);
      `checkd(y_other0, a + 8'd1);
      `checkd(y_other1, a + 8'd1);
      `checkd(y_latch0, a + (en ? 8'd0 : 8'd1));
      `checkd(y_latch1, a + 8'd1);
      #5 clk = 1'b0;
    end
    `checkd(u_named.named.leaf.n, 1);
    `checkd(u_named.leaf.n, 0);
    `checkd(\p.q .n, 1);
    `checkd(p.q.n, 0);
    `checkd(u_self0.u_self.n, 11);
    `checkd(u_self0.u_self.t_waited, 5);
    `checkd(u_self1.u_self.n, 0);
    `checkd(u_self1.u_self.t_waited, 1);
    `checkd(u_comb0.n_task, 23);
    `checkd(u_comb1.n_task, 33);
    `checkd(u_sub0.n_block, 33);
    `checkd(u_sub1.n_block, 30);
    `checkd(u_sub0.n_fork, 33);
    `checkd(u_sub1.n_fork, 30);
    `checkd(u_sub0.n_task, 33);
    `checkd(u_sub1.n_task, 30);
    `checkd(u_sub0.n_infork, 33);
    `checkd(u_sub1.n_infork, 30);
    `checkd(u_sub0.n_zero, 33);
    `checkd(u_sub1.n_zero, 33);
    `checkd(u_sub0.n_defer, 3);
    `checkd(u_sub1.n_defer, 0);
    `checkd(u_sub0.n_name, 30);
    `checkd(u_sub1.n_name, 33);
    `checkd(u_own0.n_block, 33);
    `checkd(u_own1.n_block, 30);
    `checkd(u_own0.n_fork, 33);
    `checkd(u_own1.n_fork, 30);
    `checkd(u_own0.n_task, 33);
    `checkd(u_own1.n_task, 30);
    `checkd(u_own0.n_zero, 33);
    `checkd(u_own1.n_zero, 30);
    `checkd(n_from, 3);
    `checkd(n_named, 30);
    `checkd(n_inner, 0);
    `checkd(n_mid, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
