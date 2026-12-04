// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A large one-dimensional array of the model is read whole, a small one by element, and a large
// array of arrays by each of its arrays whole, unless they are short; a whole value of another
// form is read by element instead, and nothing is written from a failed read

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

typedef bit [7:0] row_t[];

class Nested;
  rand row_t g[11];
  constraint c_g {
    foreach (g[i]) g[i].size() == 100;
    foreach (g[i, j]) g[i][j] != 0;
  }
endclass

// Arrays of arrays at the limits of the read by array, drawn apart from 7, as which the tamper
// outer_all answers each array of g read so: of arrays of 3, and of 1020 elements, by element;
// of 1024 elements of arrays of 4, by array
class Short3;
  rand row_t g[342];
  constraint c_g {
    foreach (g[i]) g[i].size() == 3;
    foreach (g[i, j]) g[i][j] != 8'd7;
  }
endclass
class Few4;
  rand row_t g[255];
  constraint c_g {
    foreach (g[i]) g[i].size() == 4;
    foreach (g[i, j]) g[i][j] != 8'd7;
  }
endclass
class Enough4;
  rand row_t g[256];
  constraint c_g {
    foreach (g[i]) g[i].size() == 4;
    foreach (g[i, j]) g[i][j] != 8'd7;
  }
endclass

typedef shortint srow_t[];

// Of a queue of signed elements, read by array; and of short arrays, read by element
class Shapes;
  rand srow_t h[$];
  rand row_t s[70];
  constraint c_s {
    h.size() == 4;
    foreach (h[i]) h[i].size() == 260;
    foreach (h[i, j]) h[i][j] < 16'sd0;
    foreach (s[i]) s[i].size() == 1;
    foreach (s[i, j]) s[i][j] > 8'd200;
  }
endclass

class Whole;
  rand bit [7:0] d[];
  constraint c_d {
    d.size() == 100;
    foreach (d[i]) d[i] != 0;
  }
endclass

class Kinds;
  rand bit [7:0] f[100];
  rand bit [15:0] q[$];
  rand bit [7:0] s[];
  constraint c_k {
    q.size() == 80;
    s.size() == 10;
    foreach (f[i]) f[i] inside {[1 : 9]};
    foreach (q[i]) q[i] > 16'd10;
    foreach (s[i]) s[i] < 8'd5;
  }
endclass

module t;
  initial begin
    automatic Whole w = new;
    automatic Kinds k = new;
    automatic Nested n = new;
    automatic Shapes sh = new;
    automatic Short3 e3 = new;
    automatic Few4 e4 = new;
    automatic Enough4 en = new;
    automatic string want;
    automatic int ok;
    if (!$value$plusargs("want=%s", want)) want = "solved";
    w.d = new[100];
    foreach (w.d[i]) w.d[i] = 8'd1;
    ok = w.randomize();
    if (want == "failed") begin
      // Neither the whole read nor the one by element is written
      `checkd(ok, 0);
      foreach (w.d[i]) `checkd(w.d[i], 8'd1);
    end
    else if (want == "stores") begin
      `checkd(ok, 1);
      `checkd(w.d.size(), 100);
      foreach (w.d[i]) `checkd(w.d[i], i == 5 ? 8'h0b : i == 6 ? 8'd3 : 8'd7);
    end
    else begin
      `checkd(ok, 1);
      `checkd(w.d.size(), 100);
      foreach (w.d[i]) `checkd(w.d[i] != 0, 1'b1);
      // Read whole, though not written
      w.d.rand_mode(0);
      foreach (w.d[i]) w.d[i] = 8'd2;
      ok = w.randomize();
      `checkd(ok, 1);
      foreach (w.d[i]) `checkd(w.d[i], 8'd2);
      ok = k.randomize();
      `checkd(ok, 1);
      foreach (k.f[i]) `checkd(k.f[i] inside {[1 : 9]}, 1'b1);
      `checkd(k.q.size(), 80);
      foreach (k.q[i]) `checkd(k.q[i] > 16'd10, 1'b1);
      `checkd(k.s.size(), 10);
      foreach (k.s[i]) `checkd(k.s[i] < 8'd5, 1'b1);
      ok = sh.randomize();
      `checkd(ok, 1);
      `checkd(sh.h.size(), 4);
      foreach (sh.h[i]) `checkd(sh.h[i].size(), 260);
      foreach (sh.h[i, j]) `checkd(sh.h[i][j] < 16'sd0, 1'b1);
      foreach (sh.s[i]) `checkd(sh.s[i].size(), 1);
      foreach (sh.s[i, j]) `checkd(sh.s[i][j] > 8'd200, 1'b1);
      // g[0], as answered, in the store forms: g[0][5] is 0x0b, g[0][6] 3 and the others 7
      if (want == "nfailed") begin
        foreach (n.g[i]) begin
          n.g[i] = new[100];
          foreach (n.g[i][j]) n.g[i][j] = 8'd1;
        end
      end
      ok = n.randomize();
      if (want == "nfailed") begin
        // Neither the read by array nor any other is written
        `checkd(ok, 0);
        foreach (n.g[i, j]) `checkd(n.g[i][j], 8'd1);
      end
      else begin
        `checkd(ok, 1);
        foreach (n.g[i]) `checkd(n.g[i].size(), 100);
        foreach (n.g[i, j]) begin
          if (want == "nstores" && i == 0) begin
            `checkd(n.g[i][j], j == 5 ? 8'h0b : j == 6 ? 8'd3 : 8'd7);
          end
          else if (want == "nfallback" && i == 0 && j == 0) begin
            // Read again by element, not from the stores answered
            `checkd(n.g[0][5] == 8'h0b && n.g[0][6] == 8'd3 && n.g[0][0] == 8'd7, 1'b0);
          end
          else begin
            `checkd(n.g[i][j] != 0, 1'b1);
          end
        end
      end
      if (want == "solved" || want == "edge") begin
        ok = e3.randomize();
        `checkd(ok, 1);
        ok = e4.randomize();
        `checkd(ok, 1);
        ok = en.randomize();
        `checkd(ok, 1);
        foreach (e3.g[i, j]) `checkd(e3.g[i][j] != 8'd7, 1'b1);
        foreach (e4.g[i, j]) `checkd(e4.g[i][j] != 8'd7, 1'b1);
        foreach (en.g[i, j]) `checkd(en.g[i][j] == 8'd7, want == "edge");
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
