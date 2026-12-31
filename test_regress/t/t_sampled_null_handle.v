// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The clock ticks at time 0, after processes set the handles. Their sampled values are from
// before, so null, and a function called through one has the default value of its type.

class Sub;
  int y = 7;
  function int gety();
    return y;
  endfunction
endclass

class Cls;
  bit [6:0] x = 7'h21;
  Sub sub = new;
  function bit [6:0] getx();
    return x;
  endfunction
  function bit [6:0] plus(bit [6:0] a);
    return x + a;
  endfunction
  function string name();
    return "set";
  endfunction
  function real half();
    return 1.5;
  endfunction
  function Sub getsub();
    return sub;
  endfunction
endclass

interface Ifc;
  bit [6:0] x = 7'h15;
  function bit [6:0] getx();
    return x;
  endfunction
endinterface

module t;
  bit clk = 0;
  initial begin
    #0 clk = 1;
    forever #5 clk = !clk;
  end

  Cls h;
  virtual Ifc v;
  Ifc ifc ();
  initial begin
    h = new;
    v = ifc;
  end

  int cyc = 0;

  // Functions with a side effect, called once for each sampled value
  int calls = 0;
  function automatic Cls counted(Cls a);
    calls++;
    return a;
  endfunction
  function automatic Cls current();
    calls++;
    return h;
  endfunction
  function automatic int nested();
    return 32'($sampled(counted(h).getx())) + 32'($sampled(current().getx()));
  endfunction

  int fails = 0;
  assert property (@(posedge clk) v.getx() == 7'h15)
  else fails++;

  always @(posedge clk) begin
    if (cyc == 0) begin
      `checkh($time, 0);
      `checkh(h.getx(), 7'h21);
    end
    `checkh($sampled(h.getx()), (cyc == 0) ? 7'h0 : 7'h21);
    `checkh($sampled(h.plus(7'd2)), (cyc == 0) ? 7'h0 : 7'h23);
    `checkh($sampled(h.getsub().gety()), (cyc == 0) ? 0 : 7);
    `checkh($sampled(1 + h.getx()), (cyc == 0) ? 1 : 32'h22);
    `checks($sampled(h.name()), (cyc == 0) ? "" : "set");
    `checkr($sampled(h.half()), (cyc == 0) ? 0.0 : 1.5);
    `checkh($sampled(v.getx()), (cyc == 0) ? 7'h0 : 7'h15);
    calls = 0;
    `checkh($sampled(counted(h).getx()), (cyc == 0) ? 7'h0 : 7'h21);
    `checkh(calls, 1);
    // The function reads the current value of the handle, only its arguments are sampled
    `checkh($sampled(current().getsub().gety()), 7);
    `checkh(calls, 2);
    `checkh(nested(), (cyc == 0) ? 32'h21 : 32'h42);
    `checkh(calls, 4);
    `checkh($past(h.getx()), (cyc <= 1) ? 7'h0 : 7'h21);
    `checkh($past(v.getx()), (cyc <= 1) ? 7'h0 : 7'h15);
    `checkh($changed(h.getx()), cyc == 1);
    cyc <= cyc + 1;
    if (cyc == 5) begin
      `checkh(fails, 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
