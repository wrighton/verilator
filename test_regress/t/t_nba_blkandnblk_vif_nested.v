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
// A member of an interface written by a blocking assignment in an always procedure, and by a
// nonblocking assignment from another process through a virtual interface reached through a
// handle: one held in another interface, and one held in a class object, written outside its
// methods. Each procedure is kept from being combinational, so it runs only when its event
// control triggers, and its write is ordered before the nonblocking update of the same time
// step, which comes last (IEEE 1800-2023 4.9.3, 4.9.4).

interface nest_ifc;
  logic [7:0] x = 0;
endinterface

interface nest_holder;
  virtual nest_ifc vh;
endinterface

interface nest_obj_ifc;
  logic [7:0] x = 0;
endinterface

class NestHolder;
  virtual nest_obj_ifc vh;
endclass

module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] d = 8'h11;
  logic [7:0] e = 8'h00;
  int checks = 0;

  // Through a virtual interface held in another interface
  nest_ifc vi ();
  nest_holder holder ();
  virtual nest_holder vholder;
  always @(e) vi.x = e;
  always @(posedge clk) vholder.vh.x <= d;

  // Through a virtual interface held in a class object
  nest_obj_ifc ci ();
  NestHolder obj;
  always @(e) ci.x = e ^ 8'hff;
  always @(posedge clk) obj.vh.x <= d ^ 8'hff;

  task automatic check(logic [7:0] exp);
    `checkh(vi.x, exp);
    `checkh(ci.x, exp ^ 8'hff);
    ++checks;
  endtask

  initial begin
    vholder = holder;
    holder.vh = vi;
    obj = new;
    obj.vh = ci;
    #STEP;
    e = 8'h22;  // Blocking writes only
    #STEP;
    check(8'h22);
    e = 8'h33;  // Blocking writes, then the nonblocking updates in the same time step
    clk = 1;
    #STEP;
    check(8'h11);
    clk = 0;
    d = 8'h44;
    #STEP;
    check(8'h11);  // No event: no write
    e = 8'h55;
    #STEP;
    check(8'h55);
    clk = 1;  // Nonblocking updates only
    #STEP;
    check(8'h44);
    `checkd(checks, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
