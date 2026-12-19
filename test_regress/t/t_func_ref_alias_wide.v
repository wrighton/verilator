// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A 'ref' argument is the variable it is bound to (IEEE 1800-2023 13.5.2), so
// two 'ref' arguments bound to the same variable are one variable. A blocking
// assignment evaluates its whole right-hand side before it writes its
// target (IEEE 1800-2023 10.4.1).

typedef struct {
  int k;
  logic [127:0] f;
} u_t;

typedef struct {
  int k;
  logic [31:0] j;
} k_t;

class C;
  logic [127:0] m;

  static task automatic rotate(ref logic [127:0] a, ref logic [127:0] b);
    a = {b[95:0], b[127:96]};
  endtask

  static task automatic rotate_mixed(ref logic [127:0] a, ref logic [127:0] b);
    a = {b[95:0], a[127:96]};
  endtask

  static function automatic void rotate65(ref logic [64:0] a, ref logic [64:0] b);
    a = {b[31:0], b[64:32]};
  endfunction

  static task automatic shift32(ref logic [127:0] a, ref logic [127:0] b);
    a = b << 32;
  endtask

  static task automatic shift_by(ref logic [94:0] a, ref logic [94:0] b, input int s);
    a = b << s;
  endtask

  static task automatic replicate(ref logic [127:0] a, ref logic [127:0] b);
    a = {2{b[95:32]}};
  endtask

  static task automatic sel_up(ref logic [127:0] a, ref logic [127:0] b);
    a[127:32] = b[95:0];
  endtask

  static task automatic sel_up200(ref logic [199:0] a, ref logic [199:0] b);
    a[190:8] = b[182:0];
  endtask

  static task automatic sel_narrow(ref logic [127:0] a, ref logic [127:0] b);
    a[71:8] = b[63:0];
  endtask

  static task automatic rotate_const(ref logic [127:0] a, const ref logic [127:0] b);
    a = {b[95:0], b[127:96]};
  endtask

  static task automatic rotate_elem(ref logic [127:0] a, ref logic [127:0] q[2]);
    a = {q[1][95:0], q[1][127:96]};
  endtask

  static task automatic rotate_into_elem(ref logic [127:0] q[2], ref logic [127:0] a);
    q[1] = {a[95:0], a[127:96]};
  endtask

  task automatic rotate_member(ref logic [127:0] r);
    m = {r[95:0], r[127:96]};
  endtask

  task automatic shift_member_const(const ref logic [127:0] r);
    m = r << 32;
  endtask

  static task automatic to_struct(ref u_t s, ref logic [127:0] r);
    s.f = {r[95:0], r[127:96]};
  endtask

  static task automatic from_struct(ref logic [127:0] r, ref u_t s);
    r = {s.f[95:0], s.k};
  endtask

  static task automatic from_other(ref logic [127:0] r, ref k_t s);
    r = {s.j, s.k, r[127:64]};
  endtask

  static task automatic to_handle(C h, ref logic [127:0] r);
    h.m = {r[95:0], r[127:96]};
  endtask

  static task automatic from_handle(C h, ref logic [127:0] r);
    r = {h.m[95:0], h.m[127:96]};
  endtask
endclass

interface ifc;
  logic s;
endinterface

class E;
  event v;
  event x;
  virtual ifc vi;

  static task automatic copy_event(E e, ref event r);
    e.v = r;
  endtask

  static task automatic copy_vif(E e, ref virtual ifc r);
    e.vi = r;
  endtask
endclass

module t;
  ifc i ();

  // Test: values other than packed ones
  initial begin
    E e;
    event ev;
    virtual ifc vi;
    e = new;
    E::copy_event(e, ev);
    if (e.v != ev) `stop;
    vi = i;
    E::copy_vif(e, vi);
    if (e.vi != vi) `stop;
    e.v <= e.x;
    #1;
    if (e.v != e.x) `stop;
  end

  initial begin
    C c;
    logic [127:0] x, x0, y;
    logic [64:0] v, v0;
    logic [94:0] w, w0;
    logic [199:0] z, z0;
    logic [127:0] q[2];
    logic [223:0] r;
    u_t u;
    k_t kk;
    c = new;
    repeat (20) begin
      for (int i = 0; i < 7; ++i) r[i*32+:32] = $urandom;
      x0 = r[127:0];
      v0 = r[192:128];
      w0 = r[222:128];
      z0 = r[199:0];

      // Test: concatenation, the target aliasing the source
      x = x0;
      C::rotate(x, x);
      `checkh(x, {x0[95:0], x0[127:96]});
      x = x0;
      C::rotate_mixed(x, x);
      `checkh(x, {x0[95:0], x0[127:96]});
      v = v0;
      C::rotate65(v, v);
      `checkh(v, {v0[31:0], v0[64:32]});

      // Test: shift left by a constant and by a variable amount
      x = x0;
      C::shift32(x, x);
      `checkh(x, {x0[95:0], 32'b0});
      w = w0;
      C::shift_by(w, w, 33);
      `checkh(w, {w0[61:0], 33'b0});

      // Test: replication
      x = x0;
      C::replicate(x, x);
      `checkh(x, {2{x0[95:32]}});

      // Test: part-select targets
      x = x0;
      C::sel_up(x, x);
      `checkh(x, {x0[95:0], x0[31:0]});
      z = z0;
      C::sel_up200(z, z);
      `checkh(z, {z0[199:191], z0[182:0], z0[7:0]});
      x = x0;
      C::sel_narrow(x, x);
      `checkh(x, {x0[127:72], x0[63:0], x0[7:0]});

      // Test: a 'const ref' source
      x = x0;
      C::rotate_const(x, x);
      `checkh(x, {x0[95:0], x0[127:96]});

      // Test: an element of an array bound to one argument, the array to the other
      q[0] = ~x0;
      q[1] = x0;
      C::rotate_elem(q[1], q);
      `checkh(q[1], {x0[95:0], x0[127:96]});
      `checkh(q[0], ~x0);
      q[0] = ~x0;
      q[1] = x0;
      C::rotate_into_elem(q, q[1]);
      `checkh(q[1], {x0[95:0], x0[127:96]});
      `checkh(q[0], ~x0);

      // Test: a class member bound to a 'ref' argument of its own method
      c.m = x0;
      c.rotate_member(c.m);
      `checkh(c.m, {x0[95:0], x0[127:96]});
      c.m = x0;
      c.shift_member_const(c.m);
      `checkh(c.m, {x0[95:0], 32'b0});

      // Test: a member of an unpacked structure bound to a 'ref' argument
      u.k = x0[31:0];
      u.f = x0;
      C::to_struct(u, u.f);
      `checkh(u.f, {x0[95:0], x0[127:96]});
      u.f = x0;
      C::from_struct(u.f, u);
      `checkh(u.f, {x0[95:0], x0[31:0]});
      `checkh(u.k, x0[31:0]);

      // Test: a structure that cannot hold the target
      kk.k = r[223:192];
      kk.j = r[191:160];
      x = x0;
      C::from_other(x, kk);
      `checkh(x, {r[191:160], r[223:192], x0[127:64]});

      // Test: a member reached through a handle, bound to a 'ref' argument
      c.m = x0;
      C::to_handle(c, c.m);
      `checkh(c.m, {x0[95:0], x0[127:96]});
      c.m = x0;
      C::from_handle(c, c.m);
      `checkh(c.m, {x0[95:0], x0[127:96]});

      // Test: different variables
      x = x0;
      y = ~x0;
      C::rotate(x, y);
      `checkh(x, {y[95:0], y[127:96]});
      `checkh(y, ~x0);
      x = x0;
      C::shift32(y, x);
      `checkh(y, {x0[95:0], 32'b0});
      `checkh(x, x0);
    end
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
