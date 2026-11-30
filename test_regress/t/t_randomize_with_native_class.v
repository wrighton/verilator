// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The elements a 'with' constraint reads one at a time are sampled natively also with the
// constraints of the class, whose other variables randomization without the solver sets

class Sized;
  rand bit [7:0] q[$];
  int n;
  constraint c_size {q.size() == n;}
endclass

class Other;
  rand bit [7:0] q[$];
  rand bit [7:0] x;
  rand bit [7:0] y;
  constraint c_x {x < 8'd10;}
endclass

module t;
  initial begin
    automatic Sized sized = new;
    automatic Other other = new;
    int ok;
    int changed;

    sized.n = 20000;
    repeat (3) begin
      ok = sized.randomize() with {foreach (q[i]) q[i] < 100;};
      `checkd(ok, 1);
      `checkd(sized.q.size(), 20000);
      foreach (sized.q[i]) `checkd(sized.q[i] < 100, 1);
    end

    changed = 0;
    repeat (20) begin
      other.y = 8'h5a;
      ok = other.randomize() with {
        q.size() == 1000;
        foreach (q[i]) q[i] inside {[200 : 209]};
      };
      `checkd(ok, 1);
      `checkd(other.x < 10, 1);
      `checkd(other.q.size(), 1000);
      foreach (other.q[i]) `checkd(other.q[i] inside {[200 : 209]}, 1);
      changed += other.y != 8'h5a;
    end
    `checkd(changed > 15, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
