// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

int unit_v;

package pkg;
  int pv;
endpackage

interface ifc;
  int sig;
  modport mp(output sig);
endinterface

module sub;
  int hv;
endmodule

class Cls;
  int m_v;
  static int sv;
  function automatic int f_inout(inout int io);
    io++;
    return io;
  endfunction
endclass

module t;
  typedef int arr2_t[2];
  typedef struct packed {
    logic [3:0] pa;
    logic [3:0] pb;
  } ps_t;

  ifc i ();
  sub u ();
  virtual ifc vi;
  struct {
    int f;
    int g[2];
  } us;

  task automatic t_out(output int o);
    o = 1;
  endtask
  task automatic t_ref(ref int r);
    r = 4;
  endtask
  task automatic t_mp(virtual ifc.mp m);
    t_out(m.sig);
  endtask
  task automatic t_out16(output logic [15:0] o);
    o = 16'h1;
  endtask
  task automatic t_inout8(inout logic [7:0] io);
    io++;
  endtask
  task automatic t_ps(output ps_t o);
    o = 8'hca;
  endtask
  task automatic t_arr_io(inout arr2_t io);
    io[0]++;
  endtask
  task automatic t_arr(output arr2_t o);
    o = '{2, 3};
  endtask
  function automatic int f_inout(inout int io);
    io++;
    return io;
  endfunction
  function automatic int f_val();
    return 1;
  endfunction

  int a, b, r;
  int arr[4];
  int q[$];
  int aa[string];
  logic [31:0] vec;
  logic [15:0] lo, hi;
  struct packed {logic [15:0] x, y;} s;
  Cls c;

  initial begin
    // Legal: valid on the left-hand side of a procedural assignment
    t_out(a);
    t_out(arr[1]);
    t_out(q[0]);
    t_out(aa["k"]);
    t_out(vec[a+:32]);
    t_out({lo, hi});
    t_out({>>{lo, hi}});
    t_out(s);
    c = new;
    t_out(c.m_v);
    t_arr('{a, b});
    t_arr('{0: b, 1: a});
    t_arr('{arr[1], q[0]});
    t_arr_io('{a, arr[2]});
    t_ps('{pa: lo[3:0], pb: hi[3:0]});
    t_ref(a);
    r = f_inout(arr[a]);
    r = c.f_inout(arr[a]);
    r = c.f_inout(q[1]);
    r = c.f_inout(vec[31:0]);
    foreach (arr[i]) r = c.f_inout(arr[i]);
    t_out16(s.x);
    t_out(us.f);
    t_out(us.g[1]);
    t_out(unit_v);
    t_out($unit::unit_v);
    t_out(pkg::pv);
    t_out(u.hv);
    t_out(t.a);
    t_out(i.sig);
    vi = i;
    t_out(vi.sig);
    t_mp(i);
    t_out(Cls::sv);
    t_out(c.sv);
    t_out16({lo[3:0], hi[7:0], lo[7:4]});
    // Illegal (IEEE 1800-2023 13.5)
    t_out(a + b);
    r = f_inout(a | b);
    t_out(f_val());
    t_out((a == 1) ? b : r);
    t_out({lo, hi + 16'd1});
    t_out({lo - 16'd1, hi});
    t_out({2{lo}});
    t_out({lo, 16'd0});
    t_inout8({lo[3:0], 4'h3});
    t_inout8({lo[3:0], {2{2'b01}}});
    // verilator lint_off WIDTH
    t_inout8({lo[3:0], 3'h3});
    t_inout8({lo[3:0], 5'h3});
    t_arr('{a, 7});
    t_arr('{a, b + 1});
    t_arr('{0: f_val(), 1: b});
    t_arr_io('{a, 3});
    t_arr('{default: 0});
    t_ps('{pa: lo[3:0], pb: 4'h3});
    // verilator lint_on WIDTH
    r = c.f_inout(a - b);
  end
endmodule
