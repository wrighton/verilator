// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Blocks with deferred assertion reports, some disables of which are not in the design. Of the
// disables, only those in the design flush a report (IEEE 1800-2023 16.4.4).

// Disables in generate constructs, some not in the design, depending on the parameters
module gen #(
    parameter int SEL = 0,
    parameter int LOOPS = 0
) (
    input bit clk
);
  int n_other = 0, n_wait = 0, n_label = 0, n_final = 0, n_loop = 0, n_two = 0;
  function automatic void hit_other();
    ++n_other;
  endfunction
  function automatic void hit_wait();
    ++n_wait;
  endfunction
  function automatic void hit_label();
    ++n_label;
  endfunction
  function automatic void hit_final();
    ++n_final;
  endfunction
  function automatic void hit_loop();
    ++n_loop;
  endfunction
  function automatic void hit_two();
    ++n_two;
  endfunction
  always @(posedge clk) begin : b_other
    assert #0 (0)
    else hit_other();
  end
  always @(posedge clk) begin : b_wait
    assert #0 (0)
    else hit_wait();
    #1;
  end
  always @(posedge clk) begin : b_label
    a_label : assert #0 (0)
    else hit_label();
  end
  always @(posedge clk) begin : b_final
    assert final (0)
    else hit_final();
  end
  always @(posedge clk) begin : b_loop
    assert #0 (0)
    else hit_loop();
  end
  always @(posedge clk) begin : b_two
    assert #0 (0)
    else hit_two();
  end
  if (SEL == 1) begin : g_if
    always @(posedge clk) begin
      #0;
      disable b_other;
      disable b_wait;
      disable b_two;
    end
  end
  case (SEL)
    1: begin : g_case
      always @(posedge clk) begin
        #0;
        disable b_label.a_label;
        disable b_final;
      end
    end
    default: ;
  endcase
  for (genvar i = 0; i < LOOPS; ++i) begin : g_for
    always @(posedge clk) begin
      #0;
      disable b_loop;
    end
  end
  // Of the two disables of the block this one is always in the design
  bit stay = 1'b0;
  always @(posedge clk) begin
    #0;
    if (stay) disable b_two;
  end
endmodule

interface iface (
    input bit clk
);
  int n_ifc = 0;
  function automatic void hit_ifc();
    ++n_ifc;
  endfunction
  always @(posedge clk) begin : b_ifc
    assert #0 (0)
    else hit_ifc();
  end
endinterface

// Not in the design, as its only instance is in a generate block that is not
module unreached (
    input bit clk
);
  always @(posedge clk) begin
    #0;
    disable t.b_up;
    disable t.u_gen0.b_other;
  end
endmodule

// Disables of a block in the instance above by its module name, from a module with one version
// for all instances (IEEE 1800-2023 23.8)
module below (
    input bit clk
);
  always @(posedge clk) begin
    #0;
    disable above.b_all;
  end
endmodule

module above #(
    parameter int P = 0
) (
    input bit clk
);
  int n_all = 0, n_one = 0, n_none = 0;
  function automatic void hit_all();
    ++n_all;
  endfunction
  function automatic void hit_one();
    ++n_one;
  endfunction
  function automatic void hit_none();
    ++n_none;
  endfunction
  always @(posedge clk) begin : b_all
    assert #0 (0)
    else hit_all();
  end
  always @(posedge clk) begin : b_one
    assert #0 (0)
    else hit_one();
  end
  always @(posedge clk) begin : b_none
    assert #0 (0)
    else hit_none();
  end
  below u_below (.clk);
  if (P == 1) begin : g_one
    always @(posedge clk) begin
      #0;
      disable above.b_one;
    end
  end
  if (P == 5) begin : g_none
    always @(posedge clk) begin
      #0;
      disable above.b_none;
    end
  end
endmodule

module t;
  bit clk = 1'b0;

  gen u_gen0 (.clk);
  gen #(
      .SEL(1),
      .LOOPS(2)
  ) u_gen1 (
      .clk
  );
  if (0) begin : g_unreached
    unreached u_unreached (.clk);
  end

  for (genvar i = 0; i < 3; ++i) begin : g_above
    above #(.P(i)) u_above (.clk);
  end

  // Blocks in an interface, disabled in none and in one of the instances
  iface u_ifc0 (.clk);
  iface u_ifc1 (.clk);
  if (0) begin : g_ifc0
    always @(posedge clk) begin
      #0;
      disable u_ifc0.b_ifc;
    end
  end
  else begin : g_ifc1
    always @(posedge clk) begin
      #0;
      disable u_ifc1.b_ifc;
    end
  end

  // Disabled only in a module that is not in the design
  int n_up = 0;
  function automatic void hit_up();
    ++n_up;
  endfunction
  always @(posedge clk) begin : b_up
    assert #0 (0)
    else hit_up();
  end

  // Disabled only in code that is never executed
  int n_const = 0;
  function automatic void hit_const();
    ++n_const;
  endfunction
  always @(posedge clk) begin : b_const
    assert #0 (0)
    else hit_const();
  end
  localparam bit NEVER = 1'b0;
  always @(posedge clk) begin
    #0;
    if (NEVER) disable b_const;
  end

  // Disabled only in a task and a function that are not in the design, or not called
  int n_task = 0, n_func = 0;
  function automatic void hit_task();
    ++n_task;
  endfunction
  function automatic void hit_func();
    ++n_func;
  endfunction
  always @(posedge clk) begin : b_task
    assert #0 (0)
    else hit_task();
  end
  always @(posedge clk) begin : b_func
    assert #0 (0)
    else hit_func();
  end
  if (0) begin : g_ftask
    task automatic off_task();
      disable b_task;
    endtask
    function automatic void off_func();
      disable b_func;
    endfunction
    always @(posedge clk) begin
      off_task();
      off_func();
    end
  end
  task automatic uncalled();
    disable b_task;
  endtask

  // An assertion in a task, its disable never executed
  int n_intask = 0;
  function automatic void hit_intask();
    ++n_intask;
  endfunction
  task check();
    a_intask : assert final (0)
    else hit_intask();
    if (NEVER) disable a_intask;
  endtask
  always @(posedge clk) check();

  // Blocks that are the statement of a fork branch
  int n_fork0 = 0, n_fork1 = 0;
  function automatic void hit_fork0();
    ++n_fork0;
  endfunction
  function automatic void hit_fork1();
    ++n_fork1;
  endfunction
  always @(posedge clk) begin
    fork
      begin : fb0
        assert #0 (0)
        else hit_fork0();
        #1;
      end
      begin : fb1
        assert #0 (0)
        else hit_fork1();
        disable fb1;
      end
    join
  end
  if (0) begin : g_fork
    always @(posedge clk) begin
      #0;
      disable fb0;
      disable fb1;
    end
  end

  // Violation reports of a unique case and a priority if are deferred too, though none is made
  // here
  int y = 0;
  bit [1:0] sel = 2'b01;
  always @(posedge clk) begin : b_unique
    unique case (1'b1)
      sel[0]: y = 1;
      sel[1]: y = 2;
    endcase
    priority if (sel[0]) y = 3;
    else if (sel[1]) y = 4;
  end
  if (0) begin : g_unique
    always @(posedge clk) disable b_unique;
  end

  initial begin
    for (int i = 1; i <= 4; ++i) begin
      #5;
      clk = 1'b1;
      #2;
      // No disable in the design
      `checkd(u_gen0.n_other, i);
      `checkd(u_gen0.n_wait, i);
      `checkd(u_gen0.n_label, i);
      `checkd(u_gen0.n_final, i);
      `checkd(u_gen0.n_loop, i);
      `checkd(n_up, i);
      `checkd(n_const, i);
      `checkd(n_task, i);
      `checkd(n_func, i);
      `checkd(n_intask, i);
      `checkd(n_fork0, i);
      `checkd(u_ifc0.n_ifc, i);
      // Every disable in the design
      `checkd(u_ifc1.n_ifc, 0);
      `checkd(u_gen1.n_other, 0);
      `checkd(u_gen1.n_wait, 0);
      `checkd(u_gen1.n_label, 0);
      `checkd(u_gen1.n_final, 0);
      `checkd(u_gen1.n_loop, 0);
      `checkd(u_gen1.n_two, 0);
      // One of two disables in the design
      `checkd(u_gen0.n_two, (i <= 2) ? i : 2);
      `checkd(n_fork1, 0);
      // Disabled in every instance, in one of them, and in none
      `checkd(g_above[0].u_above.n_all, 0);
      `checkd(g_above[1].u_above.n_all, 0);
      `checkd(g_above[2].u_above.n_all, 0);
      `checkd(g_above[0].u_above.n_one, i);
      `checkd(g_above[1].u_above.n_one, 0);
      `checkd(g_above[2].u_above.n_one, i);
      `checkd(g_above[0].u_above.n_none, i);
      `checkd(g_above[1].u_above.n_none, i);
      `checkd(g_above[2].u_above.n_none, i);
      if (i == 2) u_gen0.stay = 1'b1;
      #3;
      clk = 1'b0;
    end
    `checkd(y, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
