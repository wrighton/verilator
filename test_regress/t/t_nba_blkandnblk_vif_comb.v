// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// A member of an interface written by a nonblocking assignment through a virtual interface, by
// a blocking assignment in an always procedure in one instance, and by an always_comb in another
// instance, which no other process may write (IEEE 1800-2023 9.2.2.2): the always procedure is
// kept from being combinational, and the nonblocking update in the same time step comes last
// (IEEE 1800-2023 4.9.3, 4.9.4)
interface ifc;
  logic x;
endinterface

class Drv;
  virtual ifc vif;
  task put(logic v);
    vif.x <= v;
  endtask
endclass

module t;
  localparam realtime STEP = 1ns;
  logic b = 0;
  logic c = 0;
  ifc i0 ();
  ifc i1 ();
  Drv drv;
  int checks = 0;

  always @(b) i0.x = b;
  always_comb i1.x = c;

  task automatic check(logic e0, logic e1, string what);
    `checkh(i0.x, e0);
    `checkh(i1.x, e1);
    ++checks;
  endtask

  initial begin
    drv = new;
    drv.vif = i0;
    #STEP;
    b = 1;
    c = 1;
    #STEP;
    check(1, 1, "blocking");
    b = 0;  // Blocking write in the active region
    drv.put(1);  // Nonblocking update later in the same time step
    #STEP;
    check(1, 1, "nonblocking after blocking in one time step");
    `checkd(checks, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
