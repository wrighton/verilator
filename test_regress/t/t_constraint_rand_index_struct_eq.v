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

typedef struct {bit [7:0] sub[3];} arr_t;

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

// An integral array member of an element a random index selects, compared with an array
class ArrMember;
  arr_t items[4];
  bit [7:0] want[3];
  rand bit [1:0] idx;
  constraint c {items[idx].sub == want;}
endclass

class ArrMemberNe;
  arr_t items[4];
  bit [7:0] want[3];
  rand bit [1:0] idx;
  constraint c {items[idx].sub != want;}
endclass

// Of a struct whose member has a default value of an assignment pattern
typedef struct {bit [7:0] sub[3] = '{8'd4, 8'd5, 8'd6};} arr_init_t;

class ArrMemberInit;
  arr_init_t items[4];
  bit [7:0] want[3];
  rand bit [1:0] idx;
  constraint c {items[idx].sub == want;}
endclass

// Of an array member of two dimensions
typedef struct {bit [3:0] grid[2][2];} grid_t;

class GridMember;
  grid_t items[4];
  bit [3:0] want[2][2];
  rand bit [1:0] idx;
  constraint c {items[idx].grid == want;}
endclass

// Of a random struct array, compared with a random array
class RandArrMember;
  rand arr_t items[4];
  rand bit [7:0] want[3];
  rand bit [1:0] idx;
  constraint c {items[idx].sub == want;}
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
      automatic ArrMember am = new;
      automatic ArrMemberNe amn = new;
      foreach (am.items[i]) foreach (am.items[i].sub[j]) am.items[i].sub[j] = 8'(i * 10 + j);
      am.want = am.items[2].sub;
      repeat (20) begin
        ok = am.randomize();
        `checkd(ok, 1);
        `checkd(am.idx, 2);
      end
      amn.items = am.items;
      amn.want = am.want;
      repeat (20) begin
        ok = amn.randomize();
        `checkd(ok, 1);
        `checkd(amn.items[amn.idx].sub != amn.want, 1);
      end
    end
    begin
      automatic ArrMemberInit ami = new;
      `checkd(ami.items[3].sub[1], 5);
      foreach (ami.items[i]) ami.items[i].sub[0] = 8'(i);
      ami.want = ami.items[2].sub;
      repeat (20) begin
        ok = ami.randomize();
        `checkd(ok, 1);
        `checkd(ami.idx, 2);
      end
    end
    begin
      automatic GridMember gm = new;
      foreach (gm.items[i]) begin
        foreach (gm.items[i].grid[j, k]) gm.items[i].grid[j][k] = 4'(i * 4 + j * 2 + k);
      end
      gm.want = gm.items[1].grid;
      repeat (20) begin
        ok = gm.randomize();
        `checkd(ok, 1);
        `checkd(gm.idx, 1);
      end
    end
    begin
      automatic RandArrMember ram = new;
      repeat (20) begin
        ok = ram.randomize();
        `checkd(ok, 1);
        `checkd(ram.items[ram.idx].sub == ram.want, 1);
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
