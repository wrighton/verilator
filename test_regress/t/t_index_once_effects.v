// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The index of a compound assignment or an increment is evaluated once, also when it calls a
// function whose only side effect is a write through a class handle or a hierarchical reference

class Ctr;
  int n;
  int arr[4];
endclass

interface ifc;
  int n;
endinterface

module sub;
  int n;
endmodule

module t;
  sub u ();
  ifc i ();
  Ctr h;
  int a[4];
  int q[$];
  int m[int];
  int ml[longint];
  logic [31:0] w;
  logic [7:0] x;
  logic [1:0] i2;
  int r;
  int k;
  typedef type (1 + 2) sum_t;
  sum_t sum;

  function automatic int g(Ctr c);
    c.n++;
    return 1;
  endfunction
  function automatic int gLocal();
    Ctr c;
    c = h;
    c.n++;
    return 1;
  endfunction
  function automatic int gVif(virtual ifc vi);
    vi.n++;
    return 1;
  endfunction
  function automatic int one();
    return 1;
  endfunction
  function automatic int wid(int v);
    return v;
  endfunction
  function automatic logic [1:0] g2(Ctr c);
    c.n++;
    return 2'd1;
  endfunction
  function automatic int gHier();
    u.n++;
    return 1;
  endfunction

  initial begin
    h = new;
    a = '{0, 6, 10, 0};
    a[g(h)] *= 0;
    `checkd(h.n, 1);
    `checkd(a[1], 0);
    `checkd(a[2], 10);
    h.n = 0;
    a = '{0, 6, 10, 0};
    a[g(h)] += 1;
    `checkd(h.n, 1);
    `checkd(a[1], 7);
    h.n = 0;
    a = '{0, 6, 10, 0};
    a[g(h)] |= -1;
    `checkd(h.n, 1);
    `checkd(a[1], -1);
    h.n = 0;
    a = '{0, 6, 10, 0};
    a[g(h)] <<= 32;
    `checkd(h.n, 1);
    `checkd(a[1], 0);
    h.n = 0;
    a = '{0, 6, 10, 0};
    a[g(h)]++;
    `checkd(h.n, 1);
    `checkd(a[1], 7);
    `checkd(a[2], 10);
    h.n = 0;
    a = '{0, 6, 10, 0};
    r = a[g(h)]++;
    `checkd(h.n, 1);
    `checkd(r, 6);
    `checkd(a[1], 7);
    h.n = 0;
    a = '{0, 6, 10, 0};
    r = --a[g(h)];
    `checkd(h.n, 1);
    `checkd(r, 5);
    h.n = 0;
    q = '{0, 6, 10, 0};
    q[g(h)] *= 0;
    `checkd(h.n, 1);
    `checkd(q[1], 0);
    h.n = 0;
    m[1] = 6;
    m[2] = 10;
    m[g(h)]++;
    `checkd(h.n, 1);
    `checkd(m[1], 7);
    h.n = 0;
    h.arr = '{0, 6, 10, 0};
    h.arr[g(h)] &= 0;
    `checkd(h.n, 1);
    `checkd(h.arr[1], 0);
    h.n = 0;
    w = 32'h0000_ff00;
    w[g(h)*8+:8] *= 0;
    `checkd(h.n, 1);
    `checkd(w, 0);
    h.n = 0;
    a = '{0, 6, 10, 0};
    gLocal_index : begin
      a[gLocal()] *= 0;
    end
    `checkd(h.n, 1);
    `checkd(a[1], 0);
    a = '{0, 6, 10, 0};
    i.n = 0;
    a[gVif(i)]++;
    `checkd(i.n, 1);
    `checkd(a[1], 7);
    a = '{0, 6, 10, 0};
    u.n = 0;
    a[gHier()] *= 0;
    `checkd(u.n, 1);
    `checkd(a[1], 0);
    // The index of an associative array is taken as its key, so does not overflow
    /* verilator lint_off WIDTHEXPAND */
    h.n = 0;
    m.delete();
    m[((g(h)==1)?2'd3+2'd1 : 2'd0)]++;
    `checkd(h.n, 1);
    `checkd(m.exists(4), 1);
    `checkd(m[4], 1);
    ml[((g(h)==1)?2'd3*2'd2 : 2'd0)] += 2;
    `checkd(h.n, 2);
    `checkd(ml[6], 2);
    /* verilator lint_on WIDTHEXPAND */
    // A variable of the type of an unsized number has its width and state
    sum = 'x;
    `checkd($isunknown(sum), 0);
    `checkd($bits(sum), 32);
    // A narrow index, whose operands are self-determined
    a = '{0, 0, 0, 0};
    a[{wid(2) {1'b0}}+1]++;
    `checkd(a[1], 1);
    h.n = 0;
    i2 = 2'd1;
    a[i2+g2(h)] += 2;
    a[g2(h)+1'b1] *= 3;
    `checkd(h.n, 2);
    `checkd(a[2], 6);
    // An index of the type of an unsized number
    a = '{0, 6, 10, 0};
    a[((one()==1)?1 : 0)]++;
    `checkd(a[1], 7);
    a[((one()==1)?1 : 0)] += 5;
    `checkd(a[1], 12);
    r = a[((one()==1)?1 : 0)]--;
    `checkd(r, 12);
    `checkd(a[1], 11);
    a = '{0, 1, 10, 0};
    a[a[((one()==1)?1 : 0)]]++;
    `checkd(a[1], 2);
    q = '{0, 6, 10, 0};
    q[((one()==1)?1 : 0)] += 2;
    `checkd(q[1], 8);
    h.n = 0;
    a = '{0, 6, 10, 0};
    a[((g(h)==1)?2 : 0)] += 2;
    `checkd(h.n, 1);
    `checkd(a[2], 12);
    // A '$' in the index, the width of an indexed part select and the bounds of a range stay
    q = '{0, 6, 10, 3};
    q[$-one()]--;
    `checkd(q[2], 9);
    q = '{0, 6, 10, 3};
    q[$-g(h)] += 5;
    `checkd(q[2], 15);
    q = '{0, 6, 10, 3};
    r = q[$-one()]++;
    `checkd(r, 10);
    `checkd(q[2], 11);
    x = 8'h10;
    x[0+:wid(4)]++;
    `checkd(x, 8'h11);
    x = 8'h10;
    x[3-:wid(4)] -= 1;
    `checkd(x, 8'h1f);
    x = 8'h10;
    k = 4;
    x[k+:wid(4)]++;
    `checkd(x, 8'h20);
    x = 8'h10;
    x[wid(7):wid(4)]++;
    `checkd(x, 8'h20);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
