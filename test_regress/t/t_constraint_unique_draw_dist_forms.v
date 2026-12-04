// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A dist on a term of a uniqueness group's elements, in forms other than a plain element: each
// keeps its weights, P(lo) about 0.9 (n = 30 calls: lo >= 19 is 5 sigma below 27; a group drawn
// apart from the dist gives a few percent)

let sweep_xr(a, b) = int'(a ^ b);

typedef struct packed {
  bit [3:0] hi;
  bit [3:0] lo;
} pk_t;

// A cast of an element
class Cast;
  rand bit [7:0] w[40];
  constraint c {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 59]};
    int'(w[2]) dist {[0 : 3] :/ 9, [4 : 59] :/ 1};
  }
  function bit lo();
    return w[2] < 4;
  endfunction
  function bit ok();
    bit seen[int];
    foreach (w[i]) seen[int'(w[i])] = 1;
    return seen.size() == 40;
  endfunction
endclass

// A part-select of an element
class Part;
  rand bit [7:0] w[40];
  constraint c {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 59]};
    w[3][5:2] dist {0 :/ 9, [1 : 15] :/ 1};
  }
  function bit lo();
    return w[3][5:2] == 0;
  endfunction
  function bit ok();
    bit seen[int];
    foreach (w[i]) seen[int'(w[i])] = 1;
    return seen.size() == 40;
  endfunction
endclass

// A bit-select of an element
class Bit;
  rand bit [7:0] w[40];
  constraint c {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 59]};
    w[6][5] dist {0 :/ 1, 1 :/ 9};
  }
  function bit lo();
    return w[6][5] == 1;
  endfunction
  function bit ok();
    bit seen[int];
    foreach (w[i]) seen[int'(w[i])] = 1;
    return seen.size() == 40;
  endfunction
endclass

// A field of a packed struct element
class PackedField;
  rand pk_t w[40];
  constraint c {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 59]};
    w[3].lo dist {0 :/ 9, [1 : 15] :/ 1};
  }
  function bit lo();
    return w[3].lo == 0;
  endfunction
  function bit ok();
    bit seen[int];
    foreach (w[i]) seen[int'(w[i])] = 1;
    return seen.size() == 40;
  endfunction
endclass

// An expression of elements of a group of an array of arrays
class Nested;
  rand bit [7:0] v[4][10];
  constraint c {
    unique {v};
    foreach (v[i, j]) v[i][j] inside {[0 : 59]};
    (v[0][1] ^ v[2][3]) dist {[0 : 3] :/ 9, [4 : 255] :/ 1};
  }
  function bit lo();
    return (v[0][1] ^ v[2][3]) < 4;
  endfunction
  function bit ok();
    bit seen[int];
    foreach (v[i, j]) seen[int'(v[i][j])] = 1;
    return seen.size() == 40;
  endfunction
endclass

// An expression of elements of a group of two arrays
class ListGroup;
  rand bit [7:0] a[20];
  rand bit [7:0] b[20];
  constraint c {
    unique {a, b};
    foreach (a[i]) a[i] inside {[0 : 59]};
    foreach (b[i]) b[i] inside {[0 : 59]};
    (a[1] ^ b[1]) dist {[0 : 3] :/ 9, [4 : 255] :/ 1};
  }
  function bit lo();
    return (a[1] ^ b[1]) < 4;
  endfunction
  function bit ok();
    bit s[int];
    foreach (a[i]) s[int'(a[i])] = 1;
    foreach (b[i]) s[int'(b[i])] = 1;
    return s.size() == 40;
  endfunction
endclass

// Through this
class ThisExpr;
  rand bit [7:0] w[40];
  constraint c {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 59]};
    (this.w[0] ^ this.w[1]) dist {[0 : 3] :/ 9, [4 : 255] :/ 1};
  }
  function bit lo();
    return (w[0] ^ w[1]) < 4;
  endfunction
  function bit ok();
    bit seen[int];
    foreach (w[i]) seen[int'(w[i])] = 1;
    return seen.size() == 40;
  endfunction
endclass

// A let expansion
class LetExpr;
  rand bit [7:0] w[40];
  constraint c {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 59]};
    sweep_xr(w[0], w[1]) dist {[0 : 3] :/ 9, [4 : 255] :/ 1};
  }
  function bit lo();
    return (w[0] ^ w[1]) < 4;
  endfunction
  function bit ok();
    bit seen[int];
    foreach (w[i]) seen[int'(w[i])] = 1;
    return seen.size() == 40;
  endfunction
endclass

// A constant-folded index alias
class Alias #(int K = 2);
  rand bit [7:0] w[40];
  localparam int J = K + 1;
  constraint c {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 59]};
    (w[K - 2] ^ w[J - 2]) dist {[0 : 3] :/ 9, [4 : 255] :/ 1};
  }
  function bit lo();
    return (w[0] ^ w[1]) < 4;
  endfunction
  function bit ok();
    bit seen[int];
    foreach (w[i]) seen[int'(w[i])] = 1;
    return seen.size() == 40;
  endfunction
endclass
typedef Alias#(2) Alias2;

module t;
  localparam int N = 30;
  localparam int LO_MIN = 19;
  int lo;
  int bad;
  // verilog_format: off
  `define RUN(T) begin automatic T o = new; lo = 0; bad = 0; \
     repeat (N) begin if (o.randomize() != 1 || !o.ok()) ++bad; else lo += int'(o.lo()); end \
     `checkd(bad, 0); if (lo < LO_MIN) begin $write("%%Error: %s lo=%0d < %0d\n", `"T`", lo, LO_MIN); `stop; end end
  // verilog_format: on
  initial begin
    `RUN(Cast)
    `RUN(Part)
    `RUN(Bit)
    `RUN(PackedField)
    `RUN(Nested)
    `RUN(ListGroup)
    `RUN(ThisExpr)
    `RUN(LetExpr)
    `RUN(Alias2)
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
