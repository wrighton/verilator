// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Soft constraints and dists, randomized while t_randomize_soft_relax_reply has the tamper solver
// take too long on some checks or reply otherwise than z3

// Soft constraints on scalars and on the size of an inner array, the highest of the two on c
// kept, all others kept too, with constraints on the elements
class HeldSlow;
  rand bit [7:0] aa[][];
  rand bit [31:0] c;
  rand bit [31:0] d;
  constraint h {
    aa.size() == 2;
    foreach (aa[i]) aa[i].size() > 0 -> aa[i][0] == 8'd1;
    foreach (aa[i, j]) aa[i][j] != 8'h5a;
  }
  constraint s_lo {soft c == 32'h0000_2424;}
  constraint s_hi {soft c == 32'h0000_7e7e;}
  constraint s_size {
    soft d == 32'h0000_6d6d;
    soft aa[1].size() == 2;
  }
endclass

// A soft constraint conflicting with the hard constraints, and an array large enough to be read
// whole
class HeldWhole;
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [7:0] d[];
  rand bit [7:0] idx;
  constraint h {
    (a ^ b) != 32'h0000_0e0e;
    d.size() == 100;
    foreach (d[i]) d[i] != 8'd0;
    idx < 8'd100;
    d[idx] == 8'h55;
  }
  constraint s {soft (a ^ b) == 32'h0000_0e0e;}
endclass

// Dists drawn by their weights against the solver
class FourDist;
  rand bit [7:0] a;
  rand bit [7:0] b;
  rand bit [7:0] c;
  rand bit [7:0] d;
  rand bit [15:0] salt;
  constraint k {
    salt[0] == a[0];
    (a ^ 8'h55) dist {
      0 := 1,
      127 := 1
    };
    (b ^ 8'h55) dist {
      0 := 1,
      127 := 1
    };
    (c ^ 8'h55) dist {
      0 := 1,
      127 := 1
    };
    (d ^ 8'h55) dist {
      0 := 1,
      127 := 1
    };
  }
endclass

module t;
  function automatic bit dist_value(bit [7:0] v);
    return v == 8'h55 || v == 8'h2a;
  endfunction

  initial begin
    automatic int randomize_result;
    automatic int calls = 2;
    void'($value$plusargs("CALLS=%d", calls));
    if ($test$plusargs("HELDSLOW")) begin
      // The softs kept and the hard constraints hold
      repeat (calls) begin
        automatic HeldSlow hs = new;
        hs.aa = new[1];
        hs.aa[0] = new[3];
        randomize_result = hs.randomize();
        `checkd(randomize_result, 1);
        `checkh(hs.c, 32'h7e7e);
        `checkh(hs.d, 32'h6d6d);
        `checkd(hs.aa.size(), 2);
        `checkd(hs.aa[1].size(), 2);
        foreach (hs.aa[i]) if (hs.aa[i].size() > 0) `checkh(hs.aa[i][0], 8'd1);
        foreach (hs.aa[i, j]) `checkd(hs.aa[i][j] != 8'h5a, 1'b1);
      end
    end else if ($test$plusargs("HELDWHOLE")) begin
      // The soft dropped, the hard constraints hold, or randomize() fails and leaves the
      // object as it was
      automatic int fails = 0;
      void'($value$plusargs("FAILS=%d", fails));
      repeat (calls) begin
        automatic HeldWhole hw = new;
        hw.a = 32'h1234;
        hw.b = 32'h1234;
        randomize_result = hw.randomize();
        if (fails > 0) begin
          fails = fails - 1;
          `checkd(randomize_result, 0);
          `checkh(hw.a ^ hw.b, 32'h0);
          `checkd(hw.d.size(), 0);
        end else begin
          `checkd(randomize_result, 1);
          `checkd((hw.a ^ hw.b) != 32'h0e0e, 1'b1);
          `checkd(hw.d.size(), 100);
          foreach (hw.d[i]) `checkd(hw.d[i] != 8'd0, 1'b1);
          `checkd(hw.idx < 8'd100, 1'b1);
          `checkh(hw.d[hw.idx], 8'h55);
        end
      end
    end else if ($test$plusargs("FOURDIST")) begin
      // Each dist takes a value of its items
      automatic FourDist fd = new;
      fd.srandom(31);
      randomize_result = fd.randomize();
      `checkd(randomize_result, 1);
      `checkd(dist_value(fd.a), 1'b1);
      `checkd(dist_value(fd.b), 1'b1);
      `checkd(dist_value(fd.c), 1'b1);
      `checkd(dist_value(fd.d), 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
