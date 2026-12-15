// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Sensitivity to variables never written, as timing check notifiers, and to variables written
// in each other way

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

primitive p_dff(q, d, ck, nt);
  output q;
  reg q;
  input d, ck, nt;
  table
    // d ck nt : q : q+
    0 r ? : ? : 0;
    1 r ? : ? : 1;
    ? f ? : ? : -;
    * ? ? : ? : -;
    ? ? * : ? : x;
  endtable
endprimitive

module dff_wrap (
    output q,
    input d,
    input ck,
    input nt
);
  p_dff u (
      q,
      d,
      ck,
      nt
  );
endmodule

// A flop with a timing check notifier, which only the ignored timing check writes
module flop_cell (
    output q,
    input d,
    input ck
);
  reg notifier;
  dff_wrap f (
      q,
      d,
      ck,
      notifier
  );
  specify
    $setuphold(posedge ck, d, 0, 0, notifier);
  endspecify
endmodule

interface ifc;
  logic v = 0;
endinterface

module sub;
  logic x_hier = 0;
  int n_hier = 0;
  always @(posedge x_hier) n_hier++;
endmodule

module t;
  localparam int N = 7;
  logic clk = 0;
  logic [N-1:0] d = '0;
  wire [N-1:0] q;
  for (genvar i = 0; i < N; i++) begin : g
    flop_cell u (
        .q(q[i]),
        .d(d[i]),
        .ck(clk)
    );
  end

  // Never written
  logic x_never;
  int n_never = 0;
  always @(posedge x_never) n_never++;

  // Never written, with a qualifier with side effects, evaluated only when the event occurs
  logic x_draw;
  int n_draw = 0;
  int qualifier = 0;
  // verilator lint_off SIDEEFFECT
  always @(posedge x_draw iff $value$plusargs("X_QUALIFIER=%d", qualifier)) n_draw++;
  // verilator lint_on SIDEEFFECT

  // Never written, with a qualifier drawing random values
  logic x_rand;
  int n_rand = 0;
  always @(posedge x_rand iff (($urandom() & 32'h3) == 1)) n_rand++;

  // Written by logic
  logic x_logic = 0;
  int n_logic = 0;
  always @(posedge x_logic) n_logic++;

  // Forced
  logic x_force;
  int n_force = 0;
  always @(posedge x_force) n_force++;

  // Written by a hierarchical reference
  sub s ();

  // Written by a function DPI exports
  logic x_dpi;
  int n_dpi = 0;
  always @(posedge x_dpi) n_dpi++;
  export "DPI-C" function set_dpi;
  function automatic void set_dpi();
    x_dpi = 1;
  endfunction

  // Written as an output argument
  logic x_task;
  int n_task = 0;
  always @(posedge x_task) n_task++;
  task automatic set_out(output logic o);
    o = 1;
  endtask

  // Written by system functions
  logic x_plusarg;
  logic x_mem[1];
  logic [7:0] x_fread = 0;
  int n_plusarg = 0;
  int n_mem = 0;
  int n_fread = 0;
  always @(posedge x_plusarg) n_plusarg++;
  always @(posedge x_mem[0]) n_mem++;
  always @(x_fread) n_fread++;

  // Written by a class method
  logic x_class;
  int n_class = 0;
  always @(posedge x_class) n_class++;
  class Setter;
    function automatic void set();
      x_class = 1;
    endfunction
  endclass

  // Written through a virtual interface
  ifc i ();
  virtual ifc vi = i;
  int n_vif = 0;
  always @(posedge i.v) n_vif++;

  // Writable from outside the design
  logic x_public  /*verilator public_flat_rw*/;
  logic x_forceable  /*verilator forceable*/;
  int n_public = 0;
  always @(posedge x_public or posedge x_forceable) n_public++;

  initial begin
    #1;
    repeat (4) begin
      d = ~d;
      #1 clk = 1;
      #1 clk = 0;
      `checkd(q, d);
    end
    x_logic = 1;
    force x_force = 1;
    s.x_hier = 1;
    set_dpi();
    vi.v = 1;
    set_out(x_task);
    if (!$value$plusargs("X_PLUSARG=%d", x_plusarg)) `stop;
    $readmemb("t/t_sched_sens_never_written.mem", x_mem);
    begin
      automatic int fd = $fopen("t/t_sched_sens_never_written.mem", "r");
      automatic int count = $fread(x_fread, fd);
      `checkd(count, 1);
      $fclose(fd);
    end
    begin
      automatic Setter setter = new;
      setter.set();
    end
    #1;
    `checkd(n_never, 0);
    `checkd(n_draw, 0);
    `checkd(n_rand, 0);
    `checkd(qualifier, 0);
    `checkd(n_logic, 1);
    `checkd(n_force, 1);
    `checkd(s.n_hier, 1);
    `checkd(n_dpi, 1);
    `checkd(n_vif, 1);
    `checkd(n_task, 1);
    `checkd(n_plusarg, 1);
    `checkd(n_mem, 1);
    `checkd(n_fread, 1);
    `checkd(n_class, 1);
    `checkd(n_public, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
