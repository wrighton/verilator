// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Processes woken in the same evaluation by triggers of every kind run in the same order with
// gated triggers as without

interface bus;
  logic [3:0] d = 0;
  logic [3:0] e = 0;
  logic [3:0] f = 0;
endinterface

class Drv;
  virtual bus vif;
  task put(logic [3:0] v);
    vif.e = v;
  endtask
endclass

// Writes an interface member from another module
module poke (
    input logic [3:0] v
);
  always @(v) t.b1.f = v;
endmodule

module t;
  logic clk = 0;
  logic [3:0] a = 0;
  logic [3:0] b = 0;
  logic [6:0] c[3];
  event ev;
  bus b0 ();
  bus b1 ();
  virtual bus vb[2];
  logic [3:0] e = 0;
  logic [3:0] g = 0;
  Drv drv;

  poke u_poke (.v(a));

  always @(posedge clk) $display("[%0t] posedge clk a=%0d", $time, a);
  always @(negedge clk) $display("[%0t] negedge clk b=%0d", $time, b);
  always @(a) $display("[%0t] a=%0d", $time, a);
  always @(b or a) $display("[%0t] a or b", $time);
  always @(c[1]) $display("[%0t] c[1]=%0d", $time, c[1]);
  always @(ev) $display("[%0t] ev", $time);
  always @(posedge clk iff (a[1])) $display("[%0t] posedge clk iff a[1]", $time);
  always @(b0.d) $display("[%0t] b0.d=%0d", $time, b0.d);
  always @(b1.d) $display("[%0t] b1.d=%0d", $time, b1.d);
  // Members written through a virtual interface by a class, and from another module
  always @(b0.e) $display("[%0t] b0.e=%0d", $time, b0.e);
  always @(b1.f) $display("[%0t] b1.f=%0d", $time, b1.f);
  // A variable written only for some values of what wakes the logic writing it
  always @(a) if (a[0]) e = a;
  always @(e) $display("[%0t] e=%0d", $time, e);
  // A variable written, and a variable another write of which a force covers
  always @(posedge clk) g <= a;
  always @(g) $display("[%0t] g=%0d", $time, g);

  initial begin
    forever begin
      @(a[0]);
      $display("[%0t] wait a[0]=%0d", $time, a[0]);
    end
  end

  initial begin
    forever begin
      @(posedge clk or ev);
      $display("[%0t] wait clk or ev", $time);
    end
  end

  initial begin
    vb[0] = b0;
    vb[1] = b1;
    #0;
    forever begin
      @(vb[1].d);
      $display("[%0t] wait vb[1].d=%0d", $time, vb[1].d);
    end
  end

  initial begin
    drv = new;
    drv.vif = b0;
    foreach (c[k]) c[k] = 0;
    for (int i = 1; i <= 8; ++i) begin
      #1;
      a = 4'(i);
      if (i % 3 == 0) b = b + 1;
      c[i%3] = 7'(i);
      vb[i%2].d = 4'(i);
      if (i % 4 == 0) vb[0].d = 4'(i + 1);
      drv.put(4'(i / 2));
      if (i == 5) force b0.d = 4'd15;
      if (i == 7) release b0.d;
      clk = ~clk;
      if (i % 2 == 0)->ev;
    end
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
