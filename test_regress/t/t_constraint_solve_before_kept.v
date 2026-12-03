// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Layers of solve...before that sampling takes nothing for, as few of their values are
// legal, are solved in the problem built for the first, not in one built again for each
// (see the .py), and still take each legal value about as often (IEEE 1800-2023 18.5.10)

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);

class Tight;
  rand bit [5:0] x;
  rand bit [5:0] y;
  rand bit [7:0] u;
  rand bit [15:0] w;
  constraint c {
    {x, y} inside {12'd5, 12'd1234, 12'd4000};
    ({x, y} == 12'd5) -> u == 8'd7;
    u inside {8'd7, 8'd99};
    w > 16'(u);
  }
  constraint c_order {
    solve x, y before u;
    solve u before w;
  }
endclass

// Layers that sampling takes values for, solved as before
class Wide;
  rand bit [7:0] a;
  rand bit [7:0] b;
  rand bit [15:0] c;
  constraint k {
    a < 8'd250;
    b != a;
    c > 16'(b);
  }
  constraint c_order {
    solve a before b;
    solve b before c;
  }
endclass

module t;
  int randomize_result;
  initial begin
    automatic Tight t = new;
    automatic Wide w = new;
    automatic int xy[3] = '{0, 0, 0};
    automatic int u7 = 0;
    t.srandom(1);
    repeat (300) begin
      randomize_result = t.randomize();
      `checkd(randomize_result, 1);
      case ({t.x, t.y})
        12'd5: begin
          ++xy[0];
          `checkd(t.u, 8'd7);
        end
        12'd1234: ++xy[1];
        12'd4000: ++xy[2];
        default: `stop;
      endcase
      if (t.u == 8'd7) ++u7;
      `checkd(t.u == 8'd7 || t.u == 8'd99, 1'b1);
      `checkd(t.w > 16'(t.u), 1'b1);
    end
    // 100 each expected, as the layer of x and y is solved first, not 60 / 120 / 120
    foreach (xy[i]) `check_range(xy[i], 70, 130);
    // 100 forced, and half of the other 200
    `check_range(u7, 165, 235);
    w.srandom(1);
    repeat (50) begin
      randomize_result = w.randomize();
      `checkd(randomize_result, 1);
      `checkd(w.a < 8'd250, 1'b1);
      `checkd(w.b != w.a, 1'b1);
      `checkd(w.c > 16'(w.b), 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
