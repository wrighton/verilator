// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Clocked logic reads 'r' in a function it calls. The logic updating 'r' reads what that writes. As
// for a direct read, the value is that before the update (IEEE 1800-2023 4.4.2, 10.4.2).

// verilator lint_off IMPURE

// Read directly
module directly (
    input clk,
    output int q
);
  int r = 1;
  always @(posedge clk) q <= r;
  always @(posedge clk) r <= r + q + 1;
endmodule

// In a method
module by_method (
    input clk,
    output int q
);
  int r = 1;
  class Cls;
    function int get();
      return r;
    endfunction
  endclass
  Cls c = new;
  always @(posedge clk) begin
    q <= c.get();
  end
  always @(posedge clk) r <= r + q + 1;
endmodule

// In a method overriding the one called
module by_override (
    input clk,
    output int q
);
  int r = 1;
  class Base;
    virtual function int get();
      return 0;
    endfunction
  endclass
  class Cls extends Base;
    virtual function int get();
      return r;
    endfunction
  endclass
  Base c;
  initial begin
    automatic Cls derived = new;
    c = derived;
  end
  always @(posedge clk) begin
    if (c != null) q <= c.get();
  end
  always @(posedge clk) r <= r + q + 1;
endmodule

// In a constructor
module by_new (
    input clk,
    output int q
);
  int r = 1;
  class Cls;
    int m_v;
    function new();
      m_v = r;
    endfunction
  endclass
  always @(posedge clk) begin
    automatic Cls c = new;
    q <= c.m_v;
  end
  always @(posedge clk) r <= r + q + 1;
endmodule

// In the constructor of a base class
module by_super (
    input clk,
    output int q
);
  int r = 1;
  class Base;
    int m_v;
    function new();
      m_v = r;
    endfunction
  endclass
  class Cls extends Base;
    function new();
      super.new();
    endfunction
  endclass
  always @(posedge clk) begin
    automatic Cls c = new;
    q <= c.m_v;
  end
  always @(posedge clk) r <= r + q + 1;
endmodule

// In a method the constructor calls
module by_method_of_new (
    input clk,
    output int q
);
  int r = 1;
  class Cls;
    int m_v;
    function int get();
      return r;
    endfunction
    function new();
      m_v = get();
    endfunction
  endclass
  always @(posedge clk) begin
    automatic Cls c = new;
    q <= c.m_v;
  end
  always @(posedge clk) r <= r + q + 1;
endmodule

// In a constructor a function of the module calls
module by_new_in_function (
    input clk,
    output int q
);
  int r = 1;
  class Cls;
    int m_v;
    function new();
      m_v = r;
    endfunction
  endclass
  function automatic int get();
    // verilator no_inline_task
    Cls c = new;
    return c.m_v;
  endfunction
  always @(posedge clk) begin
    q <= get();
  end
  always @(posedge clk) r <= r + q + 1;
endmodule

// In a task that is not inlined
module by_task (
    input clk,
    output int q
);
  int r = 1;
  task automatic get(output int v);
    // verilator no_inline_task
    v = r;
  endtask
  always @(posedge clk) begin
    automatic int v;
    get(v);
    q <= v;
  end
  always @(posedge clk) r <= r + q + 1;
endmodule

// In methods calling each other
module by_recursion (
    input clk,
    output int q
);
  int r = 1;
  class Cls;
    function int even(int n);
      return n == 0 ? r : odd(n - 1);
    endfunction
    function int odd(int n);
      return n == 0 ? 0 : even(n - 1);
    endfunction
  endclass
  Cls c = new;
  always @(posedge clk) begin
    q <= c.even(4);
  end
  always @(posedge clk) r <= r + q + 1;
endmodule

module t;
  bit clk = 0;
  int due;
  int q_by_method;
  int q_by_override;
  int q_by_new;
  int q_by_super;
  int q_by_method_of_new;
  int q_by_new_in_function;
  int q_by_task;
  int q_by_recursion;
  directly i_directly (
      clk,
      due
  );
  by_method i_by_method (
      clk,
      q_by_method
  );
  by_override i_by_override (
      clk,
      q_by_override
  );
  by_new i_by_new (
      clk,
      q_by_new
  );
  by_super i_by_super (
      clk,
      q_by_super
  );
  by_method_of_new i_by_method_of_new (
      clk,
      q_by_method_of_new
  );
  by_new_in_function i_by_new_in_function (
      clk,
      q_by_new_in_function
  );
  by_task i_by_task (
      clk,
      q_by_task
  );
  by_recursion i_by_recursion (
      clk,
      q_by_recursion
  );

  initial begin
    repeat (8) begin
      #1 clk = 1;
      #1 clk = 0;
      `checkd(q_by_method, due);
      `checkd(q_by_override, due);
      `checkd(q_by_new, due);
      `checkd(q_by_super, due);
      `checkd(q_by_method_of_new, due);
      `checkd(q_by_new_in_function, due);
      `checkd(q_by_task, due);
      `checkd(q_by_recursion, due);
    end
    `checkd(due, 54);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
