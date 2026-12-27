// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An output argument with a default is written to the default, an lvalue, when the call omits
// it (IEEE 1800-2023 13.5.3); the output starts at its type's default value on entry of an
// automatic subroutine, and keeps its value between calls of a static one (13.3.2)

// A reference argument with a default that is not a variable, and one inheriting its direction,
// connected to variables
class RefDefault;
  int seen_size;
  int seen_step;
  task t_ref(ref int items[] = {}, int step = 3);
    seen_size = items.size();
    seen_step = step;
  endtask
endclass

class RandHolder;
  rand int r;
endclass

// A const handle or index is read, not written
class ConstHolder;
  int m;
endclass

module t;
  int x;

  int seen;
  int a;
  task automatic t_auto(output int o = a);
    seen = o;
    o = x + 1;
  endtask

  int s;
  task static t_static(output int o = s);
    seen = o;
    o = o + x;
  endtask

  int f;
  function automatic int t_func(input int d, output int o = f);
    o = d * 2;
    return d;
  endfunction

  int p;
  task automatic t_place(output int o = p, input int d = 3);
    o = d;
  endtask

  int q[$];
  int aa[int];
  task automatic t_elem(output int o = q[1], output int o2 = aa[5]);
    o = x + 7;
    o2 = x + 8;
  endtask

  real rq[$];
  real rv;
  int iq[$];
  // verilator lint_off REALCVT
  task automatic t_real(output real o = iq[0], output int o2 = rv, inout real o3 = iq[1]);
    // verilator lint_on REALCVT
    o = -2.5 - x;
    o2 = x;
    o3 = o3 + 0.5;
  endtask

  int r;
  task automatic t_ref(ref int v = r);
    v = v + x;
  endtask

  typedef struct packed {
    bit [6:0] hi;
    bit lo;
  } packed_t;
  packed_t pk;
  task automatic t_member(output bit [6:0] o = pk.hi, inout bit io = pk.lo);
    o = 7'(x * 5);
    io = !io;
  endtask
  packed_t pk_arr[3:1];
  packed_t pk_q[$];
  task automatic t_elem_member(output bit [6:0] o = pk_q[0].hi, inout bit io = pk_arr[2].lo);
    o = 7'(x * 5);
    io = !io;
  endtask
  // verilator lint_off WIDTHTRUNC
  task automatic t_elem_member_narrow(output bit [3:0] o = pk_arr[1].hi);
    // verilator lint_on WIDTHTRUNC
    o = 4'(x);
  endtask
  class PackedHolder;
    packed_t pk;
  endclass
  PackedHolder holder = new;
  task automatic t_obj_member(inout bit [6:0] io = holder.pk.hi);
    io = io + 7'(x);
  endtask
  bit [7:0] low;
  // verilator lint_off SELRANGE
  task automatic t_range_low(output bit [3:0] o = low[1:-2]);
    // verilator lint_on SELRANGE
    o = 4'(x);
  endtask
  int prev;
  task static t_static_read(output int o = prev);
    o = o + x;
  endtask

  int exported;
  export "DPI-C" task t_export;
  task automatic t_export(output int o = exported);
    o = x + 4;
  endtask

  class Cls;
    int m;
    task t_method(output int o = m);
      o = x + 3;
    endtask
  endclass

  bit [11:0] out_wide;
  // verilator lint_off WIDTHTRUNC
  task automatic t_out_wide(output bit signed [3:0] o = out_wide);
    // verilator lint_on WIDTHTRUNC
    o = -4'sd3;
  endtask
  bit [11:0] io_wide;
  // verilator lint_off WIDTHTRUNC
  task automatic t_io_wide(inout bit [3:0] io = io_wide);
    // verilator lint_on WIDTHTRUNC
    io = io + 4'(x);
  endtask
  int pat_a;
  int pat_b;
  task automatic t_inout_pattern(inout int io[2] = '{pat_a, pat_b});
    io[0] = io[0] + x;
    io[1] = io[1] - x;
  endtask

  const ConstHolder const_h = new;
  task automatic t_const_handle(output int o = const_h.m);
    o = 17;
  endtask
  const int const_k = 1;
  int const_arr[3];
  task automatic t_const_index(output int o = const_arr[1], inout int io = const_arr[const_k+1]);
    o = 18;
    io = io + 1;
  endtask

  // A call omitting an output in the object randomized, not in its constraints
  int rand_seen;
  RandHolder rand_objs[2];
  function automatic RandHolder get_rand(output int o = rand_seen);
    o = 1;
    return rand_objs[1];
  endfunction
  function automatic int rand_idx(output int o = rand_seen);
    o = 2;
    return 0;
  endfunction

  bit [7:0] oor_v;
  // verilator lint_off SELRANGE
  // verilator lint_off WIDTHTRUNC
  task automatic t_inout_oor(inout bit [1:0] io = oor_v[9:6]);
    io = 2'b01;
  endtask
  // verilator lint_on WIDTHTRUNC
  // verilator lint_on SELRANGE

  initial begin
    automatic Cls c = new;
    for (x = 3; x < 300; x = x * 3 + 1) begin
      begin
        int given;
        a = -1;
        given = -1;
        t_auto();
        `checkd(a, x + 1);
        `checkd(seen, 0);
        a = -1;
        t_auto(given);
        `checkd(given, x + 1);
        `checkd(seen, 0);
        `checkd(a, -1);
      end
      begin
        automatic int prev = s;
        t_static();
        `checkd(seen, prev);
        `checkd(s, prev + x);
      end
      begin
        f = -1;
        `checkd(t_func(x), x);
        `checkd(f, x * 2);
      end
      begin
        p = -1;
        t_place(, x);
        `checkd(p, x);
        t_place();
        `checkd(p, 3);
      end
      begin
        q = '{0, 0, 0};
        aa.delete();
        t_elem();
        `checkd(q[1], x + 7);
        `checkd(aa[5], x + 8);
        `checkd(q.size(), 3);
      end
      begin
        // Converted as by an assignment (6.12.1)
        iq = '{0, x};
        rv = 0.5;
        t_real();
        `checkd(iq[0], -3 - x);
        `checkd($rtoi(rv), x);
        `checkd(iq[1], x + 1);
      end
      begin
        r = 5;
        t_ref();
        `checkd(r, 5 + x);
      end
      begin
        out_wide = 12'h123;
        t_export();
        `checkd(exported, x + 4);
        t_out_wide();
        `checkh(out_wide, 12'hffd);
        io_wide = 12'h8f3;
        t_io_wide();
        `checkh(io_wide, {8'h0, 4'(4'h3 + 4'(x))});
      end
      begin
        pat_a = 5;
        pat_b = 7;
        t_inout_pattern();
        `checkd(pat_a, 5 + x);
        `checkd(pat_b, 7 - x);
      end
      begin
        automatic RefDefault rd = new;
        int items[];
        automatic int step = x + 2;
        items = new[x];
        rd.t_ref(items, step);
        `checkd(rd.seen_size, x);
        `checkd(rd.seen_step, x + 2);
      end
      begin
        c.m = -1;
        c.t_method();
        `checkd(c.m, x + 3);
      end
      begin
        // Only the members are written
        pk = {7'h0, 1'b1};
        t_member();
        `checkh(pk, {7'(x * 5), 1'b0});
      end
      begin
        // Only the members of the elements are written
        pk_arr[2] = {7'h55, 1'b1};
        pk_q = '{{7'h2a, 1'b1}};
        t_elem_member();
        `checkh(pk_q[0], {7'(x * 5), 1'b1});
        `checkh(pk_arr[2], {7'h55, 1'b0});
        pk_arr[1] = {7'h7f, 1'b1};
        t_elem_member_narrow();
        `checkh(pk_arr[1], {3'h0, 4'(x), 1'b1});
        holder.pk = {7'h11, 1'b1};
        t_obj_member();
        `checkh(holder.pk, {7'(7'h11 + 7'(x)), 1'b1});
      end
      begin
        // Bits 1:0 are the upper two of the output
        low = 8'h0;
        t_range_low();
        `checkh(low, {6'h0, 2'(x >> 2)});
      end
      begin
        // A static output keeps its value of the previous call
        automatic int was = prev;
        t_static_read();
        t_static_read();
        `checkd(prev, was + 2 * x);
      end
    end
    t_const_handle();
    `checkd(const_h.m, 17);
    const_arr = '{0, 0, 5};
    t_const_index();
    `checkd(const_arr[1], 18);
    `checkd(const_arr[2], 6);
    rand_objs[0] = new;
    rand_objs[1] = new;
    void'(get_rand().randomize());
    `checkd(rand_seen, 1);
    void'(rand_objs[rand_idx()].randomize());
    `checkd(rand_seen, 2);
    // An inout default partly out of range and narrowed to the argument is not copied out
    oor_v = 8'hff;
    t_inout_oor();
    `checkh(oor_v, 8'hff);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
