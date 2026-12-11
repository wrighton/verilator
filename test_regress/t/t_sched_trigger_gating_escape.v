// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Triggers reading what calls write through references, or what a class writes through a virtual
// interface, fire as often as that changes, with nothing else written to compute them anyway, and
// a sensitivity holding a handle a cycle delay drives through fires as usual

import "DPI-C" function void dpi_set(
  output int o,
  input int i
);

interface ifc;
  logic clks[2];
  logic [7:0] o;
  int data;
  clocking cb @(posedge clks[1]);
    output o;
  endclocking
endinterface

class Writer;
  task automatic set_wait(ref int r, input int v);
    #1 r = v;
    #1 r = v + 100;
  endtask
  task automatic write_data(virtual ifc v, int n);
    v.data = n;
  endtask
endclass

module t;
  Writer w = new;

  // Written through a reference by a task waiting between its writes
  int byref = 0;
  int n_byref = 0;
  always @(byref)++n_byref;

  // Written by randomization
  int rnd = 0;
  int n_rnd = 0;
  always @(rnd)++n_rnd;

  // Written by the output argument of a DPI import
  int dpi_out = 0;
  int n_dpi = 0;
  always @(dpi_out)++n_dpi;

  // A cycle delay drive through a virtual interface
  ifc i ();
  virtual ifc vif;
  int n_drive = 0;

  // A member of an interface a class writes through a virtual interface
  int n_data = 0;
  int n_data1 = 0;
  always @(i.data)++n_data;
  always @(i.data + 1)++n_data1;

  initial begin
    #10 w.set_wait(byref, 5);
    #1;
    `checkd(byref, 105);
    `checkd(n_byref, 2);
    #10;
    // verilator lint_off IGNOREDRETURN
    std::randomize(
        rnd
    ) with {
      rnd == 7;
    };
    // verilator lint_on IGNOREDRETURN
    #1;
    `checkd(n_rnd, 1);
    #10 dpi_set(dpi_out, 3);
    #1;
    `checkd(dpi_out, 9);
    `checkd(n_dpi, 1);
    vif = i;
    #10 w.write_data(vif, 3);
    #1 w.write_data(vif, 4);
    #1;
    `checkd(n_data, 2);
    `checkd(n_data1, 2);
    i.clks[0] = 0;
    i.clks[1] = 0;
    fork
      repeat (3) begin
        vif.cb.o <= ##2 8'(n_drive);
        ++n_drive;
        @(vif.cb);
      end
      repeat (40) #1 i.clks[1] = ~i.clks[1];
    join
    `checkd(n_drive, 3);
    `checkd(i.o, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
