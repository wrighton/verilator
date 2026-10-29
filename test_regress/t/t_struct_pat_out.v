// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  int x;
  int y;
} xy_t;

module sub (
    input int base,
    output xy_t o
);
  assign o = '{x: base + 1, y: base + 2};
endmodule

module t;
  typedef struct {
    xy_t in;
    int z;
  } nest_t;
  typedef struct {
    int a[2];
    logic [7:0] b;
  } arrm_t;
  typedef xy_t xyarr_t[2];

  int base;

  // Test: an output port connected to an unpacked struct assignment pattern writes its members
  int px, py;
  sub u (
      .base(base),
      .o('{x: px, y: py})
  );

  typedef int pair_t[2];
  task automatic set_pair(input int v, output pair_t q);
    q[0] = v;
    q[1] = v + 1;
  endtask
  task automatic set_xy(input int v, output xy_t q);
    q.x = v;
    q.y = v + 1;
  endtask
  task automatic inc_xy(inout xy_t q);
    q.x++;
    q.y += 2;
  endtask
  task automatic set_nest(input int v, output nest_t q);
    q.in.x = v;
    q.in.y = v + 1;
    q.z = v + 2;
  endtask
  task automatic set_arrm(input int v, output arrm_t q);
    q.a[0] = v;
    q.a[1] = v + 1;
    q.b = 8'(v + 2);
  endtask
  task automatic set_xyarr(input int v, output xyarr_t q);
    q[0] = '{v, v + 1};
    q[1] = '{v + 2, v + 3};
  endtask
  int mk_calls = 0;
  function automatic xy_t mk_xy(input int v);
    ++mk_calls;
    return '{v, v + 1};
  endfunction
  function automatic int f_xy(input int v, output xy_t q);
    q = '{v, v + 1};
    return v + 2;
  endfunction

  initial begin
    // Test: an output or inout argument connected to an unpacked struct assignment pattern
    // writes the variables of its members
    int x, y, z, a0, a1, b0, b1, c0, c1, r;
    int arr[4];
    logic [15:0] v;
    xy_t s;
    for (int i = 3; i < 40; i += 9) begin
      set_xy(i, '{x: x, y: y});
      `checkd(x, i);
      `checkd(y, i + 1);
      set_xy(i, '{x, y});
      `checkd(x, i);
      `checkd(y, i + 1);
      set_xy(i, '{y: x, x: y});
      `checkd(y, i);
      `checkd(x, i + 1);
      x = i;
      y = i * 2;
      inc_xy('{x, y});
      `checkd(x, i + 1);
      `checkd(y, i * 2 + 2);
      set_nest(i, '{in: '{x, y}, z: z});
      `checkd(x, i);
      `checkd(y, i + 1);
      `checkd(z, i + 2);
      set_arrm(i, '{a: '{a0, a1}, b: v[11:4]});
      `checkd(a0, i);
      `checkd(a1, i + 1);
      `checkd(v[11:4], 8'(i + 2));
      set_xyarr(i, '{'{b0, b1}, '{c0, c1}});
      `checkd(b0, i);
      `checkd(b1, i + 1);
      `checkd(c0, i + 2);
      `checkd(c1, i + 3);
      set_pair(i, '{a0, a1});
      `checkd(a0, i);
      `checkd(a1, i + 1);
      set_pair(i, '{1: a0, 0: a1});
      `checkd(a0, i + 1);
      `checkd(a1, i);
      set_xy(i, '{arr[1], s.y});
      `checkd(arr[1], i);
      `checkd(s.y, i + 1);
      r = f_xy(i, '{x, y});
      `checkd(x, i);
      `checkd(y, i + 1);
      `checkd(r, i + 2);
      base = i;
      #1;
      `checkd(px, i + 1);
      `checkd(py, i + 2);
    end
    begin
      // Test: an impure source of a struct pattern target is read once
      xy_t sq[$];
      int calls;
      sq.push_back('{1, 2});
      sq.push_back('{3, 4});
      sq.push_back('{5, 6});
      xy_t'{x, y} = sq.pop_front();
      `checkd(x, 1);
      `checkd(y, 2);
      `checkd(sq.size(), 2);
      xy_t'{y: x, x: y} = sq.pop_back();
      `checkd(x, 6);
      `checkd(y, 5);
      `checkd(sq.size(), 1);
      calls = mk_calls;
      xy_t'{x, y} = mk_xy(7);
      `checkd(x, 7);
      `checkd(y, 8);
      `checkd(mk_calls, calls + 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
