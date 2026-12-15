// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Base;
  int id;
  function new(int i);
    id = i;
  endfunction
endclass

class Derived extends Base;
  function new(int i);
    super.new(i);
  endfunction
endclass

module t;

  function automatic Derived mk(int i);
    mk = new(i);
  endfunction

  // Port connections keep working without a warning
  Base bo[2];
  Derived di[2];
  sub_in u_in (.p(di));
  sub_out u_out (.p(bo));
  initial di[1] = mk(12);
  final `checkd(bo[1].id, 11);

  initial begin
    Base bq[$];
    Base bd[];
    Base bf[2];
    Derived dq[$];
    dq = '{mk(1), mk(2)};
    bq = dq;
    `checkd(bq.size(), 2);
    `checkd(bq[1].id, 2);
    bd = dq;
    `checkd(bd[0].id, 1);
    bf = dq;
    `checkd(bf[1].id, 2);
    bq = dq[1:1];
    `checkd(bq.size(), 1);
    `checkd(bq[0].id, 2);
    bd = new[3] (dq);
    `checkd(bd.size(), 3);
    `checkd(bd[1].id, 2);
  end

  initial begin
    typedef Base base_q_t[$];
    typedef Derived derived_q_t[$];
    base_q_t bq;
    derived_q_t dq;
    dq.push_back(mk(3));
    bq = dq;
    `checkd(bq[0].id, 3);
  end

  initial begin
    Base bff[2][3];
    Base bfq[2][$];
    Derived dff[2][3];
    Derived dfq[2][$];
    Derived dqq[$][$];
    dff[1][2] = mk(7);
    bff = dff;
    `checkd(bff[1][2].id, 7);
    dfq[1].push_back(mk(8));
    bfq = dfq;
    `checkd(bfq[1].size(), 1);
    `checkd(bfq[1][0].id, 8);
    dqq = '{'{mk(5)}, '{mk(6)}};
    bfq = dqq;
    `checkd(bfq[1][0].id, 6);
    begin
      Base bff1[2][1];
      bff1 = dqq;
      `checkd(bff1[1][0].id, 6);
    end
    begin
      Base bdd[][];
      Derived dfd[2][];
      dfd[1] = new[1];
      dfd[1][0] = mk(4);
      bdd = new[2] (dfd);
      `checkd(bdd[1][0].id, 4);
    end
  end

  initial begin
    Base bqq[$][$];
    Derived dq[$];
    dq = '{mk(3), mk(4)};
    bqq.push_back(dq);
    bqq.push_front(dq[1:1]);
    bqq.insert(1, dq[0:0]);
    `checkd(bqq.size(), 3);
    `checkd(bqq[0][0].id, 4);
    `checkd(bqq[1][0].id, 3);
    `checkd(bqq[2][1].id, 4);
    bqq[1] = dq;
    `checkd(bqq[1].size(), 2);
    begin
      Derived dbq[$:3];
      dbq.push_back(mk(2));
      bqq.push_back(dbq);
      `checkd(bqq[3][0].id, 2);
    end
  end

  typedef Base base_q_t[$];

  function automatic int sumIds(Base a[$]);
    int sum = 0;
    foreach (a[i]) sum += a[i].id;
    return sum;
  endfunction

  task automatic getDerived(output Derived a[$]);
    a = '{mk(5), mk(6)};
  endtask

  function automatic base_q_t asBase(Derived a[$]);
    return a;
  endfunction

  initial begin
    Base bq[$];
    Derived dq[$];
    int sum;
    dq = '{mk(9), mk(10)};
    sum = sumIds(dq);
    `checkd(sum, 19);
    getDerived(bq);
    `checkd(bq.size(), 2);
    `checkd(bq[1].id, 6);
    bq = asBase(dq);
    `checkd(bq[0].id, 9);
    begin
      automatic Base bi[$] = dq;
      `checkd(bi[0].id, 9);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module sub_in (
    input Base p[2]
);
  final `checkd(p[1].id, 12);
endmodule

module sub_out (
    output Derived p[2]
);
  initial p[1] = new(11);
endmodule
