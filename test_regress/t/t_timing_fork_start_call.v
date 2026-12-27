// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A process forked by a function or task that a procedure calls starts in the region of the
// procedure, before the NBA updates, as one the procedure forks itself (IEEE 1800-2023 9.3.2,
// 4.4.2.2). No #0 anywhere: one would move the logic to another region.

interface ifc;
  int r = 100;
  int z = 0;
  task automatic go();
    fork
      z = r;
    join_none
  endtask
endinterface

module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  ifc i ();
  virtual ifc vif = i;

  int r1 = 100, z1 = 0, z2 = 0, z3 = 0, z4 = 0, z5 = 0, n5 = 0, w5 = 0;
  int z6 = 0, z7 = 0, z8 = 0, z9 = 0, z10 = 0, z11 = 0;
  int q[$];

  class Base;
    virtual task go();
    endtask
  endclass
  class Derived extends Base;
    virtual task go();
      fork
        z3 = r1;
      join_none
    endtask
  endclass

  class Drv;
    task one();
      fork
        z1 <= r1;
      join_none
    endtask
    task viaVif();
      fork
        q.push_back(vif.r);
      join_none
    endtask
    task own(int v);
      fork
        z2 = r1;
      join_none
      r1 <= v;
    endtask
    task counted(bit seen);
      fork
        begin
          if (seen) z5 = r1;
          else w5 = r1;
          n5++;
        end
      join_none
    endtask
  endclass

  // Forks reached through recursion: the result of a function found while another it calls
  // is still being walked is not kept as final
  class Rec;
    static task a(int n);
      if (n > 0) b(n - 1);
      leaf();
    endtask
    static task b(int n);
      if (n > 0) a(n - 1);
    endtask
    static task leaf();
      fork
        z6 = r1;
      join_none
    endtask
    task f();
      fork
        z7 = r1;
      join_none
    endtask
    task d(int n);
      if (n > 0) c(n - 1);
    endtask
    task c(int n);
      d(n);
      f();
    endtask
  endclass
  class RBase;
    virtual task v(int n);
    endtask
  endclass
  class RDerived extends RBase;
    virtual task v(int n);
      if (n > 0) w(n - 1);
      fork
        z8 = r1;
      join_none
    endtask
    task w(int n);
      if (n > 0) v(n - 1);
    endtask
  endclass

  // Recursions entered where the fork comes after the call, by another procedure
  class VBase;
    virtual task v(int n);
    endtask
  endclass
  class VRec extends VBase;
    task f();
      fork
        z9 = r1;
      join_none
    endtask
    task dd(int n);
      if (n > 0) v(n - 1);
    endtask
    virtual task v(int n);
      dd(n);
      f();
    endtask
  endclass
  class Cyc3;
    static task a(int n);
      if (n > 0) b(n - 1);
      fork
        z10 = r1;
      join_none
    endtask
    static task b(int n);
      if (n > 0) c(n - 1);
    endtask
    static task c(int n);
      if (n > 0) a(n - 1);
    endtask
  endclass
  class Neg;
    static task a(int n);
      if (n > 0) b(n - 1);
      fork
        z11 = r1;
      join_none
    endtask
    static task b(int n);
      if (n > 0) a(n - 1);
    endtask
  endclass

  Drv d = new;
  Rec rc = new;
  VRec vr = new;
  VBase vb = vr;
  RBase rb;
  Base b;
  initial begin
    automatic Derived dd = new;
    automatic RDerived rd = new;
    b = dd;
    rb = rd;
  end

  // Test: a class task, its update in the caller
  // Test: a class task updating the value itself
  always @(posedge clk) begin
    d.one();
    d.own(cyc + 1000);
  end
  // Test: an override through a handle of the base class
  always @(posedge clk) b.go();
  // Test: a task of an interface called through a virtual interface
  always @(posedge clk) vif.go();
  always @(posedge clk) i.r <= cyc + 1000;
  // Test: a task reading a virtual interface's member
  always @(posedge clk) d.viaVif();
  // Test: a task called also by a waiting process starts one child per call
  always @(posedge clk) d.counted(1);
  // Test: a fork in either half of a recursion, the half without it called by another procedure
  always @(posedge clk) if (cyc > 1000) Rec::a(3);
  always @(posedge clk) Rec::b(1);
  always @(posedge clk) rc.c(1);
  always @(posedge clk) rc.d(0);
  // Test: recursion through a virtual override
  always @(posedge clk) rb.v(1);
  always @(posedge clk) if (cyc > 1000) vb.v(1);
  always @(posedge clk) vr.dd(1);
  // Test: a recursion of three
  always @(posedge clk) if (cyc > 1000) Cyc3::a(3);
  always @(posedge clk) Cyc3::c(1);
  // Test: the procedure entering the recursion where the fork comes after is not clocked so
  always @(negedge clk) if (cyc > 1000) Neg::a(3);
  always @(posedge clk) Neg::b(1);
  initial
    forever begin
      @(posedge clk);
      #1 d.counted(0);
    end

  int prev = 100;
  always @(negedge clk) begin
    `checkd(z1, prev);
    `checkd(z2, prev);
    `checkd(z3, prev);
    `checkd(i.z, prev);
    `checkd(q.pop_front(), prev);
    `checkd(z5, prev);
    `checkd(n5, 2 * (cyc + 1));
    `checkd(w5, r1);
    `checkd(z6, prev);
    `checkd(z7, prev);
    `checkd(z8, prev);
    `checkd(z9, prev);
    `checkd(z10, prev);
    `checkd(z11, prev);
    prev = r1;
    cyc = cyc + 1;
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
