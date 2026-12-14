// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A clocking block, a sequence's triggered state and a virtual interface in a function, which need
// events and interface references the compiler makes, are saved and restored (--savable)
interface ifc;
  int v;
endinterface

module t (
    input clk
);
  integer cyc = 0;
  int d = 0;
  int seen = 0;
  int via_vif = 0;
  ifc i ();

  clocking cb @(posedge clk);
    input d;
  endclocking

  sequence s_d;
    @(posedge clk) d == 5;
  endsequence

  function automatic int read_vif(virtual ifc vi);
    virtual ifc local_vi = vi;
    return local_vi.v;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    d <= cyc;
    i.v <= cyc * 2;
    if (s_d.triggered) seen <= seen + 1;
    via_vif <= read_vif(i);
    if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        `stop;
      end
    end
    else if (cyc == 99) begin
      `checkd(seen, 1);
      `checkd(cb.d, 98);
      `checkd(via_vif, 194);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
