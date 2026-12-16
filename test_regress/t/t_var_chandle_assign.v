// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A non-standard value assigned to a chandle keeps its value, so zero is null

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef chandle ch_t;

task automatic set_real(output real o, input int v);
  o = v;
endtask

class Cls;
  chandle m;
  function new(int v);
    // verilator lint_off NONSTD
    m = v;
    // verilator lint_on NONSTD
  endfunction
endclass

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  chandle h;
  chandle hn;
  chandle hr;
  ch_t hc;
  Cls o;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    // verilator lint_off NONSTD
    h = cyc[1:0];
    hn <= {cyc[2:0], 61'h0};
    set_real(hr, cyc % 3);
    // verilator lint_on NONSTD
    hc = ch_t'(cyc % 3);
    `checkd(h == null, cyc[1:0] == 0);
    o = new(cyc % 2);
    `checkd(o.m == null, cyc % 2 == 0);
    `checkd(hc == null, cyc % 3 == 0);
    `checkd(hr == null, cyc % 3 == 0);
    if (cyc > 0) `checkd(hn == null, (cyc - 1) % 8 == 0);
    if (cyc == 9) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
