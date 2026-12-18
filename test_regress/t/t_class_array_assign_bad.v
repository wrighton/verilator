// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Base;
endclass

class Derived extends Base;
endclass

class Other;
endclass

module t;

  initial begin
    Base bq[$];
    Base bd[];
    Derived dq[$];
    Derived dd[];
    Derived df[2];
    dq = bq;
    dd = bq;
    df = bd;
    dd = new[2] (bd);
  end

  initial begin
    Base bq[$];
    Other oq[$];
    bq = oq;
  end

  initial begin
    typedef Base base_q_t[$];
    typedef Derived derived_q_t[$];
    base_q_t bq;
    derived_q_t dq;
    dq = bq;
  end

  initial begin
    Base bq[$];
    Derived dbq[$:3];
    bq = dbq;
  end

  initial begin
    Base ba[int];
    Base bw[*];
    Derived da[int];
    Derived dw[*];
    ba = da;
    bw = dw;
  end

  initial begin
    Base bqq[$][$];
    Base bqf[$][2];
    Base bfq[2][$];
    Base bff[2][2];
    Derived dqq[$][$];
    Derived dqf[$][2];
    Derived dff[2][2];
    bqq = dqq;
    bqf = dqf;
    bfq = dff;
    bff = dqf;
    bqf = dff;
  end

  initial begin
    Base bq[$];
    Base bqq[$][$];
    Base bqf[$][2];
    Derived df[2];
    Derived dqq[$][$];
    Other oq[$];
    bqq.push_back(oq);
    bqf.push_back(df);
    dqq.insert(0, bq);
    dqq[0] = bq;
  end

  class Receiver;
    function void take(Base a[2]);
    endfunction
  endclass

  function automatic void takeDerived(Derived a[$]);
  endfunction

  task automatic getBase(output Base a[$]);
  endtask

  task automatic update(inout Base a[$]);
  endtask

  initial begin
    Base bq[$];
    Derived dq[$];
    Derived df[2];
    Receiver rv;
    rv = new;
    rv.take(df);
    takeDerived(bq);
    getBase(dq);
    update(dq);
  end

  // Rows with a range in the other direction, by queue methods
  initial begin
    Derived da[$][1:0];
    Base bqa[$][$][0:1];
    bqa.push_back(da);
    bqa.insert(0, da);
  end
endmodule
