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

// All calls and processes share the one variable (IEEE 1800-2023 6.21), so each reads what the
// last write left, by whichever of them it was

package shared_pkg;
  int by_recursion;
  function automatic int recurse(int n);
    by_recursion = n;
    if (n > 0) void'(recurse(n - 1));
    return by_recursion;
  endfunction

  int by_virtual;
  int by_method;
  int by_task;
  int task_saw;
  int by_moving;
  int by_waiting;
endpackage

class Base;
  // Calls itself through a method that only the derived class overrides so
  virtual function int recurse_a(int n);
    shared_pkg::by_virtual = n;
    if (n > 0) void'(recurse_b(n - 1));
    return shared_pkg::by_virtual;
  endfunction
  virtual function int recurse_b(int n);
    return 0;
  endfunction

  function int even(int n);
    return n > 0 ? odd(n - 1) : 0;
  endfunction
  function int odd(int n);
    shared_pkg::by_method = n;
    if (n > 0) void'(even(n));
    return shared_pkg::by_method;
  endfunction

  static int member;
  static int member_saw;
  task run(int id);
    shared_pkg::by_task = id;
    member = id;
    #5;
    if (id == 1) begin
      shared_pkg::task_saw = shared_pkg::by_task;
      member_saw = member;
    end
  endtask
endclass

class Derived extends Base;
  virtual function int recurse_b(int n);
    return recurse_a(n);
  endfunction
endclass

// The methods assign a queue to the member they read, in functions entered again
class Cls;
  typedef int values_t[$];
  values_t values;
  function values_t appended(int n);
    appended = values;
    appended.push_back(n);
  endfunction
  function int append_down(int n);
    shared_pkg::by_moving = n;
    values = appended(n);
    if (n > 0) void'(append_down(n - 1));
    return shared_pkg::by_moving;
  endfunction
  function values_t append_up(int n);
    if (n > 0) values = append_up(n - 1);
    append_up = values;
    append_up.push_back(n * 10);
  endfunction
  task append_later(int id, output int saw);
    shared_pkg::by_waiting = id;
    values = appended(id * 100);
    #5;
    values = appended(id * 100 + 1);
    saw = shared_pkg::by_waiting;
  endtask
endclass

module t;
  int base = 0;  // Not constant
  initial base = 3;

  int by_recursion;
  function automatic int recurse(int n);
    by_recursion = n;
    if (n > 0) void'(recurse(n - 1));
    return by_recursion;
  endfunction

  // Each call has its own automatic variable
  function automatic int recurse_auto(int n);
    int own;
    own = n;
    if (n > 0) void'(recurse_auto(n - 1));
    return own;
  endfunction

  // Only the function in the middle uses the variable
  // verilator lint_off IMPURE
  int by_cycle;
  function automatic int first(int n);  /*verilator no_inline_task*/
    return n > 0 ? second(n - 1) : 0;
  endfunction
  function automatic int second(int n);  /*verilator no_inline_task*/
    by_cycle = n;
    void'(third(n));
    return by_cycle;
  endfunction
  function automatic int third(int n);  /*verilator no_inline_task*/
    return first(n);
  endfunction

  int by_dpi;
  import "DPI-C" context function int call_back(input int n);
  export "DPI-C" function exported;
  function automatic int exported(int n);
    return through_c(n);
  endfunction
  function automatic int through_c(int n);  /*verilator no_inline_task*/
    by_dpi = n;
    if (n > 0) void'(call_back(n - 1));
    return by_dpi;
  endfunction

`ifdef VERILATOR
  // Only called from C++
  // verilator lint_off UNOPTPUBLIC
  int by_c_statement;
  function automatic int c_statement(int n);  /*verilator public*/
    by_c_statement = n;
    if (n > 0) $c("this->c_statement(", n - 1, ");");
    return by_c_statement;
  endfunction
  int by_c_expression;
  function automatic int c_expression(int n);  /*verilator public*/
    int ignored;
    by_c_expression = n;
    if (n > 0) ignored = $c32("this->c_expression(", n - 1, ")");
    return by_c_expression;
  endfunction
  // verilator lint_on UNOPTPUBLIC
`endif
  // verilator lint_on IMPURE

  initial begin
    #1;
    `checkd(recurse(base), 0);
    `checkd(shared_pkg::recurse(base), 0);
    `checkd(recurse_auto(base), 3);
    `checkd(first(base), 0);
    `checkd(through_c(base), 0);
`ifdef VERILATOR
    `checkd($c32("this->c_statement(", base, ")"), 0);
    `checkd($c32("this->c_expression(", base, ")"), 0);
`endif
    begin
      automatic Derived derived = new;
      `checkd(derived.recurse_a(base), 0);
      `checkd(derived.even(base), 0);
    end
  end

  // Processes running the same code, the second one starting while the first one waits
  int by_fork;
  int fork_saw;
  initial begin
    for (int i = 1; i < 4; ++i) begin
      fork
        automatic int id = i;
        begin
          repeat (id) #1;
          by_fork = id;
          #5;
          if (id == 1) fork_saw = by_fork;
        end
      join_none
    end
    #20;
    `checkd(fork_saw, 3);
  end

  initial begin
    automatic Base one = new;
    automatic Base two = new;
    fork
      one.run(1);
      #1 two.run(2);
    join
    `checkd(shared_pkg::task_saw, 2);
    `checkd(Base::member_saw, 2);
  end

  initial begin
    automatic Cls cls = new;
    automatic int saw1;
    automatic int saw2;
    #30;
    `checkd(cls.append_down(base), 0);
    `checks($sformatf("%p", cls.values), "'{'h3, 'h2, 'h1, 'h0}");
    cls.values = cls.append_up(base);
    `checks($sformatf("%p", cls.values),
            "'{'h3, 'h2, 'h1, 'h0, 'h0, 'ha, 'h14, 'h1e}");
    cls.values.delete();
    fork
      cls.append_later(1, saw1);
      #1 cls.append_later(2, saw2);
    join
    `checkd(saw1, 2);
    `checkd(saw2, 2);
    `checks($sformatf("%p", cls.values), "'{'h64, 'hc8, 'h65, 'hc9}");
  end

  // One process alone keeps its value while it waits
  int alone;
  initial begin
    #1;
    alone = base + 7;
    #50;
    `checkd(alone, 10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
