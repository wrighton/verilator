// DESCRIPTION: Verilator: Sampled values through handles returned by functions, null at first
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The handles are null until a process sets them at time 0. The value before the first clock tick
// is the default of the type, so nothing is read through them (IEEE 1800-2023 16.9.3).

class Holder;
  bit [6:0] x = 7'h21;
  string s = "set";
  Holder next;
  function bit [6:0] get();
    return x;
  endfunction
  function bit [6:0] plus(bit [6:0] a);
    return x + a;
  endfunction
  function Holder self();
    return this;
  endfunction
endclass

interface HolderIf;
  bit [6:0] x = 7'h15;
endinterface

module t;
  bit clk = 0;
  always #5 clk = !clk;

  Holder h;
  virtual HolderIf v;
  HolderIf ifc ();

  function automatic Holder get_h();
    return h;
  endfunction
  function automatic virtual HolderIf get_v();
    return v;
  endfunction

  initial begin
    h = new;
    h.next = new;
    h.next.x = 7'h31;
    v = ifc;
  end

  int cyc = 0;
  bit is_set;
  bit [6:0] prev = 0;
  bit [6:0] prev2 = 0;
  bit [6:0] vprev = 0;
  always @(negedge clk) begin
    h.x = h.x + 7'd3;
    ifc.x = ifc.x + 7'd5;
  end

  always @(posedge clk) begin
    `checkh($past(get_h().x), prev);
    `checkh($past(get_h().x, 2), prev2);
    `checkh($past(get_h().get()), prev);
    `checkh($past(get_h().plus(7'd2)), (cyc == 0) ? 7'd0 : prev + 7'd2);
    `checkh($past(get_h().self().x), prev);
    `checkh($past(get_h().next.x), (cyc == 0) ? 7'd0 : 7'h31);
    `checkh($past(1 + get_h().x), 1 + prev);
    is_set = $past(get_h().s) == "set";
    `checkh(is_set, cyc != 0);
    `checkh($past(get_v().x), vprev);
    `checkh($stable(get_h().x), get_h().x == prev);
    `checkh($changed(get_h().x), get_h().x != prev);
    `checkh($sampled(get_h().x), get_h().x);
    prev2 = prev;
    prev = get_h().x;
    vprev = get_v().x;
    cyc++;
    if (cyc == 6) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
