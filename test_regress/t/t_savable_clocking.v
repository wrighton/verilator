// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A design with a clocking block, global clocking, a sequence's triggered state and a virtual
// interface held only in a function, whose events and interface references Verilator makes,
// runs the same after a save and restore (--savable) as without
interface ifc;
  logic [7:0] v;
endinterface

module t (
    input clk
);
  integer cyc = 0;
  bit restored = 0;
  logic a = 0;
  logic sampled = 0;
  int n_cb = 0;
  int n_sampled = 0;
  int n_trig = 0;
  int n_rose = 0;
  int n_fail = 0;
  int sum_vif = 0;
  ifc i ();

  default clocking cb @(posedge clk);
    input a;
  endclocking
  global clocking @(posedge clk);
  endclocking

  sequence s_rise; !a ##1 a; endsequence

  function automatic logic [7:0] readv();
    virtual ifc vf = i;
    return vf.v;
  endfunction

  always @(cb) n_cb <= n_cb + 1;
  always @(posedge clk) if (s_rise.triggered) n_trig <= n_trig + 1;
  always @(posedge clk) if ($rose(a, @($global_clock))) n_rose <= n_rose + 1;
  always @(posedge clk) sum_vif <= sum_vif + int'(readv());
  assert property (@(cb) a |=> !a)
  else n_fail = n_fail + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= cyc % 4 == 1;
    i.v <= cyc[7:0];
    sampled <= cb.a;
    if (sampled) n_sampled <= n_sampled + 1;
    if ($test$plusargs("save_restore") != 0 && !restored) begin
      restored = 1;
      `checkd(cyc > 1, 1'b1);
    end
    if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        `stop;
      end
    end
    else if (cyc == 99) begin
      `checkd(n_cb, 99);
      `checkd(n_sampled, 24);
      `checkd(n_trig, 25);
      `checkd(n_rose, 25);
      `checkd(n_fail, 0);
      `checkd(sum_vif, 4753);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
