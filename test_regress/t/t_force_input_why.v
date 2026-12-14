// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Forces of input ports to nets clocking blocks drive, with the reason a port stays separate in
// the debug output: a clock written through a DPI export that design code reaches through a DPI
// import, and a clock forced by a process calling a function with side effects; and ports that
// collapse: a clocking block output a process drives, and a port forced twice to one value,
// beside events passed to a task as a class member or as an array element

import "DPI-C" function void why_dpi_tick();

interface why_dpi_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface
interface why_install_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface
interface why_drive_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface
interface why_twice_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

interface why_multi_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface
interface why_rel_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface
interface why_fold_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

interface why_dpi_if;
  bit en;
  function automatic void why_set_en();
    en = 1'b1;
  endfunction
  export "DPI-C" function why_set_en;
  initial why_set_en();
endinterface

// Separate: the clock is gated by a variable a DPI export writes, which design code may reach
// through a DPI import
module why_dpi_top (
    input bit tclk
);
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  why_dpi_child f (.p(bus));
  why_dpi_if dpi ();
  bit clk;
  assign clk = tclk & dpi.en;
  always @(posedge tclk) why_dpi_tick();
  why_dpi_src_if s (.clk(clk));
  initial #1 s.cb.sample <= 7'h2a;
  initial begin
    #3.2;
    `checkh(f.p, 7'h2a);
    `checkh(bus, 7'h53);
  end
endmodule

module why_dpi_child (
    input wire [6:0] p
);
  initial #2.2 force p = why_dpi_top.s.d;
endmodule

// Separate: the clock is forced by a process that calls a function with side effects
module why_install_top (
    input bit tclk
);
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  why_install_child f (.p(bus));
  int n;
  function automatic void bump();
    ++n;
  endfunction
  bit go;
  bit clk;
  always @(go) begin
    bump();
    if (go) force clk = tclk;
  end
  initial #0.2 go = 1'b1;
  why_install_src_if s (.clk(clk));
  initial #1 s.cb.sample <= 7'h2a;
  initial begin
    #3.2;
    `checkh(f.p, 7'h2a);
    `checkh(bus, 7'h53);
  end
endmodule

module why_install_child (
    input wire [6:0] p
);
  initial #2.2 force p = why_install_top.s.d;
endmodule

// Collapsing: a process drives the clocking block output, on a clock through functions without
// side effects calling one another
module why_drive_top (
    input bit tclk
);
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  why_drive_child f (.p(bus));
  function automatic bit pass1(bit x);
    return x;
  endfunction
  function automatic bit pass2(bit x);
    return pass1(pass1(x));
  endfunction
  bit clk;
  assign clk = pass2(tclk);
  why_drive_src_if s (.clk(clk));
  bit go;
  initial #1 go = 1'b1;
  always @(posedge go) s.cb.sample <= 7'h2a;
  initial begin
    #3.2;
    `checkh(f.p, 7'h2a);
    `checkh(bus, 7'h2a);
  end
endmodule

module why_drive_child (
    input wire [6:0] p
);
  initial #2.2 force p = why_drive_top.s.d;
endmodule

// Collapsing: a port forced twice to one value
module why_twice_top (
    input bit tclk
);
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  why_twice_child f (.p(bus));
  why_twice_src_if s (.clk(tclk));
  initial #1 s.cb.sample <= 7'h2a;
  initial begin
    #3.2;
    `checkh(f.p, 7'h2a);
    `checkh(bus, 7'h2a);
  end
endmodule

module why_twice_child (
    input wire [6:0] p
);
  initial begin
    #2.2 force p = why_twice_top.s.d;
    #0.5 force p = why_twice_top.s.d;
  end
endmodule

// Collapsing: each of two instances forces its port to a net of its own instance
module why_multi_child (
    input wire [6:0] p,
    input bit clk
);
  why_multi_src_if s (.clk(clk));
  initial #1 s.cb.sample <= 7'h2a;
  initial #2.2 force p = s.d;
endmodule

module why_multi_top (
    input bit tclk
);
  logic [6:0] raw0 = 7'h53, raw1 = 7'h35;
  wire [6:0] bus0 = raw0, bus1 = raw1;
  why_multi_child f0 (
      .p(bus0),
      .clk(tclk)
  );
  why_multi_child f1 (
      .p(bus1),
      .clk(tclk)
  );
  initial begin
    #3.2;
    `checkh(f0.p, 7'h2a);
    `checkh(f1.p, 7'h2a);
    `checkh(bus0, 7'h2a);
    `checkh(bus1, 7'h2a);
  end
endmodule

// Collapsing: a process on a variable testbench code sets releases the port
module why_rel_child (
    input wire [6:0] p,
    input bit done
);
  initial #2.2 force p = why_rel_top.s.d;
  always @(posedge done) release p;
endmodule

module why_rel_top (
    input bit tclk
);
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  bit done;
  why_rel_child f (
      .p(bus),
      .done(done)
  );
  why_rel_src_if s (.clk(tclk));
  initial #1 s.cb.sample <= 7'h2a;
  initial #3.5 done = 1'b1;
  initial begin
    #3.2;
    `checkh(f.p, 7'h2a);
    `checkh(bus, 7'h2a);
    #0.5;
    `checkh(f.p, 7'h53);
    `checkh(bus, 7'h53);
  end
endmodule

// Separate: the connection is a net only once constant folding simplifies it
module why_fold_child (
    input wire [6:0] p
);
  initial #2.2 force p = why_fold_top.s.d;
endmodule

module why_fold_top (
    input bit tclk
);
  localparam bit EN = 1;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  wire [6:0] copy = bus;
  why_fold_child f (.p(EN ? bus : '0));
  why_fold_src_if s (.clk(tclk));
  initial #1 s.cb.sample <= 7'h2a;
  initial begin
    #3.2;
    `checkh(f.p, 7'h2a);
    `checkh(bus, 7'h53);
    `checkh(copy, 7'h53);
  end
endmodule

// Separate: a port below reads the port into a pulled net
module why_rd_m (
    input wire [6:0] d
);
  tri1 [6:0] m;
  assign m = d;
endmodule

module why_rd_relay (
    input wire [6:0] d
);
  why_rd_m r (d);
endmodule

module why_rd_leaf (
    input wire [6:0] p,
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] rhs = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
  why_rd_relay y (p);
  initial begin
    #1 cb.sample <= 7'h2a;
    #1 force p = rhs;
    #2 release p;
  end
endmodule

module why_rd_top (
    input bit tclk
);
  logic [6:0] raw = 7'h11;
  wire [6:0] bus = raw;
  why_rd_leaf l (
      .p(bus),
      .clk(tclk)
  );
  initial begin
    #1.2;
    `checkh(l.y.r.m, 7'h11);
    #2;
    `checkh(l.y.r.m, 7'h2a);
    #2;
    `checkh(l.y.r.m, 7'h11);
  end
endmodule

// Separate: a port forced through a hierarchical reference under a wrapper port connected to a
// net written through a hierarchical reference
interface why_wrap_src_if (
    input bit clk
);
  logic [6:0] sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module why_wrap_f (
    input wire [6:0] p,
    input bit clk
);
  why_wrap_src_if s (clk);
  initial begin
    #1 s.cb.sample <= 7'h2a;
    #1.2 force p = s.sample;
    #2 release p;
  end
endmodule

module why_wrap_w (
    input wire [6:0] p,
    input bit clk
);
  why_wrap_f f (
      .p(p),
      .clk(clk)
  );
endmodule

module why_wrap_top (
    input bit tclk
);
  logic [6:0] raw = 7'h53;
  wire [6:0] bus;
  assign why_wrap_top.bus = raw;
  why_wrap_w w (
      .p(bus),
      .clk(tclk)
  );
  initial begin
    #1.2;
    `checkh(w.f.p, 7'h53);
    #2;
    `checkh(w.f.p, 7'h2a);
    `checkh(bus, 7'h53);
    #2;
    `checkh(w.f.p, 7'h53);
  end
endmodule

class why_ev_c;
  event e;
  event es[2];
endclass

class why_base_c;
  rand bit [3:0] v;
  virtual function int get();
    return 1;
  endfunction
endclass

class why_derived_c extends why_base_c;
  virtual function int get();
    return 2;
  endfunction
endclass

module t;
  bit tclk;
  initial forever #0.5 tclk = !tclk;
  why_dpi_top u_dpi (tclk);
  why_install_top u_install (tclk);
  why_drive_top u_drive (tclk);
  why_twice_top u_twice (tclk);
  why_multi_top u_multi (tclk);
  why_rel_top u_rel (tclk);
  why_fold_top u_fold (tclk);
  why_rd_top u_rd (tclk);
  why_wrap_top u_wrap (tclk);

  // Events passed to a task as a class member and as array elements
  why_ev_c o;
  event evs[2];
  task automatic fire(ref event e);
    ->e;
  endtask
  initial begin
    o = new;
    #0.1;
    fire(o.e);
    `checkh(o.e.triggered, 1'b1);
    fire(evs[1]);
    `checkh(evs[1].triggered, 1'b1);
    `checkh(evs[0].triggered, 1'b0);
    fire(o.es[0]);
    `checkh(o.es[0].triggered, 1'b1);
  end

  // A method overriding another, and randomization of an object of a derived class
  initial begin
    why_derived_c dc;
    why_base_c bc;
    int ok;
    dc = new;
    bc = dc;
    `checkh(bc.get(), 2);
    ok = dc.randomize();
    `checkh(ok, 1);
  end

  initial begin
    #6;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
