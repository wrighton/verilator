// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Tasks with a ref argument that is an element of a queue or dynamic array, writing a variable
// outside of themselves, that are not inlined, as the array may change shape during the call

import "DPI-C" function int dpi_get();

package pkg;
  int pacc;
  task automatic padd(const ref int v);
    pacc += v;
  endtask
endpackage

class Holder;
  int cq[$];
  // Reached through the object's own handle
  task addOwn();
    pkg::padd(cq[0]);
  endtask
  task nop();
  endtask
  static task snop();
  endtask
endclass

interface elem_if;
  int q[$];
  int d[];
  int n;
  task touch();
  endtask
endinterface

module t;
  int q[$];
  int d[];
  int acc;
  Holder holder = new;
  elem_if eif ();

  // Changes the shape of the array
  task automatic grow(const ref int v);
    q.push_front(1);
    acc += v;
  endtask
  // Through a task it calls
  task automatic clear();
    q.delete();
  endtask
  task automatic clearAndAdd(const ref int v);
    clear();
    acc += v;
  endtask
  // Hierarchically
  task automatic hierClear(const ref int v);
    t.q.delete();
    acc += v;
  endtask
  // Through another argument of the call
  task automatic both(const ref int v, ref int whole[$]);
    acc += v;
  endtask
  task automatic outArg(const ref int v, output int whole[$]);
    acc += v;
  endtask
  // Through another argument of the call that is a reference to it
  task automatic pushAndAdd(const ref int v, ref int target[$]);
    target.push_front(1);
    acc += v;
  endtask
  task automatic forwardRef(ref int target[$]);
    pushAndAdd(q[0], target);
  endtask
  task automatic popAndAdd(const ref int v, ref int target[$]);
    target.pop_front();
    acc += v;
  endtask
  task automatic forwardInner(ref int target[$]);
    popAndAdd(q[0], target);
  endtask
  task automatic forwardOuter(ref int target[$]);
    forwardInner(target);
  endtask
  task automatic renewAndAdd(const ref int v, ref int target[]);
    target = new[1];
    acc += v;
  endtask
  task automatic forwardDyn(ref int target[]);
    renewAndAdd(d[0], target);
  endtask
  // Through another argument of the call that is not known to be elsewhere
  task automatic outHandle(const ref int v, output int whole[$]);
    acc += v;
  endtask
  // Suspends, so other processes may change it
  task automatic waits(const ref int v);
    #1;
    acc += v;
  endtask
  // Calls what may change anything
  task automatic callsDpi(const ref int v);
    acc += v + dpi_get();
  endtask
  task automatic getDpi();
    acc += dpi_get();
  endtask
  task automatic callsDpiIndirect(const ref int v);
    getDpi();
    acc += v;
  endtask
  task automatic callsMethod(const ref int v);
    holder.nop();
    acc += v;
  endtask
  task automatic callsVif(const ref int v, input virtual elem_if vh);
    vh.touch();
    acc += v;
  endtask
  task automatic callsStatic(const ref int v);
    Holder::snop();
    acc += v;
  endtask
`ifdef VERILATOR
  task automatic callsCStmt(const ref int v);
    $c(";");
    acc += v;
  endtask
  task automatic callsCExpr(const ref int v);
    acc += v + $c("0");
  endtask
`endif
  // Calls itself
  function automatic int fact(int n);
    return n > 1 ? n * fact(n - 1) : 1;
  endfunction
  task automatic callsRecursive(const ref int v);
    acc += v + fact(3);
  endtask
  // Accesses a member through a class handle, or a variable of an interface
  task automatic viaHandle(const ref int v);
    holder.cq.delete();
    acc += v;
  endtask
  task automatic viaIface(const ref int v);
    acc += v + eif.n;
  endtask
  // Reached through a class handle
  task automatic member(const ref int v);
    acc += v;
  endtask
  // Writable
  task automatic writable(ref int v);
    acc += v;
  endtask
  task automatic writableDyn(ref int v);
    acc += v;
  endtask
  // Of an array passed by reference, which other names may change
  task automatic viaRef(const ref int v);
    acc += v;
  endtask
  task automatic passRef(ref int whole[$]);
    viaRef(whole[0]);
  endtask
  task automatic viaConstRef(const ref int v);
    acc += v;
  endtask
  task automatic passConstRef(const ref int whole[$]);
    viaConstRef(whole[0]);
  endtask
  // Of an array of an interface, which a virtual interface may change
  task automatic vifDelete(const ref int v, input virtual elem_if vh);
    vh.q.delete();
    acc += v;
  endtask
  task automatic vifRenew(const ref int v, input virtual elem_if vh);
    vh.d = new[4];
    acc += v;
  endtask

  initial begin
    d = new[1];
    q = '{1, 2, 3};
    holder.cq = '{4};
    grow(q[0]);
    clearAndAdd(q[0]);
    hierClear(q[0]);
    both(q[0], q);
    outArg(q[0], q);
    outHandle(q[0], holder.cq);
    forwardRef(q);
    forwardOuter(q);
    forwardDyn(d);
    waits(q[0]);
    callsDpi(q[0]);
    callsDpiIndirect(q[0]);
    callsMethod(q[0]);
    callsStatic(q[0]);
    callsVif(q[0], eif);
`ifdef VERILATOR
    callsCStmt(q[0]);
    callsCExpr(q[0]);
`endif
    callsRecursive(q[0]);
    viaHandle(q[0]);
    viaIface(q[0]);
    member(holder.cq[0]);
    holder.addOwn();
    writable(q[0]);
    writableDyn(d[0]);
    passRef(q);
    passConstRef(q);
    eif.q = '{5};
    eif.d = new[1];
    vifDelete(eif.q[0], eif);
    vifRenew(eif.d[0], eif);
  end

  // Changes the shape of the array of another element
  task automatic renewSecond(const ref int v, const ref int w);
    d = new[1];
    acc += v + w;
  endtask
  // Writes many arrays
  int r0[$], r1[$], r2[$], r3[$], r4[$], r5[$], r6[$], r7[$], r8[$];
  function automatic int peek(const ref int v);
    return v;
  endfunction
  task automatic clearAll();
    r0.delete();
    r1.delete();
    r2.delete();
    r3.delete();
    r4.delete();
    r5.delete();
    r6.delete();
    r7.delete();
    r8.delete();
  endtask
  task automatic writesMany(const ref int v);
    clearAll();
    acc += v;
  endtask
  initial begin
    int sum;
    r0 = '{0};
    r1 = '{1};
    r2 = '{2};
    r3 = '{3};
    r4 = '{4};
    r5 = '{5};
    r6 = '{6};
    r7 = '{7};
    r8 = '{8};
    sum = peek(r0[0]) + peek(r1[0]) + peek(r2[0]) + peek(r3[0]) + peek(r4[0]) + peek(r5[0]) +
        peek(r6[0]) + peek(r7[0]) + peek(r8[0]);
    writesMany(q[0]);
    d = new[3];
    renewSecond(q[0], d[2]);
    acc += sum;
  end

  // Through another argument of the call, as a member or element of the same variable
  typedef struct {int q[$];} holder_t;
  holder_t s;
  int dd[][$];
  task automatic bothInner(const ref int v, ref int whole[$]);
    acc += v;
  endtask
  task automatic bothOuter(const ref int v, ref int whole[$]);
    acc += v;
  endtask
  initial begin
    s.q = '{1};
    dd = new[1];
    dd[0] = '{1};
    bothInner(s.q[0], s.q);
    bothOuter(dd[0][0], dd[0]);
  end
endmodule
