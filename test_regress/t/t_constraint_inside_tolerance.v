// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

class Cls;
  rand int x;
  rand bit [7:0] y;
  rand int z;
  int c = 40;
  constraint c_x {x inside {[c +/- 3]};}
  constraint c_y {y inside {[100 +%- 10]};}
  constraint c_z {z dist {[-20 +/- 2] := 1, [20 +%- 10] :/ 1};}
endclass

module t;
  initial begin
    // Test: class constraints with inside and dist
    automatic Cls o = new;
    automatic int nlo = 0;
    int seen[int];
    repeat (200) begin
      int ok;
      ok = o.randomize();
      `checkh(ok, 1);
      `checkh(o.x inside {[37:43]}, 1'b1);
      `checkh(o.y inside {[90:110]}, 1'b1);
      `checkh(o.z inside {[-22:-18], [18:22]}, 1'b1);
      if (o.z < 0) ++nlo;
      seen[o.x] = 1;
    end
    // 5 values of weight 1 against 1 of weight 1 shared: 5 in 6 below 0, within 5 sigma
    `checkh(nlo >= 140 && nlo <= 193, 1'b1);
    `checkh(seen.size() > 4, 1'b1);

    // Test: inline constraint
    repeat (20) begin
      int ok;
      int v;
      ok = std::randomize(v) with {v inside {[1000 +/- 1]};};
      `checkh(ok, 1);
      `checkh(v inside {999, 1000, 1001}, 1'b1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
