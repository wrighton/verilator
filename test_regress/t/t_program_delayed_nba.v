// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The update of a nonblocking assignment with an intra-assignment delay a
// program thread executes is made in the Re-NBA region of the time slot it is
// due in (IEEE 1800-2023 4.4.2.8, 9.4.5), after the Reactive region, where a
// program thread resuming in that time slot reads the value before it. The
// Re-NBAs are made in the order they were executed (IEEE 1800-2023 4.6).

class Cls;
  int v = 0;
  static int r = 0;
  static int s = 0;
  // Reactive logic also calls them
  static task upd_r(int val);
    r <= #2 val;
  endtask
  static task upd_s(int val);
    s <= #2 val;
  endtask
endclass

module t;
  int a = 0;
  int seen_a = -1;
  time changed_a = 0;
  int m = 0;

  // A task of the module the program calls
  task automatic upd_m();
    m <= #2 1;
  endtask

`ifdef TEST_REACTIVE
  logic clk = 1'b0;
  initial #20 clk = 1'b1;
  assert property (@(posedge clk) 1) Cls::upd_r(2);
  // Re-NBAs of an assertion action, executed at 2
  int ra = 0;
  int rb = 0;
  int rc = 0;
  int rz = 0;
  int ra_changes = 0;
  logic clk2 = 1'b0;
  initial #2 clk2 = 1'b1;
  assert property (@(posedge clk2) 1) begin
    ra <= 9;
    rb <= #2 9;
    rc <= #2 9;
    rz <= #0 5;
    rz <= 6;
  end
  always @(ra) ra_changes = ra_changes + 1;
`endif
`ifdef TEST_FINISH
  // Ends in a time slot updates are due in, whose values are then not checked
  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
`endif

  // Variables a clocking block drives
  logic cclk = 1'b0;
  initial repeat (4) #5 cclk = ~cclk;
  int cka = 0;
  int ckb = 0;

  // A module process resuming at 2 reads the value before the update
  initial begin
    #2;
    seen_a = a;
  end
  always @(a) changed_a = $time;
  // Also due when no program thread resumes
  time changed_z = 0;
  always @(p_i.z) changed_z = $time;

  p p_i ();
endmodule

program p;
  clocking cb @(posedge t.cclk);
    output cka = t.cka;
    output #2 ckb = t.ckb;
  endclocking
  int b = 0;
  int d = 2;
  int x = 0;
  int y = 0;
  int arr[4];
  int i = 1;
  int o = 0;
  int z = 0;
  int w = 0;
  logic [7:0] pw = 0;
  int zr = 0;
  int nv = 0;
  int dz = 0;
  int za = 0;
  int zb = 0;
  int zc = 0;
  int zd = 0;
  int r3 = 0;
  Cls c;

  initial begin
    c = new;
    t.a <= #2 1;
    b <= #(d) 1;
    d = 5;
    x <= #2 1;
    y <= #1 1;
    arr[i] <= #2 1;
    i = 2;
    c.v <= #2 1;
    o <= #2 1;
    z <= #4 1;
    t.upd_m();
    // Made in the order executed
    Cls::upd_r(1);
    Cls::r <= #2 5;
    Cls::s <= #2 20;
    Cls::upd_s(1);
    w <= #2 1;
    w <= #2 2;
    w <= #2 3;
    pw[3:0] <= #2 4'h1;
    pw <= #2 8'h23;
    pw[3:0] <= #2 4'h4;
    nv <= #(64'hffff_ffff_ffff_ffff) 1;
`ifdef TEST_REACTIVE
    t.ra <= #2 1;
    t.rc <= #4 1;
`endif
    zr <= #0 1;
    // A zero delay is as no delay, so ordered with the plain nonblocking assignments
    za <= 2;
    za <= #0 1;
    zb <= #0 1;
    zb <= 2;
    zc <= 2;
    zc <= #(dz) 1;
    zd <= #(dz) 1;
    zd <= 2;
    #0;
    `checkd(zr, 0);
    #1;
    `checkd(zr, 1);
    `checkd(za, 1);
    `checkd(zb, 2);
    `checkd(zc, 1);
    `checkd(zd, 2);
    `checkd(y, 0);
    #1;
    `checkd(t.a, 0);
    `checkd(b, 0);
    `checkd(x, 0);
    `checkd(y, 1);
    `checkd(arr[1], 0);
    `checkd(c.v, 0);
    `checkd(t.m, 0);
    `checkd(Cls::r, 0);
    `checkd(Cls::s, 0);
    `checkd(w, 0);
    `checkd(o, 0);
    // Executed after the update due now, so made after it
    o <= 2;
    #0;
    `checkd(t.a, 0);
    `checkd(w, 0);
    #1;
    `checkd(t.a, 1);
    `checkd(b, 1);
    `checkd(x, 1);
    `checkd(arr[1], 1);
    `checkd(arr[2], 0);
    `checkd(c.v, 1);
    `checkd(t.m, 1);
    `checkd(Cls::r, 5);
    `checkd(Cls::s, 1);
    `checkd(w, 3);
    `checkd(pw, 8'h24);
    `checkd(o, 2);
    `checkd(t.seen_a, 0);
    `checkd(t.changed_a, 2);
`ifdef TEST_REACTIVE
    `checkd(t.ra, 9);
    `checkd(t.ra_changes, 1);
    `checkd(t.rz, 6);
    // Executed after the action's, both due at 4
    t.rb <= #1 1;
`endif
    #30;
`ifdef TEST_REACTIVE
    `checkd(Cls::r, 2);
    `checkd(t.rb, 1);
    `checkd(t.rc, 9);
`endif
    `checkd(z, 1);
    `checkd(t.changed_z, 4);
    `checkd(nv, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Updates of variables a clocking block drives are made as before, not ordered with its
  // drives
  initial begin
    t.cka <= #5 1;
    #3 t.ckb <= #4 1;
    @(cb);
    cb.cka <= 7;
    cb.ckb <= 7;
    #10;
    `checkd(t.cka, 7);
    `checkd(t.ckb, 1);
  end

  // A plain nonblocking assignment executed when a delayed update of the same variable is due,
  // made after it
  initial begin
    r3 <= #8 10;
    #8 r3 <= 30;
    #1 `checkd(r3, 30);
  end
endprogram
