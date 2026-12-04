// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Logic reading variables written by suspendable code: by forks waiting on the same event, by
// one waiting on another, and an interface member also written through a virtual interface,
// logic reading one of them and a clocked variable, logic reading an input, and logic reading a
// variable a DPI export writes

interface bus_if;
  int d;
endinterface

class Drv;
  virtual bus_if vif;
  task poke(int v);
    vif.d = v;
  endtask
endclass

module t (
    input logic in_a,
    output int yp,
    output int yq,
    output int yd,
    output int ym,
    output logic ia,
    output int yw,
    output int yi
);
  event e0, e1;
  logic clk = 0;
  int z = 0;
  int w = 0;  // Written by a DPI export
  int p = 0;
  int q = 0;
  bus_if bus ();

  assign yp = p + 1;
  assign yq = q + 2;
  assign yd = bus.d + 3;
  assign ym = p + z;

  always @(posedge clk) z <= z + 10;
  assign ia = !in_a;
  assign yw = w + 1;
  assign yi = in_a ? 0 : w + 2;

  export "DPI-C" function set_w;
  function void set_w(int v);
    w = v;
  endfunction

  initial begin
    automatic Drv dv = new;
    dv.vif = bus;
    bus.d = 0;
    // Two forks with the same waits, and one with others
    fork
      begin
        @(e0);
        p = 1;
      end
    join_none
    fork
      begin
        @(e0);
        q = 1;
      end
    join_none
    fork
      begin
        @(e1);
        #0;
        p = 2;
        bus.d = 5;
      end
    join_none
    #1;
    `checkd(yp, 1);
    `checkd(yq, 2);
    `checkd(yd, 3);
    `checkd(ia, 1'b1);
    `checkd(ym, 0);
    `checkd(yw, 1);
    `checkd(yi, 2);
    set_w(4);
    #1;
    `checkd(yw, 5);
    `checkd(yi, 6);
    clk = 1;
    #1;
    `checkd(ym, 10);
    ->e0;
    #1;
    `checkd(yp, 2);
    `checkd(yq, 3);
    ->e1;
    #1;
    `checkd(yp, 3);
    `checkd(ym, 12);
    `checkd(yd, 8);
    dv.poke(7);
    #1;
    `checkd(yd, 10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
