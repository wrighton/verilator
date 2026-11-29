// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(o, lo, hi) begin repeat (8) begin randomize_result = o.randomize(); `checkd(randomize_result, 1); `checkd(o.x inside {[lo : hi]}, 1'b1); end end
// verilog_format: on

`define NUM 8

// Dist values and range bounds whose outermost operation width replaces, as with its signed
// or real operation, of constant and of state operands

// 32-bit and real bounds of 64-bit values, as test benches write them
// verilator lint_off WIDTH
// verilator lint_off REALCVT
class Cfg;
  int lat = 5;
endclass

class PowValue;
  rand bit [63:0] x;
  constraint c {x dist {2 ** 8 := 1};}
endclass

class PowEach;
  rand bit [63:0] x;
  constraint c {x dist {2 ** 8 :/ 1};}
endclass

class PowBounds;
  rand bit [63:0] x;
  rand bit [63:0] y;
  rand bit [63:0] z;
  constraint c {
    x dist {[2 ** 4 : 2 ** 8] := 1};
    y dist {[1 : 2 ** 19] :/ 5};
    z dist {[2 ** 19 : 100000000] :/ 5};
  }
endclass

class ParamOps;
  localparam int P = 128;
  localparam int E = 8;
  localparam int MAX = 64;
  rand bit [63:0] x;
  rand bit [63:0] y;
  rand bit [63:0] z;
  constraint c {
    x dist {P * 2 := 1};
    y dist {2 ** E := 1};
    z dist {[MAX / 2 : MAX] := 1};
  }
endclass

class ConstOps;
  rand bit [63:0] x;
  rand bit [63:0] y;
  rand bit [63:0] z;
  rand bit [63:0] w;
  rand bit [63:0] v;
  constraint c {
    x dist {16 * 16 := 1};
    y dist {512 / 2 := 1};
    z dist {1280 % 1024 := 1};
    w dist {512 >>> 1 := 1};
    v dist {20 * 1024 := 90};
  }
endclass

class MacroBounds;
  rand bit [63:0] x;
  constraint c {x dist {[(`NUM + 1) : (`NUM * 2 * 3 / 4)] := 1};}
endclass

class StateOps;
  int t = 300;
  int m = 1024;
  int n = 1280;
  int s = 16;
  rand bit [63:0] x;
  rand bit [63:0] y;
  rand bit [63:0] z;
  rand bit [63:0] w;
  rand bit [63:0] v;
  constraint c {
    x dist {[1 : t / 3] :/ 5};
    y dist {[t / 3 * 2 : t] :/ 5};
    z dist {m * 4 / 256 := 10};
    w dist {n % 1024 := 1};
    v dist {s ** 2 := 1};
  }
endclass

class Nested;
  int t = 300;
  bit a = 1'b1;
  bit b = 1'b1;
  bit d = 1'b1;
  rand bit [63:0] x;
  constraint c {
    if (a) {
      if (b) {
        if (d) {
          x dist {[1 : t / 3] :/ 5};
        }
      }
    }
  }
endclass

class Selected;
  Cfg cfg = new;
  int arr[3] = '{10, 512, 3};
  rand bit [63:0] x;
  rand bit [63:0] y;
  constraint c {
    x dist {[1 : cfg.lat * 4] :/ 80};
    y dist {arr[1] / 2 := 1};
  }
endclass

class RealBounds;
  int w = 100;
  rand bit [63:0] x;
  rand bit [63:0] y;
  constraint c {
    x dist {[0 : (w * (0.5 + 0.1))] :/ 60};
    y dist {[1 : w * 0.6] :/ 60};
  }
endclass
// verilator lint_on REALCVT
// verilator lint_on WIDTH

module t;
  initial begin
    int randomize_result;
    PowValue pv;
    PowEach pe;
    PowBounds pb;
    ParamOps po;
    ConstOps co;
    MacroBounds mb;
    StateOps so;
    Nested ne;
    Selected se;
    RealBounds rb;

    pv = new;
    repeat (4) begin
      randomize_result = pv.randomize();
      `checkd(randomize_result, 1);
      `checkd(pv.x, 256);
    end
    pe = new;
    randomize_result = pe.randomize();
    `checkd(randomize_result, 1);
    `checkd(pe.x, 256);

    pb = new;
    repeat (8) begin
      randomize_result = pb.randomize();
      `checkd(randomize_result, 1);
      `checkd(pb.x inside {[16 : 256]}, 1'b1);
      `checkd(pb.y inside {[1 : 524288]}, 1'b1);
      `checkd(pb.z inside {[524288 : 100000000]}, 1'b1);
    end

    po = new;
    randomize_result = po.randomize();
    `checkd(randomize_result, 1);
    `checkd(po.x, 256);
    `checkd(po.y, 256);
    `checkd(po.z inside {[32 : 64]}, 1'b1);

    co = new;
    randomize_result = co.randomize();
    `checkd(randomize_result, 1);
    `checkd(co.x, 256);
    `checkd(co.y, 256);
    `checkd(co.z, 256);
    `checkd(co.w, 256);
    `checkd(co.v, 20480);

    mb = new;
    `checkr(mb, 9, 12)

    so = new;
    repeat (8) begin
      randomize_result = so.randomize();
      `checkd(randomize_result, 1);
      `checkd(so.x inside {[1 : 100]}, 1'b1);
      `checkd(so.y inside {[200 : 300]}, 1'b1);
      `checkd(so.z, 16);
      `checkd(so.w, 256);
      `checkd(so.v, 256);
    end

    ne = new;
    `checkr(ne, 1, 100)

    se = new;
    repeat (8) begin
      randomize_result = se.randomize();
      `checkd(randomize_result, 1);
      `checkd(se.x inside {[1 : 20]}, 1'b1);
      `checkd(se.y, 256);
    end

    rb = new;
    repeat (8) begin
      randomize_result = rb.randomize();
      `checkd(randomize_result, 1);
      `checkd(rb.x inside {[0 : 60]}, 1'b1);
      `checkd(rb.y inside {[1 : 60]}, 1'b1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
