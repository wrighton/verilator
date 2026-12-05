// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A copy of an object reads the keys of its own associative array, read by a random key in
// its constraints, also once the object it was copied from is gone

class Held;
  rand bit [7:0] aa[int];
  rand int k;
  rand bit [7:0] v;
  constraint c {
    k inside {[0 : 9]};
    v == aa[k];
  }
  function new();
    aa = '{2: 8'h22, 5: 8'h55, default: 8'h77};
  endfunction
endclass

class Want extends Held;
  rand bit [7:0] want;
  constraint c_want {v == want;}
endclass

module t;
  initial begin
    automatic Want h = new;
    automatic Want hc;
    automatic Want hn = new;
    automatic Want hnc;
    automatic int ok;
    // Copied after it was randomized
    h.aa.rand_mode(0);
    h.want.rand_mode(0);
    h.want = 8'h55;
    ok = h.randomize();
    `checkh(ok, 1);
    `checkh(h.k, 5);
    hc = new h;
    hc.aa = '{8: 8'h88, default: 8'h77};
    hc.want = 8'h88;
    h = null;
    // Lets the object copied be freed
    #1;
    repeat (2) begin
      ok = hc.randomize();
      `checkh(ok, 1);
      `checkh(hc.k, 8);
    end
    // Also with a randomize() with clause, the default of a key it does not hold
    hc.want = 8'h77;
    ok = hc.randomize() with {k != 4;};
    `checkh(ok, 1);
    `checkh(hc.aa.exists(hc.k), 0);
    // Copied before it was randomized
    hn.aa.rand_mode(0);
    hn.want.rand_mode(0);
    hnc = new hn;
    hnc.aa = '{3: 8'h33, default: 8'h77};
    hnc.want = 8'h33;
    hn = null;
    #1;
    ok = hnc.randomize();
    `checkh(ok, 1);
    `checkh(hnc.k, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
