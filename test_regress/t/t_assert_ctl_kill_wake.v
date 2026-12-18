// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill a process calls woken by an assignment of an action of a concurrent assertion,
// by an event control or combinationally, or, by a define, through a port, a hierarchical reference, an alias, a combinational copy, assigned by
// a virtual method, or calling a virtual method that kills, ends the attempts of the tick of the
// action (IEEE 1800-2023 20.11)

package pkg;
  logic g = 0;
endpackage
class Base;
  virtual task set();
  endtask
  virtual task zap();
  endtask
endclass
class Derived extends Base;
  virtual task set();
    pkg::g = 1;
  endtask
  task zap();
    $assertkill;
    $asserton;
  endtask
endclass

`ifdef WAKE_XREF
module xkiller;
  logic x = 0;
  always @(posedge x) begin
    $assertkill;
    $asserton;
  end
endmodule
`endif
`ifdef WAKE_PORT
module killer (
    input logic g
);
  always @(posedge g) begin
    $assertkill;
    $asserton;
  end
endmodule
`endif

module t;
  logic clk = 0;
  logic go = 0, go2 = 0;
  int n = 0;
  int fails = 0;
  Base h;
  initial begin
    Derived d;
    d = new;
    h = d;
  end

`ifdef WAKE_XREF
  xkiller u_xkiller ();
`elsif WAKE_PORT
  killer u_killer (go);
`elsif WAKE_VIRT
  always @(posedge pkg::g) begin
    $assertkill;
    $asserton;
  end
`elsif KILL_VIRT
  always @(posedge go) h.zap();
`elsif WAKE_COMB
  logic comb_w;
  always_comb comb_w = go;
  always @(posedge comb_w) begin
    $assertkill;
    $asserton;
  end
`elsif WAKE_ALIAS
  wire alias_w;
  assign alias_w = go;
  always @(posedge alias_w) begin
    $assertkill;
    $asserton;
  end
`else
  always @(posedge go) begin
    $assertkill;
    $asserton;
  end
  always_comb
    if (go2) begin
      $assertkill;
      $asserton;
    end
`endif

`ifdef WAKE_VIRT
  assert property (@(posedge clk) n != 3)
  else h.set();
`elsif WAKE_XREF
  assert property (@(posedge clk) n != 3)
  else u_xkiller.x = 1;
`elsif WAKE_PORT
  assert property (@(posedge clk) n != 3)
  else go = 1;
`elsif WAKE_ALIAS
  assert property (@(posedge clk) n != 3)
  else go = 1;
`elsif WAKE_COMB
  assert property (@(posedge clk) n != 3)
  else go = 1;
`elsif KILL_VIRT
  assert property (@(posedge clk) n != 3)
  else go = 1;
`else
  assert property (@(posedge clk) n != 3)
  else go = 1;
  assert property (@(posedge clk) n != 5)
  else go2 = 1;
`endif
  // The attempt of each kill's tick fails on the next, unless the kill ends it
`ifdef WAKE_XREF
  localparam bit KillsAt5 = 0;
`elsif WAKE_PORT
  localparam bit KillsAt5 = 0;
`elsif WAKE_ALIAS
  localparam bit KillsAt5 = 0;
`elsif WAKE_COMB
  localparam bit KillsAt5 = 0;
`elsif WAKE_VIRT
  localparam bit KillsAt5 = 0;
`elsif KILL_VIRT
  localparam bit KillsAt5 = 0;
`else
  localparam bit KillsAt5 = 1;
`endif
  assert property (@(posedge clk) (n == 3 || (KillsAt5 && n == 5)) |=> 1'b0)
  else ++fails;

  initial begin
    $assertvacuousoff;
    for (n = 1; n <= 7; ++n) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(fails, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
