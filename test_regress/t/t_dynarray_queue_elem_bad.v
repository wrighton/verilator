// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub_q (
    input int p[$][$:1],
    output int n
);
  assign n = p.size();
endmodule

module t;
  int src[][];
  int dst[][$:1];
  int asrc[int][];
  int adst[int][$:1];
  int qsrc[$][$];
  int qdst[$][];
  initial begin
    dst = src;
    adst = asrc;
    qdst = qsrc;
  end

  // Also as arguments, in and out
  function automatic int fin(int x[][$:1]);
    return x.size();
  endfunction
  function automatic int fain(int x[int][$:1]);
    return x.size();
  endfunction
  task automatic tout(output int x[][]);
    x = new[1];
  endtask
  initial begin
    int n;
    n = fin(src);
    n = fain(asrc);
    tout(dst);
  end

  // Elements of other types, with queues of other bounds within a fixed-size array
  int esrc[][2][$];
  string edst[][2][$:1];
  initial edst = esrc;

  // Through a conditional and the initializer of a new[], also with index types not
  // equivalent
  int csrc[][];
  int cdst[][$:1];
  int casrc[logic [7:0]][$];
  int cadst[bit [7:0]][$:1];
  int nsrc[2][][];
  int ndst[][][$:1];
  initial begin
    bit sel;
    sel = csrc.size() == 0;
    cdst = sel ? csrc : src;
    cadst = sel ? casrc : casrc;
    ndst = new[1] (nsrc);
  end

  // Below a fixed-size first dimension, also as an argument
  int kfsrc[2][$][$];
  int kdsrc[][$][$];
  int kfdst[2][][$:1];
  function automatic int fk(int x[2][][$:1]);
    return x[0].size();
  endfunction
  initial begin
    int n;
    kfdst = kfsrc;
    kfdst = kdsrc;
    n = fk(kfsrc);
  end

  // Elements of other types as an argument, with queues of other bounds within a fixed-size
  // array
  function automatic int fe(string x[$][2][$:1]);
    return x.size();
  endfunction
  initial begin
    int esrc2[$][2][$];
    int n;
    n = fe(esrc2);
  end

  // Through a slice, locator method results, a conditional of which only the second
  // operand is illegal, and a conditional port connection
  int lsrc[$][];
  int ldst[$][$:1];
  int lok[$][$];
  initial begin
    ldst = lsrc[0:0];
    ldst = lsrc.unique();
    ldst = lsrc.find with (item.size() > 0);
    ldst = lsrc.min with (item.size());
    ldst = lsrc.size() == 0 ? lok : lsrc;
  end
  int psrc[$][];
  int pnum;
  sub_q u_sub (
      .p(lsrc.size() == 0 ? psrc : lsrc),
      .n(pnum)
  );

  // Associative arrays of index types not equivalent within, as an argument
  function automatic int fkey(int x[][logic [7:0]][$:1]);
    return x.size();
  endfunction
  initial begin
    int ksrc[][bit [7:0]][$];
    int n;
    n = fkey(ksrc);
  end

  // A fixed-size array where the other side has a dynamic array, with queues of other bounds
  int msrc[$][][$];
  int mdst[$][2][$:1];
  function automatic int fm(int x[$][2][$:1]);
    return x.size();
  endfunction
  initial begin
    int n;
    mdst = msrc;
    n = fm(msrc);
  end

  // A conditional compared, of a dynamic array where the other side has a queue of a bound
  initial begin
    int cqb[$][$:1];
    bit eq;
    eq = (lsrc.size() == 0 ? cqb : lsrc) == cqb;
  end

  // Fixed-size arrays of other sizes within, with queues of other bounds
  int zsrc[$][3][$];
  int zdst[$][2][$:1];
  function automatic int fz(int x[$][2][$:1]);
    return x.size();
  endfunction
  initial begin
    int n;
    zdst = zsrc;
    n = fz(zsrc);
  end
endmodule
