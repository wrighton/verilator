// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

// Functions with ref arguments that also access variables outside of themselves
// (so must be inlined), called with an element or member select as the argument

interface elem_if;
  int q[$];
  int d[];
endinterface

package ref_pkg;
  int count;
  // A ref argument, and a write of a variable of the package
  function automatic int inc(ref int x);
    x = x + 1;
    count++;
    return x;
  endfunction
endpackage

interface ifc;
  int v;
endinterface

class Obj;
  int x;
endclass

module t;
  // Writing a variable of a package too
  ifc ifc0 ();
  virtual ifc vi;
  int arr_p[4];
  int ret;
  initial begin
    vi = ifc0;
    arr_p = '{10, 20, 30, 40};
    // An element of an array
    ret = ref_pkg::inc(arr_p[2]);
    `checkd(ret, 31);
    `checkd(arr_p[2], 31);
    `checkd(ref_pkg::count, 1);
    for (int k = 0; k < 4; ++k) void'(ref_pkg::inc(arr_p[k]));
    `checkd(arr_p[0], 11);
    `checkd(arr_p[1], 21);
    `checkd(arr_p[2], 32);
    `checkd(arr_p[3], 41);
    `checkd(ref_pkg::count, 5);
    // An automatic local variable, from a fork
    fork
      begin
        automatic int n = 7;
        ret = ref_pkg::inc(n);
        `checkd(n, 8);
      end
    join
    `checkd(ret, 8);
    `checkd(ref_pkg::count, 6);
    // A member of a virtual interface
    vi.v = 50;
    ret = ref_pkg::inc(vi.v);
    `checkd(ret, 51);
    `checkd(ifc0.v, 51);
    `checkd(ref_pkg::count, 7);
  end

  // The location is bound at the call, even if its index then changes
  int arr[4];
  int idx;
  function automatic void bumpIdx(ref int v);
    idx++;
    v = idx * 10;
  endfunction
  initial begin
    idx = 1;
    bumpIdx(arr[idx]);
    `checkd(arr[1], 20);
    `checkd(arr[2], 0);
  end

  // The location is bound at the call, even if its class handle then changes
  Obj obj;
  Obj objs[2];
  function automatic void swapObj(ref int v);
    obj = objs[1];
    v = 7;
  endfunction
  initial begin
    objs[0] = new;
    objs[1] = new;
    obj = objs[0];
    swapObj(obj.x);
    `checkd(objs[0].x, 7);
    `checkd(objs[1].x, 0);
  end

  // Nested selects, non-zero based range
  typedef struct {int f;} elem_t;
  typedef struct {elem_t e[3:1];} agg_t;
  agg_t agg[2];
  int count;
  function automatic void incr(ref int v, const ref int by);
    count++;
    v += by + count;
  endfunction
  int step[2];
  initial begin
    step[1] = 20;
    for (int i = 0; i < 2; ++i) begin
      for (int j = 1; j <= 3; ++j) begin
        incr(agg[i].e[j].f, step[1]);
      end
    end
    `checkd(agg[0].e[1].f, 21);
    `checkd(agg[0].e[3].f, 23);
    `checkd(agg[1].e[2].f, 25);
    `checkd(count, 6);
  end

  // Class handles that are queue and associative array elements
  Obj objq[$];
  Obj objm[string];
  initial begin
    automatic Obj o = new;
    #2;
    objq.push_back(o);
    o = new;
    objm["k"] = o;
    incr(objq[0].x, step[1]);
    incr(objm["k"].x, step[1]);
    `checkd(objq[0].x, 27);
    `checkd(objm["k"].x, 28);
  end

  // Function with a return value
  int vals[3];
  int nCalls;
  function automatic int countSet(ref int v);
    nCalls++;
    v = nCalls * 3;
    return nCalls;
  endfunction
  initial begin
    for (int i = 0; i < 3; ++i) begin
      automatic int r = countSet(vals[i]);
      `checkd(r, i + 1);
    end
    `checkd(vals[0], 3);
    `checkd(vals[2], 9);
  end

  // Task (not inlined) waiting on a ref argument, from concurrent processes
  int chg[3];
  int hits[3];
  task automatic waitChg(ref int v, output int seen);
    @(v);
    seen = v;
  endtask
  initial begin
    for (int i = 0; i < 3; ++i) begin
      fork
        automatic int k = i;
        automatic int s;
        begin
          waitChg(chg[k], s);
          hits[k] = s;
        end
      join_none
    end
    #1;
    chg[0] = 5;
    chg[1] = 6;
    chg[2] = 7;
    #1;
    `checkd(hits[0], 5);
    `checkd(hits[1], 6);
    `checkd(hits[2], 7);
  end

  // Task with a const ref argument that is an element of a queue or dynamic array, or a member
  // of one, writing a variable outside of itself
  int q[$];
  int dyn[];
  elem_t sq[$];
  int qfa[$][3];
  int acc;
  int dynIdx;
  task automatic addConstRef(const ref int v);
    acc += v * 10;
  endtask
  // Reading the array, with an element of it as an input, or another variable as a writable
  // argument
  task automatic addWithSize(const ref int v);
    acc += v + q.size();
  endtask
  task automatic addWithInput(const ref int v, input int w);
    acc += v + w;
  endtask
  task automatic addWithOutput(const ref int v, output int o);
    acc += v;
    o = 1;
  endtask
  // The element is bound at the call, even if its index then changes
  task automatic readAfterIdx(const ref int v);
    dynIdx++;
    acc = v;
  endtask
  initial begin
    int other[2];
    elem_t otherS;
    q = '{5, 6};
    dyn = new[2];
    dyn[1] = 7;
    sq.push_back('{f: 8});
    qfa.push_back('{1, 2, 3});
    addConstRef(q[0]);
    addConstRef(q[1]);
    addConstRef(dyn[1]);
    addConstRef(sq[0].f);
    addConstRef(qfa[0][2]);
    `checkd(acc, 290);
    // Counted from the end, which does not append
    acc = 0;
    addConstRef(q[$]);
    addConstRef(q[$-1]);
    `checkd(acc, 110);
    `checkd(q.size(), 2);
    acc = 0;
    addWithSize(q[0]);
    addWithInput(q[0], q[1]);
    addWithOutput(q[1], other[1]);
    addWithOutput(q[0], otherS.f);
    `checkd(acc, 29);
    `checkd(other[1], 1);
    `checkd(otherS.f, 1);
    dyn[0] = 3;
    dynIdx = 0;
    readAfterIdx(dyn[dynIdx]);
    `checkd(acc, 3);
  end

  // Elements of two arrays
  int acc2;
  task automatic addTwo(const ref int v, const ref int w);
    acc2 += v + w;
  endtask
  // Writing other arrays with elements passed to const ref arguments
  int w0[$], w1[$], w2[$], w3[$], w4[$], w5[$], w6[$], w7[$];
  function automatic int look(const ref int v);
    return v;
  endfunction
  task automatic writesEight(const ref int v);
    w0.delete();
    w1.delete();
    w2.delete();
    w3.delete();
    w4.delete();
    w5.delete();
    w6.delete();
    w7.delete();
    acc2 += v;
  endtask
  initial begin
    int pq[$];
    int pd[];
    pq = '{3};
    pd = new[2];
    pd[1] = 4;
    addTwo(pq[0], pd[1]);
    `checkd(acc2, 7);
    w0 = '{1};
    w1 = '{1};
    w2 = '{1};
    w3 = '{1};
    w4 = '{1};
    w5 = '{1};
    w6 = '{1};
    w7 = '{1};
    acc2 = look(w0[0]) + look(w1[0]) + look(w2[0]) + look(w3[0]) + look(w4[0]) + look(w5[0]) +
        look(w6[0]) + look(w7[0]);
    writesEight(pq[0]);
    `checkd(acc2, 11);
    `checkd(w7.size(), 0);
  end

  // An element of an array passed by reference, which the call changes through that reference
  typedef int queue_t[$];
  queue_t fwdQ;
  int fwdD[];
  function automatic int pushThenRead(const ref int x, ref queue_t target);
    target.push_front(99);
    return x;
  endfunction
  function automatic int forwardQ(ref queue_t target);
    return pushThenRead(fwdQ[0], target);
  endfunction
  function automatic int renewThenReadD(const ref int x, ref int target[]);
    target = new[1];
    return x;
  endfunction
  function automatic int forwardD(ref int target[]);
    return renewThenReadD(fwdD[1], target);
  endfunction
  function automatic int replaceThenReadQ(const ref int x, ref queue_t target);
    target.delete();
    target.push_back(42);
    return x;
  endfunction
  function automatic int forwardInner(ref queue_t target);
    return replaceThenReadQ(fwdQ[0], target);
  endfunction
  function automatic int forwardOuter(ref queue_t target);
    return forwardInner(target);
  endfunction
  initial begin
    fwdQ = '{10, 20};
    `checkd(forwardQ(fwdQ), 10);
    fwdD = '{10, 20};
    `checkd(forwardD(fwdD), 20);
    fwdQ = '{5, 6};
    `checkd(forwardOuter(fwdQ), 5);
  end

  // An element out of range passed to a ref argument is bound once
  int putD[];
  function automatic int put(ref int x);
    x = 43;
    return x;
  endfunction
  initial begin
    putD = '{7};
    `checkd(put(putD[8]), 43);
  end

  // An element of an array of an interface, which a virtual interface changes during the call
  elem_if eif ();
  function automatic int replaceThenRead(const ref int v, input virtual elem_if vh);
    vh.q.delete();
    vh.q.push_back(42);
    return v;
  endfunction
  function automatic int renewThenRead(const ref int v, input virtual elem_if vh);
    vh.d = new[1];
    return v;
  endfunction
  function automatic void renewThenWrite(ref int v, input virtual elem_if vh);
    vh.d = new[3];
    v = 7;
  endfunction
  initial begin
    eif.q = '{5, 6};
    `checkd(replaceThenRead(eif.q[0], eif), 5);
    eif.d = new[3];
    eif.d[2] = 9;
    `checkd(renewThenRead(eif.d[2], eif), 9);
    renewThenWrite(eif.d[1], eif);
    `checkd(eif.d[1], 0);
  end

  initial begin
    #30;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
