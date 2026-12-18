// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  bit v;
endinterface

module t;
  ifc i0 ();

  // Test: an iff guard with a virtual interface null comparison is true on
  // each event while the handle is set (IEEE 1800-2023 9.4.2.3)
  virtual ifc gvif;
  bit gen;
  event ev;
  int hits;
  initial
    forever begin
      @(ev iff (gen || (gvif != null)));
      ++hits;
    end
  initial begin
    #1;
    gen = 1'b1;
    gvif = i0;
    #1->ev;
    #1 gen = 1'b0;
    #1->ev;
    #1->ev;
    #1 `checkd(hits, 3);
    gvif = null;
    #1->ev;
    #1 `checkd(hits, 3);
  end

  // Test: null comparisons with other terms (IEEE 1800-2023 11.4.5, 11.4.7, 11.4.8, 25.9)
  virtual ifc vif;
  virtual ifc vifs[3];
  bit en;
  wire w = en | (vif != null);
  initial begin
    bit r;
    #20;
    vif = i0;
    vifs[1] = i0;
    r = en || (vif != null);
    `checkd(r, 1'b1);
    r = en | (vif != null);
    `checkd(r, 1'b1);
    r = !en && (vif == null);
    `checkd(r, 1'b0);
    r = !en & (vif == null);
    `checkd(r, 1'b0);
    r = en || (vifs[1] != null);
    `checkd(r, 1'b1);
    r = en || (vif != (en ? null : null));
    `checkd(r, 1'b1);
    #1 `checkd(w, 1'b1);

    vif = null;
    r = en || (vif != null);
    `checkd(r, 1'b0);
    r = !en && (vif == null);
    `checkd(r, 1'b1);
    #1 `checkd(w, 1'b0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
