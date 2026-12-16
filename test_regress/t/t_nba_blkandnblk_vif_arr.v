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

// An interface variable written by a blocking assignment in an always procedure, and by a
// nonblocking assignment through an element of a virtual interface array selected at a constant
// index, in IEEE 1800-2023 order (4.9.3, 4.9.4)
interface ifc;
  logic v;
endinterface

module t;
  localparam realtime STEP = 1ns;
  logic a = 0;
  ifc ifcs[2] ();
  virtual ifc vifs[2];
  int checks = 0;

  always @(a) ifcs[1].v = a;

  task automatic check(logic s, string what);
    `checkh(ifcs[1].v, s);
    ++checks;
  endtask

  initial begin
    vifs[0] = ifcs[0];
    vifs[1] = ifcs[1];
    #STEP;
    a = 1;
    #STEP;
    check(1, "blocking");
    vifs[1].v <= 0;
    #STEP;
    check(0, "nonblocking after blocking");
    a = 1;  // No change, so no event, so no blocking write
    #STEP;
    check(0, "no blocking write without an event");
    a = 0;  // Blocking write in the active region
    vifs[1].v <= 1;  // Nonblocking update later in the same time step
    #STEP;
    check(1, "nonblocking after blocking in one time step");
    `checkd(checks, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
