// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2019 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef class Base;
  typedef Base bq_t[$];
  typedef Base bd_t[];

  class Cls;
    int que[$];

    task push_data(int val);
      que.push_back(val);
    endtask

    function logic ok;
      return '1;
    endfunction
  endclass

  interface class Ifc;
  endclass
  class Base;
  endclass
  class Impl extends Base implements Ifc;
  endclass

  initial begin
    // Elements of the queue's class by an upcast, or null, or an array of them
    Ifc iq[$];
    Impl impl;
    Impl implq[$];
    impl = new;
    implq.push_back(impl);
    iq = {iq, impl, null, implq};
    if (iq.size() != 3) $stop;
    if (iq[0] != impl) $stop;
    if (iq[1] != null) $stop;
    if (iq[2] != impl) $stop;
  end

  initial begin
    // Arrays of elements assignable to an element type that is itself an array
    Base bqq[$][$];
    Impl implq[$];
    Impl impl;
    int qq[$][$];
    int fa[2];
    impl = new;
    implq.push_back(impl);
    bqq = {bqq, implq};
    if (bqq.size() != 1) $stop;
    if (bqq[0].size() != 1) $stop;
    if (bqq[0][0] != impl) $stop;
    fa = '{1, 2};
    qq = {qq, fa};
    if (qq.size() != 1) $stop;
    if (qq[0].size() != 2) $stop;
    if (qq[0][1] != 2) $stop;
  end

  function automatic bq_t handles(Base b);
    return {b, b};
  endfunction

  initial begin
    // An array of handles is one element of a queue of such arrays
    bq_t bqq[$];
    bq_t bqd[];
    bq_t bqb[$:3];
    bd_t bdq[$];
    Base bq[$];
    Base bd[];
    Impl implq[$];
    Base b;
    Impl impl;
    b = new;
    bq = {b, null};
    bqq = {bq};
    if (bqq.size() != 1 || bqq[0].size() != 2) $stop;
    if (bqq[0][0] != b || bqq[0][1] != null) $stop;
    bqq = '{bq};
    if (bqq.size() != 1 || bqq[0].size() != 2) $stop;
    bqd = {bq};
    if (bqd.size() != 1 || bqd[0].size() != 2) $stop;
    if (bqd[0][0] != b || bqd[0][1] != null) $stop;
    bqb = {bq};
    if (bqb.size() != 1 || bqb[0].size() != 2) $stop;
    if (bqb[0][0] != b || bqb[0][1] != null) $stop;
    bd = new[2];
    bd[0] = b;
    bdq = {bd};
    if (bdq.size() != 1 || bdq[0].size() != 2) $stop;
    if (bdq[0][0] != b || bdq[0][1] != null) $stop;
    bqq = {handles(b)};
    if (bqq.size() != 1 || bqq[0].size() != 2) $stop;
    bqq = {bq.find(h) with (h == h)};
    if (bqq.size() != 1 || bqq[0].size() != 2) $stop;
    // A queue of handles of a derived class still converts to one of its base class
    impl = new;
    implq.push_back(impl);
    bq = {implq};
    if (bq.size() != 1 || bq[0] != impl) $stop;
  end

  initial begin
    Cls c2[1:0];
    Cls cq[$];

    c2[0] = new();

    c2[0].push_data(20);  // Works

    if (c2[0].que.size() != 1) $stop;

    c2[0].que.push_back(10);  // Unsupported
    if (c2[0].que.size() != 2) $stop;

    // Test there's no side effect warning on iteration
    foreach (cq[i])
    case (cq[i].ok())
      '0: $stop;
      '1: $stop;
    endcase

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
