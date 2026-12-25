// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Processes whose only effect is a write through a class handle or a virtual interface.
// Each write is checked through another handle to the same object, or on the interface itself.

class Obj;
  int a;
  int b;
  int q[$];
  event e;
  Obj next;
  rand int r;
  rand int ra[3];
  constraint c_r {r > 5;}
endclass

interface Ifc (
    input logic clk
);
  int a = 0;
  logic [6:0] driven = 0;
  clocking cb @(posedge clk);
    output driven;
  endclocking
endinterface

class Holder;
  virtual Ifc vif;
endclass

module t;

  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  int sel;
  assign sel = cyc % 2;

  // Blocking assignment
  Obj blocking_obj = new;
  Obj blocking_h;
  initial blocking_h = blocking_obj;
  always @(posedge clk) blocking_h.a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(blocking_obj.a, 4);
    end
  end

  // Nonblocking assignment
  Obj nonblocking_obj = new;
  Obj nonblocking_h;
  initial nonblocking_h = nonblocking_obj;
  always @(posedge clk) nonblocking_h.a <= nonblocking_h.a + cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(nonblocking_obj.a, 10);
    end
  end

  // Method of a member
  Obj method_obj = new;
  Obj method_h;
  initial method_h = method_obj;
  always @(posedge clk) method_h.q.push_back(cyc);
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(method_obj.q.size(), 5);
      `checkd(method_obj.q[4], 4);
    end
  end

  // Member as an inout argument
  Obj inout_obj = new;
  Obj inout_h;
  initial inout_h = inout_obj;
  task automatic add(inout int value, input int by);
    value = value + by;
  endtask
  always @(posedge clk) add(inout_h.a, cyc);
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(inout_obj.a, 10);
    end
  end

  // Event trigger
  Obj event_obj = new;
  Obj event_h;
  initial event_h = event_obj;
  always @(posedge clk) if (sel == 1) ->event_h.e;
  int events = 0;
  always @(event_obj.e) events = events + 1;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(events, 2);
    end
  end

  // Handle in another object
  Obj next_obj = new;
  Obj next_h;
  initial begin
    next_h = new;
    next_h.next = next_obj;
  end
  always @(posedge clk) next_h.next.a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(next_obj.a, 4);
    end
  end

  // Handles in a fixed size array
  Obj fixed_a = new;
  Obj fixed_b = new;
  Obj fixed_h[2];
  initial begin
    fixed_h[0] = fixed_a;
    fixed_h[1] = fixed_b;
  end
  always @(posedge clk) fixed_h[sel].a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(fixed_a.a, 4);
      `checkd(fixed_b.a, 3);
    end
  end

  // Handles in a dynamic array
  Obj dynamic_a = new;
  Obj dynamic_b = new;
  Obj dynamic_h[];
  initial begin
    dynamic_h = new[2];
    dynamic_h[0] = dynamic_a;
    dynamic_h[1] = dynamic_b;
  end
  always @(posedge clk) dynamic_h[sel].a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(dynamic_a.a, 4);
      `checkd(dynamic_b.a, 3);
    end
  end

  // Handles in an associative array
  Obj assoc_a = new;
  Obj assoc_b = new;
  Obj assoc_h[int];
  initial begin
    assoc_h[0] = assoc_a;
    assoc_h[1] = assoc_b;
  end
  always @(posedge clk) assoc_h[sel].a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(assoc_a.a, 4);
      `checkd(assoc_b.a, 3);
    end
  end

  // Handles in a queue
  Obj queue_a = new;
  Obj queue_b = new;
  Obj queue_h[$];
  initial begin
    queue_h.push_back(queue_a);
    queue_h.push_back(queue_b);
  end
  always @(posedge clk) queue_h[sel].a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(queue_a.a, 4);
      `checkd(queue_b.a, 3);
    end
  end

  // Handle moved to another object by another process
  Obj moved_a = new;
  Obj moved_b = new;
  Obj moved_h;
  initial moved_h = moved_a;
  always @(posedge clk) if (cyc == 2) moved_h <= moved_b;
  always @(posedge clk) moved_h.a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(moved_a.a, 2);
      `checkd(moved_b.a, 4);
    end
  end

  // Handle assigned twice in the process writing through it
  Obj twice_a = new;
  Obj twice_b = new;
  Obj twice_h;
  always @(posedge clk) begin
    twice_h = twice_a;
    twice_h.a = cyc;
    twice_h = twice_b;
    twice_h.a = cyc + 1;
  end
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(twice_a.a, 4);
      `checkd(twice_b.a, 5);
    end
  end

  // Combinational logic, which runs each time what it reads changes
  Obj comb_obj = new;
  Obj comb_h = comb_obj;
  always @* comb_h.b = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(comb_obj.b, 5);
    end
  end

  // Virtual interface
  Ifc vif_ifc (clk);
  virtual Ifc vif;
  initial vif = vif_ifc;
  always @(posedge clk) vif.a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(vif_ifc.a, 4);
    end
  end

  // Virtual interface in an object
  Ifc held_ifc (clk);
  Holder held_h;
  initial begin
    held_h = new;
    held_h.vif = held_ifc;
  end
  always @(posedge clk) held_h.vif.a = cyc;
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(held_ifc.a, 4);
    end
  end

  // Clocking blocks of virtual interfaces in an array
  Ifc clocking_a (clk);
  Ifc clocking_b (clk);
  virtual Ifc clocking_vifs[2];
  initial begin
    clocking_vifs[0] = clocking_a;
    clocking_vifs[1] = clocking_b;
  end
  always @(posedge clk) clocking_vifs[sel].cb.driven <= 7'(cyc);
  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(int'(clocking_a.driven), 4);
      `checkd(int'(clocking_b.driven), 3);
    end
  end

  // Modes of a random variable, an array element, and a constraint
  Obj mode_obj = new;
  Obj mode_h, elem_mode_h, constraint_mode_h, comb_mode_h;
  Obj comb_mode_obj = new;
  initial begin
    mode_h = mode_obj;
    elem_mode_h = mode_obj;
    constraint_mode_h = mode_obj;
    comb_mode_h = comb_mode_obj;
  end
  always @(posedge clk) if (cyc == 2) mode_h.r.rand_mode(0);
  always @(posedge clk) if (cyc == 2) elem_mode_h.ra[1].rand_mode(0);
  always @(posedge clk) if (cyc == 2) constraint_mode_h.c_r.constraint_mode(0);
  always @* if (cyc == 2) comb_mode_h.r.rand_mode(0);
  always @(negedge clk) begin
    if (cyc == 1) begin
      `checkd(mode_obj.r.rand_mode(), 1);
      `checkd(mode_obj.ra[1].rand_mode(), 1);
      `checkd(mode_obj.c_r.constraint_mode(), 1);
      `checkd(comb_mode_obj.r.rand_mode(), 1);
    end
    else if (cyc == 5) begin
      `checkd(mode_obj.r.rand_mode(), 0);
      `checkd(mode_obj.ra[0].rand_mode(), 1);
      `checkd(mode_obj.ra[1].rand_mode(), 0);
      `checkd(mode_obj.c_r.constraint_mode(), 0);
      `checkd(comb_mode_obj.r.rand_mode(), 0);
    end
  end

  always @(negedge clk) begin
    if (cyc == 6) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
