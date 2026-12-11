// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Triggers on changes and edges of variables, and of members of interfaces, written in every way
// the model can write them, fire as often as what they read changes

import "DPI-C" function void dpi_set(
  output int o,
  input int i
);

interface bus;
  logic [7:0] d = 0;
  logic [7:0] e = 0;
  logic [7:0] f = 0;
  logic [7:0] g;
  assign g = f + 1;
  real r = 0;
endinterface

class Writer;
  virtual bus vif;
  task automatic poke(ref logic [7:0] r, input logic [7:0] v);
    r = v;
  endtask
  task put(logic [7:0] v);
    vif.e = v;
    vif.r = v;
  endtask
  task set_wait(ref int r, input int v);
    r = v;
    #1;
    r = v + 100;
  endtask
endclass

class Counter;
  int n = 0;
endclass

module sub (
    input logic clk
);
  logic [7:0] hier = 0;
  int n_hier = 0;
  always @(hier) n_hier++;
  always @(posedge clk) hier <= hier + 1;
  // Writes a member of an interface instance from another module
  always @(posedge clk) t.b.d <= t.b.d + 1;
endmodule

module t;
  logic clk = 0;
  logic [7:0] nba = 0;
  logic [7:0] blk = 0;
  logic [7:0] byref = 0;
  logic [7:0] arr[4];
  logic [15:0] wide = 0;
  logic [7:0] pub  /*verilator public_flat_rw*/ = 0;
  logic [7:0] forced = 0;
  logic [7:0] cond = 0;
  logic [7:0] sel = 0;
  int dpi_out = 0;
  int scanned = 0;
  int rnd = 0;
  logic [7:0] data = 0;
  int n_nba = 0;
  int n_blk = 0;
  int n_byref = 0;
  int n_arr = 0;
  int n_sel = 0;
  int n_dpi = 0;
  int n_scanned = 0;
  int n_rnd = 0;
  int n_negedge = 0;
  int n_iff = 0;
  int n_pub = 0;
  int n_forced = 0;
  int n_cond = 0;
  int n_odd = 0;
  int n_ev = 0;
  int n_hx = 0;
  int n_bd = 0;
  int n_be = 0;
  int n_bg = 0;
  int n_br = 0;
  int n_vd = 0;
  int n_hits = 0;
  event ev;
  // verilator lint_off UNOPTFLAT
  logic [7:0] hx;
  logic [7:0] hy;
  // verilator lint_on UNOPTFLAT
  Writer w;
  Counter cntr = new;
  int n_cntr = 0;
  bus b ();
  virtual bus vb;

  sub u (.clk(clk));

  always @(posedge clk) nba <= nba + 1;
  always @(nba) n_nba++;
  always @(blk) n_blk++;
  always @(byref) n_byref++;
  always @(arr[2]) n_arr++;
  always @(wide[11:4]) n_sel++;
  always @(dpi_out) n_dpi++;
  always @(posedge scanned[0]) n_scanned++;
  always @(rnd) n_rnd++;
  always @(negedge nba[0]) n_negedge++;
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff ($sscanf($sformatf("%0d", data), "%d", scanned) == 1)) n_iff++;
  // verilator lint_on SIDEEFFECT
  // Public, so it may be written outside the model
  always @(pub) n_pub++;
  // Forced and released
  always @(forced) n_forced++;
  // Written only for some values of what wakes the logic writing it
  always @(data) if (data[0]) cond = data;
  always @(cond) n_cond++;
  // Calling a function
  function automatic bit odd(logic [7:0] v);
    return v[0];
  endfunction
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff odd(data)) n_odd++;
  // verilator lint_on SIDEEFFECT
  // An event, and a combinational loop the scheduler cuts with hybrid triggers
  always @(ev) n_ev++;
  // verilator lint_off ALWCOMBORDER
  always_comb hx = sel[0] ? hy + 1 : 8'd0;
  always_comb hy = sel[0] ? 8'd10 : hx;
  // verilator lint_on ALWCOMBORDER
  always @(hx) n_hx++;
  // Members of an interface: written from another module, through a virtual interface from a
  // class, and by an assignment in the interface; read directly, and through a virtual interface
  always @(b.d) n_bd++;
  always @(b.e) n_be++;
  always @(b.g) n_bg++;
  // A real member of an interface, written through a virtual interface
  always @(b.r) n_br++;
  always @(vb.d) n_vd++;
  // A member of a class
  always @(cntr.n) n_cntr++;
  // Written through a reference by a task that waits between its writes, called from the
  // action of an assertion
  int byref_wait = 0;
  int n_byref_wait = 0;
  always @(byref_wait) n_byref_wait++;
  assert property (@(posedge clk) 1'b1) w.set_wait(byref_wait, n_nba);
  // Variables many triggers read
  for (genvar k = 0; k < 300; ++k) begin : gen_hit
    always @(posedge clk iff (sel == 8'(k))) n_hits++;
  end

  initial begin
    // Methods of process and mailbox, implemented in C code of the std package
    automatic process p = process::self();
    automatic mailbox #(int) mb = new;
    mb.put(1);
    w = new;
    w.vif = b;
    vb = b;
    foreach (arr[k]) arr[k] = 0;
    #1;
    for (int i = 1; i <= 8; ++i) begin
      blk = blk + 1;
      w.poke(byref, 8'(i));
      w.put(8'(i));
      arr[i%4] = 8'(i);
      wide = wide + 16'h10;
      dpi_set(dpi_out, i);
      data = 8'(i);
      pub = 8'(i);
      sel = 8'(i * 37);
      b.f = 8'(i);
      cntr.n = i;
      if (i == 3) force forced = 8'd100;
      if (i == 5) release forced;
      if (i != 4) forced = 8'(i);
      if (i % 2 == 0)->ev;
      // verilator lint_off IGNOREDRETURN
      std::randomize(
          rnd
      ) with {
        rnd == i;
      };
      // verilator lint_on IGNOREDRETURN
      #1 clk = 1;
      #1 clk = 0;
    end
    #1;
    `checkd(n_nba, 8);
    `checkd(n_negedge, 4);
    `checkd(u.n_hier, 8);
    `checkd(n_blk, 8);
    `checkd(n_byref, 8);
    `checkd(n_arr, 2);
    `checkd(n_sel, 8);
    `checkd(n_dpi, 8);
    `checkd(n_iff, 8);
    `checkd(n_scanned, 4);
    `checkd(n_rnd, 8);
    `checkd(n_pub, 8);
    `checkd(n_forced, 7);
    `checkd(n_cond, 4);
    `checkd(n_odd, 4);
    `checkd(n_ev, 4);
    `checkd(n_hx, 8);
    `checkd(n_bd, 8);
    `checkd(n_be, 8);
    `checkd(n_bg, 8);
    `checkd(n_br, 8);
    `checkd(n_vd, 8);
    `checkd(n_cntr, 8);
    `checkd(n_byref_wait, 16);
    `checkd(n_hits, 11);
    `checkd(mb.num(), 1);
    `checkd(p.status(), process::RUNNING);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
