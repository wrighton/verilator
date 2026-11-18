// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Members of several interfaces written through virtual interfaces, interleaved, and not in the
// order of their names: the triggers follow the order of the writes, grouped by interface in the
// order each is first written

interface ifc_a;
  int zz;
  int mm;
  int aa;
endinterface

interface ifc_b;
  int yy;
  int bb;
endinterface

interface ifc_c;
  int xx;
  int cc;
endinterface

module t;
  ifc_a ua ();
  ifc_b ub ();
  ifc_c uc ();

  virtual ifc_a va = ua;
  virtual ifc_b vb = ub;
  virtual ifc_c vc = uc;

  int sum;
  always_comb sum = va.zz + va.mm + va.aa + vb.yy + vb.bb + vc.xx + vc.cc;

  initial begin
    for (int i = 1; i < 10; ++i) begin
      vb.yy = i;
      va.zz = 2 * i;
      vc.xx = 4 * i;
      vb.bb = 8 * i;
      va.mm = 16 * i;
      vc.cc = 32 * i;
      va.aa = 64 * i;
      #1;
      `checkd(sum, 127 * i);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
