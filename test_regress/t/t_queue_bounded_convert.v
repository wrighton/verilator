// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An assignment of a container of queues to a container of bounded queues keeps no more elements
// in each than its bound allows (IEEE 1800-2023 7.6, 7.10.5)

module t;
  initial begin
    int ds[][$];
    int dd[][$:1];
    ds = new[2];
    ds[1] = '{1, 2, 3};
    dd = new[3];
    dd[2] = '{9};
    dd = ds;
    `checkd(dd.size(), 2);
    `checkd(dd[1].size(), 2);
    `checkd(dd[1][1], 2);
  end

  initial begin
    int qs[$][$];
    int qd[$:1][$:2];
    qs.push_back('{4, 5, 6, 7});
    qs.push_back('{8});
    qs.push_back('{9, 10});
    qd.push_back('{1});
    qd = qs;
    `checkd(qd.size(), 2);
    `checkd(qd[0].size(), 3);
    `checkd(qd[0][2], 6);
    `checkd(qd[1].size(), 1);
  end

  initial begin
    int as_[int][$];
    int ad[int][$:1];
    int as2[int][$];
    int ad2[int][$:1];
    as_ = '{default: '{10, 11, 12}, 7: '{7, 8, 9}};
    ad = as_;
    `checkd(ad.size(), 1);
    `checkd(ad[7].size(), 2);
    // The default converts as the elements do
    `checkd(ad[99].size(), 2);
    `checkd(ad[99][1], 11);
    as2[-3] = '{1, 2, 3};
    ad2[5] = '{9};
    ad2 = as2;
    `checkd(ad2.exists(5), 0);
    // Without one, a missing element reads the default of this array's type
    `checkd(ad2[99].size(), 0);
    `checkd(ad2[-3][1], 2);
  end

  initial begin
    typedef struct {int a = 5;} s_t;
    s_t ss[int][$];
    s_t sd[int][$:1];
    s_t one;
    ss[3].push_back(one);
    sd = ss;
    // An element out of the bounds of an entry reads its type's default
    `checkd(sd[3][7].a, 5);
    begin
      s_t es[int][$];
      s_t ed[int][$:1];
      es = '{default: '{one, one, one}};
      ed = es;
      // So does one out of the bounds of the default
      `checkd(ed[4].size(), 2);
      `checkd(ed[4][7].a, 5);
    end
    begin
      s_t qs[$][$];
      s_t qd[$][$:1];
      qs.push_back(ss[3]);
      qd = qs;
      `checkd(qd[0][7].a, 5);
    end
  end

  initial begin
    int ws[*] [$];
    int wd[*] [$:1];
    ws["k"] = '{1, 2, 3};
    wd = ws;
    `checkd(wd["k"].size(), 2);
  end

  initial begin
    int dqs[int][][$];
    int dqd[int][][$:1];
    dqs[3] = new[1];
    dqs[3][0] = '{1, 2, 3};
    dqd = dqs;
    `checkd(dqd[3][0].size(), 2);
  end

  initial begin
    typedef int bounded_t[$:1];
    int ts[$][$];
    bounded_t td[$];
    ts.push_back('{1, 2, 3});
    td = ts;
    `checkd(td[0].size(), 2);
    // And back, keeping all elements
    ts = td;
    `checkd(ts[0].size(), 2);
  end

  initial begin
    // An array assigned one without a default no longer has its own
    int ws[int][$];
    int wd[int][$:1];
    wd = '{default: '{7, 8, 9}};
    wd = ws;
    `checkd(wd[5].size(), 0);
  end

  initial begin
    // An array without a default of its own converts no default
    for (int i = 0; i < 2; ++i) begin
      automatic int ns[int][$];
      automatic int nd[int][$:1];
      if (i == 0) ns = '{default: '{1, 2, 3, 4}};
      nd = ns;
      `checkd(nd[5].size(), i == 0 ? 2 : 0);
    end
  end

  initial begin
    typedef int int_t;
    int_t es[$][$];
    int ed[$][$:1];
    es.push_back('{1, 2, 3});
    ed = es;
    `checkd(ed[0].size(), 2);
  end

  initial begin
    // A fixed-size array of queues assigned one of queues of another bound
    int fs[2][$];
    int fd[2][$:1];
    fs[1] = '{1, 2, 3};
    fd = fs;
    `checkd(fd[0].size(), 0);
    `checkd(fd[1].size(), 2);
    `checkd(fd[1][1], 2);
  end

  initial begin
    // A dynamic array assigned a queue, and the reverse
    int tq[$][$];
    int td[][$:1];
    int tb[$][$:1];
    tq.push_back('{1, 2, 3});
    td = tq;
    `checkd(td[0].size(), 2);
    tb = td;
    `checkd(tb[0].size(), 2);
  end

  initial begin
    // Elements of other types
    string ss[$][$];
    string sd[$][$:1];
    real rs[int][$];
    real rd[int][$:1];
    logic [32:0] ls[][$];
    logic [32:0] ld[][$:1];
    ss.push_back('{"a", "b", "c"});
    sd = ss;
    `checkd(sd[0].size(), 2);
    `checks(sd[0][1], "b");
    rs[3] = '{1.5, 2.5, 3.5};
    rd = rs;
    `checkd(rd[3].size(), 2);
    `checkr(rd[3][1], 2.5);
    ls = new[1];
    ls[0] = '{33'h1_0000_0001, 33'h1_0000_0002, 33'h1_0000_0003};
    ld = ls;
    `checkd(ld[0].size(), 2);
    `checkh(ld[0][1], 33'h1_0000_0002);
  end

  initial begin
    // Assigning an array during a loop over it continues the loop from the element reached
    int cs[int][$];
    int cd[int][$:1];
    int sum;
    sum = 0;
    for (int k = 1; k <= 40; ++k) cs[k] = '{k, k};
    cd = cs;
    foreach (cd[k]) begin
      if (k == 2) cd = cs;
      sum += k;
    end
    `checkd(sum, 820);
  end

  // A reference to an element of the assigned container keeps the element
  task automatic observe(const ref int v, output int last);
    #2;
    last = v;
  endtask
  task automatic observe_q(const ref int q[$:1], output int last);
    #2;
    last = q[0];
  endtask
  initial begin
    int ps[$][$];
    int pd[$][$:1];
    int pas[int][$];
    int pad[int][$:1];
    int last, alast, qlast, aqlast;
    pd.push_back('{31});
    ps.push_back('{1, 2, 3});
    pad[1] = '{32};
    pas[1] = '{4, 5, 6};
    fork
      observe(pd[0][0], last);
      observe(pad[1][0], alast);
      observe_q(pd[0], qlast);
      observe_q(pad[1], aqlast);
    join_none
    #1;
    pd = ps;
    pad = pas;
    #2;
    `checkd(last, 31);
    `checkd(pd[0][0], 1);
    `checkd(alast, 32);
    `checkd(qlast, 31);
    `checkd(aqlast, 32);
    `checkd(pad[1][0], 4);
  end

  // Queues of a bound too wide for 64 bits, which no queue can reach, assigned
  initial begin
    int wa[$:65'h1_0000_0000_0000_0000];
    int wb[$:65'h1_0000_0000_0000_0000];
    wa = wb;
  end

  // Queues of a bound of zero and queues of none
  initial begin
    int zs[$][$];
    int zd[$][$:0];
    zs.push_back('{1, 2});
    zd = zs;
    `checkd(zd[0].size(), 1);
  end

  // An associative array within a queue
  initial begin
    int qas[$][int][$];
    int qad[$][int][$:1];
    int m[int][$];
    m[3] = '{1, 2, 3};
    qas.push_back(m);
    qad = qas;
    `checkd(qad[0][3].size(), 2);
  end

  // A fixed-size array of dynamic arrays of queues
  initial begin
    int fs[2][][$];
    int fd[2][][$:1];
    fs[1] = new[1];
    fs[1][0] = '{1, 2, 3};
    fd = fs;
    `checkd(fd[1][0].size(), 2);
  end

  // Through a conditional
  initial begin
    int a[][$];
    int b[][$];
    int d[][$:1];
    bit sel;
    a = new[1];
    a[0] = '{1, 2, 3};
    b = new[2];
    sel = a.size() == 1;
    d = sel ? a : b;
    `checkd(d.size(), 1);
    `checkd(d[0].size(), 2);
    sel = a.size() == 2;
    d = sel ? a : b;
    `checkd(d.size(), 2);
  end

  initial begin
    #4;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
