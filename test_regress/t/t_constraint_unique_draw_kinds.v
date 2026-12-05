// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A large group of signed elements, solved as before, not drawn
class Signed;
  rand int s[64];
  constraint c {
    unique {s};
    foreach (s[i]) s[i] inside {[-100 : 100]};
  }
endclass

// A group of a domain of adjacent ranges, nearly full, drawn from them as one
class Adjacent;
  rand bit [7:0] w[40];
  constraint c {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 19], [20 : 59]};
  }
endclass

// A group of two arrays of different domains, solved as before, not drawn
class Differ;
  rand bit [5:0] a[20];
  rand bit [5:0] b[20];
  constraint c {
    unique {a, b};
    foreach (a[i]) a[i] inside {[0 : 39]};
    foreach (b[i]) b[i] inside {[0 : 47]};
  }
endclass

module t;
  int randomize_result;

  initial begin
    automatic Signed sg = new;
    automatic Adjacent ad = new;
    automatic Differ df = new;
    repeat (3) begin
      automatic bit seen[int];
      randomize_result = sg.randomize();
      `checkd(randomize_result, 1);
      foreach (sg.s[i]) begin
        `checkd(sg.s[i] >= -100 && sg.s[i] <= 100, 1);
        seen[sg.s[i]] = 1;
      end
      `checkd(seen.size(), 64);
    end
    repeat (3) begin
      automatic bit seen[int];
      randomize_result = ad.randomize();
      `checkd(randomize_result, 1);
      foreach (ad.w[i]) begin
        `checkd(ad.w[i] < 60, 1);
        seen[int'(ad.w[i])] = 1;
      end
      `checkd(seen.size(), 40);
    end
    repeat (3) begin
      automatic bit seen[int];
      randomize_result = df.randomize();
      `checkd(randomize_result, 1);
      foreach (df.a[i]) begin
        `checkd(df.a[i] < 40, 1);
        seen[int'(df.a[i])] = 1;
      end
      foreach (df.b[i]) begin
        `checkd(df.b[i] < 48, 1);
        seen[int'(df.b[i])] = 1;
      end
      `checkd(seen.size(), 40);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
