// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A comparison of an unpacked array or struct of integral values, as an element of an array of
// them a random index selects, compares all its values, of every element and member in turn
// (IEEE 1800-2023 7.4.6, 11.2.2)

typedef struct {
  rand bit [3:0] a;
  bit [5:0] b;
} rec_t;

typedef struct {rec_t sub[2];} outer_t;

typedef struct {
  int v;
  string s;
} str_t;

class Eq;
  outer_t items[6];
  rec_t want[2];
  rand int unsigned idx;
  constraint c {
    idx < 6;
    items[idx].sub == want;
  }
endclass

class Neq;
  outer_t items[6];
  rec_t want[2];
  rand int unsigned idx;
  constraint c {
    idx < 6;
    items[idx].sub != want;
  }
endclass

// A string has no value as a concatenated bit vector: unsupported, with a warning
class StrStruct;
  str_t a[4];
  str_t u;
  rand bit [1:0] k;
  constraint c {a[k] == u;}
endclass

class Rows;
  int rows[4][3];
  int want[3];
  rand bit [1:0] idx;
  constraint c {rows[idx] == want;}
endclass

// An unpacked struct of rand_mode(0) compares to a struct by all its values
class PinStruct;
  rand rec_t s;
  rec_t want;
  rand bit [3:0] x;
  constraint c {
    s == want -> x == 4'd9;
    !(s == want) -> x == 4'd1;
  }
endclass

class PinNested;
  rand outer_t o;
  outer_t want;
  rand bit [3:0] x;
  constraint c {
    o == want -> x == 4'd9;
    !(o == want) -> x == 4'd1;
  }
endclass

module t;
  initial begin
    int ok;
    begin
      automatic Eq eq = new;
      automatic Neq ne = new;
      eq.want[0] = '{a: 4'd3, b: 6'd7};
      eq.want[1] = '{a: 4'd5, b: 6'd9};
      foreach (eq.items[i]) foreach (eq.items[i].sub[j]) eq.items[i].sub[j] = '{a: 4'd8, b: 6'd1};
      eq.items[4].sub = eq.want;
      // Equal to want but in the low bit of its first value, or in its last value
      eq.items[1].sub[0] = '{a: 4'd1, b: 6'd7};
      eq.items[1].sub[1] = eq.want[1];
      eq.items[2].sub[0] = eq.want[0];
      eq.items[2].sub[1] = '{a: 4'd5, b: 6'd8};
      repeat (20) begin
        ok = eq.randomize();
        `checkd(ok, 1);
        `checkd(eq.idx, 4);
      end
      ne.want = eq.want;
      ne.items = eq.items;
      repeat (20) begin
        ok = ne.randomize();
        `checkd(ok, 1);
        `checkd(ne.items[ne.idx].sub != ne.want, 1);
      end
    end
    begin
      automatic Rows rw = new;
      foreach (rw.rows[i, j]) rw.rows[i][j] = i * 10 + j;
      rw.want = rw.rows[2];
      repeat (20) begin
        ok = rw.randomize();
        `checkd(ok, 1);
        `checkd(rw.idx, 2);
      end
    end
    begin
      automatic StrStruct ss = new;
      foreach (ss.a[i]) ss.a[i] = '{v: i, s: "x"};
      ss.u = ss.a[2];
      // Result unsupported, not checked
      void'(ss.randomize());
    end
    begin
      automatic PinStruct pst = new;
      pst.want = '{a: 4'd3, b: 6'd4};
      pst.s = pst.want;
      pst.s.rand_mode(0);
      ok = pst.randomize();
      `checkd(ok, 1);
      `checkd(pst.x, 9);
      pst.s.b = 6'd5;
      ok = pst.randomize();
      `checkd(ok, 1);
      `checkd(pst.x, 1);
    end
    begin
      automatic PinNested pnd = new;
      pnd.want.sub[0] = '{a: 4'd1, b: 6'd2};
      pnd.want.sub[1] = '{a: 4'd3, b: 6'd4};
      pnd.o = pnd.want;
      pnd.o.rand_mode(0);
      ok = pnd.randomize();
      `checkd(ok, 1);
      `checkd(pnd.x, 9);
      pnd.o.sub[1].b = 6'd5;
      ok = pnd.randomize();
      `checkd(ok, 1);
      `checkd(pnd.x, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
