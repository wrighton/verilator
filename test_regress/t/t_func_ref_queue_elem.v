// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An element of a queue or dynamic array only read through a const ref, as of an array that is
// itself a const ref argument, is the element itself while the call runs (IEEE 1800-2023 13.5.2)

task automatic watch(const ref int e, output int first, output int last);
  first = e;
  #10;
  last = e;
endtask

interface aq_if;
  int m[int][$];
  modport rd(input m);
  // Element of a queue in the interface's own array, from its task
  int own[int][$];
  task automatic watch_own(output int first, output int last);
    watch(own[42][1], first, last);
  endtask
endinterface

// Element of a queue in an element of an array seen through an input-only modport
module sub_mp (
    aq_if.rd p
);
  int first, last;
  initial begin
    #1;
    if (p.m.exists(42)) watch(p.m[42][1], first, last);
  end
endmodule

// Element of an input port array
module sub_in (
    input var int in_q[int][$]
);
  int first, last;
  initial begin
    #1;
    watch(in_q[42][1], first, last);
  end
endmodule

typedef struct {int q[$];} elem_s_t;
// Element of a queue member of an input port array
module sub_in_s (
    input var elem_s_t in_s[int]
);
  int first, last;
  initial begin
    #1;
    watch(in_s[42].q[1], first, last);
  end
endmodule

module t;
  // Element of a queue in an existing element of an array passed by const ref
  task automatic forward_queue(const ref int aq[int][$], output int first, output int last);
    if (aq.exists(42)) watch(aq[42][1], first, last);
  endtask
  int aq[int][$];
  int aq_first, aq_last;
  initial begin
    aq[42] = '{11, 31, 12};
    fork
      forward_queue(aq, aq_first, aq_last);
    join_none
    #5;
    aq[42][1] = 54;
    #10;
    `checkd(aq_first, 31);
    `checkd(aq_last, 54);
  end

  // Element of a queue in a queue in an element of an array passed by const ref
  task automatic forward_queue_queue(const ref int aqq[int][$][$], output int first,
                                     output int last);
    watch(aqq[42][1][0], first, last);
  endtask
  int aqq[int][$][$];
  int aqq_first, aqq_last;
  initial begin
    aqq[42] = '{'{11}, '{31}};
    fork
      forward_queue_queue(aqq, aqq_first, aqq_last);
    join_none
    #5;
    aqq[42][1][0] = 54;
    #10;
    `checkd(aqq_first, 31);
    `checkd(aqq_last, 54);
  end

  // This port is assigned from the array, which replaces the element of the port, so a later
  // write of the array is not seen through the argument
  int in_q[int][$];
  sub_in sub_in_i (.in_q);
  initial begin
    in_q[42] = '{11, 31};
    #5;
    in_q[42][1] = 54;
    #10;
    `checkd(sub_in_i.first, 31);
    `checkd(sub_in_i.last, 31);
  end
  elem_s_t in_s[int];
  sub_in_s sub_in_s_i (.in_s);
  initial begin
    in_s[42].q = '{11, 31};
    #5;
    in_s[42].q[1] = 54;
    #10;
    `checkd(sub_in_s_i.first, 31);
    `checkd(sub_in_s_i.last, 31);
  end

  // Out of range, a copy of the default value, kept when the array is deleted, and not changed
  // by writes out of range elsewhere
  typedef struct {int a = 5;} dflt_t;
  task automatic forward_oor(const ref int aq[int][$], output int first, output int last);
    watch(aq[42][5], first, last);
  endtask
  function automatic int peek_dflt(const ref dflt_t e);
    return e.a;
  endfunction
  function automatic int forward_dflt(const ref dflt_t aq[int][$]);
    return peek_dflt(aq[42][0]);
  endfunction
  task automatic forward_queue_oor(const ref int q[$], output int first, output int last);
    watch(q[5], first, last);
  endtask
  int oor_aq[int][$];
  int oor_q[$];
  int oor_first, oor_last, cq_first, cq_last;
  initial begin
    dflt_t dflt_aq[int][$];
    dflt_aq[42] = {};
    `checkd(forward_dflt(dflt_aq), 5);
    oor_aq[42] = '{11, 31};
    oor_q = '{11, 31};
    fork
      forward_oor(oor_aq, oor_first, oor_last);
      forward_queue_oor(oor_q, cq_first, cq_last);
    join_none
    #5;
    oor_aq.delete(42);
    oor_aq[42] = '{1, 2, 3, 4, 5, 66};
    oor_q[7] = 66;
    #10;
    `checkd(oor_first, 0);
    `checkd(oor_last, 0);
    `checkd(cq_first, 0);
    `checkd(cq_last, 0);
  end

  // A missing associative array element, a copy kept when the default value changes; and out of
  // range counted from the end, of a missing element
  task automatic forward_missing_default(const ref int aa[int], output int first, output int last);
    watch(aa[5], first, last);
  endtask
  task automatic forward_missing_back(const ref int aq[int][$], output int first, output int last);
    watch(aq[42][$], first, last);
  endtask
  int dflt_aa[int] = '{default: 13};
  int dflt_first, dflt_last, back_first, back_last;
  initial begin
    int back_aq[int][$];
    fork
      forward_missing_default(dflt_aa, dflt_first, dflt_last);
      forward_missing_back(back_aq, back_first, back_last);
    join_none
    #5;
    dflt_aa = '{default: 99};
    back_aq[42] = '{54};
    #10;
    `checkd(dflt_first, 13);
    `checkd(dflt_last, 13);
    `checkd(back_first, 0);
    `checkd(back_last, 0);
  end

  // Large elements, in range and out of range or missing, with little stack, of a dynamic array,
  // as appending to a queue takes stack the size of an element; and an out of range queue whose
  // copy is released
  typedef int big_t[2097152];
  function automatic int peek(const ref int e);
    return e;
  endfunction
  function automatic int peek_big(const ref big_t e);
    return e[7];
  endfunction
  function automatic int peek_q(const ref int e[$]);
    return e.size();
  endfunction
  function automatic int forward_big(const ref big_t aa[int]);
    return peek(aa[3][7]) + peek(aa[4][7]) + peek_big(aa[3]) + peek_big(aa[4]);
  endfunction
  big_t big_d[];
  big_t big_aa[int];
  int qq[$][$];
  initial begin
    big_d = new[1];
    big_d[0][7] = 31;
    big_aa[3][7] = 31;
    `checkd(peek(big_d[0][7]), 31);
    `checkd(peek(big_d[1][7]), 0);
    `checkd(peek_big(big_d[0]), 31);
    `checkd(peek_big(big_d[1]), 0);
    `checkd(forward_big(big_aa), 62);
    `checkd(big_aa.exists(4), 0);
    `checkd(peek_q(qq[5]), 0);
  end

  // A struct member below two queues
  typedef struct {int x;} qq_t;
  task automatic forward_two_queues(const ref qq_t aq[int][$][$], output int first,
                                    output int last);
    watch(aq[42][0][1].x, first, last);
  endtask
  qq_t two_aq[int][$][$];
  int two_first, two_last;
  initial begin
    two_aq[42] = '{'{'{x: 11}, '{x: 31}}};
    fork
      forward_two_queues(two_aq, two_first, two_last);
    join_none
    #5;
    two_aq[42][0][1].x = 54;
    #10;
    `checkd(two_first, 31);
    `checkd(two_last, 54);
  end

  // A const ref queue argument of a class method; a missing element is not created
  task automatic forward_missing(const ref int aq[int][$], output int first, output int last);
    watch(aq[7][0], first, last);
  endtask
  class QueueArgCls;
    task watch_arg(const ref int q[$], output int first, output int last);
      watch(q[1], first, last);
    endtask
  endclass
  QueueArgCls queue_arg_obj = new;
  int arg_q[$];
  int arg_first, arg_last;
  initial begin
    int miss_aq[int][$];
    int first, last;
    arg_q = '{11, 31};
    fork
      queue_arg_obj.watch_arg(arg_q, arg_first, arg_last);
    join_none
    #5;
    arg_q[1] = 54;
    #10;
    `checkd(arg_first, 31);
    `checkd(arg_last, 54);
    forward_missing(miss_aq, first, last);
    `checkd(first, 0);
    `checkd(miss_aq.exists(7), 0);
    `checkd(miss_aq.num(), 0);
  end

  // Element of a dynamic array, and of a queue counted from its end
  task automatic forward_dyn(const ref int ad[int][], output int first, output int last);
    watch(ad[42][1], first, last);
  endtask
  task automatic forward_back(const ref int aq[int][$], output int first, output int last);
    watch(aq[42][$], first, last);
  endtask
  int ad[int][];
  int ab[int][$];
  int ad_first, ad_last, ab_first, ab_last;
  initial begin
    ad[42] = new[3];
    ad[42][1] = 31;
    ab[42] = '{11, 31};
    fork
      forward_dyn(ad, ad_first, ad_last);
      forward_back(ab, ab_first, ab_last);
    join_none
    #5;
    ad[42][1] = 54;
    ab[42][1] = 54;
    #10;
    `checkd(ad_first, 31);
    `checkd(ad_last, 54);
    `checkd(ab_first, 31);
    `checkd(ab_last, 54);
  end

  // Selected through a struct and a fixed-size array, on either side of the queue
  typedef struct {
    int q[$];
    int x;
  } sq_t;
  typedef struct {int x;} sx_t;
  task automatic forward_struct_queue(const ref sq_t r[int], output int first, output int last);
    watch(r[42].q[1], first, last);
  endtask
  task automatic forward_queue_struct(const ref sx_t r[int][$], output int first, output int last);
    watch(r[42][1].x, first, last);
  endtask
  task automatic forward_fixed_queue(const ref int r[int][3][$], output int first, output int last);
    watch(r[42][2][1], first, last);
  endtask
  task automatic forward_queue_fixed(const ref int r[int][$][3], output int first, output int last);
    watch(r[42][1][2], first, last);
  endtask
  sq_t sq[int];
  sx_t qs[int][$];
  int fq[int][3][$];
  int qf[int][$][3];
  int sq_first, sq_last, qs_first, qs_last, fq_first, fq_last, qf_first, qf_last;
  initial begin
    sq[42].q = '{11, 31};
    qs[42] = '{'{11}, '{31}};
    fq[42][2] = '{11, 31};
    qf[42] = '{'{1, 2, 3}, '{4, 5, 31}};
    fork
      forward_struct_queue(sq, sq_first, sq_last);
      forward_queue_struct(qs, qs_first, qs_last);
      forward_fixed_queue(fq, fq_first, fq_last);
      forward_queue_fixed(qf, qf_first, qf_last);
    join_none
    #5;
    sq[42].q[1] = 54;
    qs[42][1].x = 54;
    fq[42][2][1] = 54;
    qf[42][1][2] = 54;
    #1;
    // The pinned elements outlive their arrays while the calls run
    sq.delete();
    qs.delete();
    fq.delete();
    qf.delete();
    #10;
    `checkd(sq_first, 31);
    `checkd(sq_last, 54);
    `checkd(qs_first, 31);
    `checkd(qs_last, 54);
    `checkd(fq_first, 31);
    `checkd(fq_last, 54);
    `checkd(qf_first, 31);
    `checkd(qf_last, 54);
  end

  // Writable roots: the element of a queue in a module array, a ref, input or output argument,
  // a class member, and an interface task's own array
  task automatic watch_queue(ref int wq[int][$], input int win[int][$], output int wout[int][$],
                             output int first, output int last);
    wout = win;
    watch(wq[42][1], first, last);
    if (win[42][1] != 31) $stop;
    watch(wout[42][1], first, last);
  endtask
  class QueueCls;
    int cq[int][$];
    task watch_member(output int first, output int last);
      watch(cq[42][1], first, last);
    endtask
  endclass
  int wq[int][$];
  int wout[int][$];
  int w_first, w_last, m_first, m_last, d_first, d_last;
  QueueCls queue_obj = new;
  initial begin
    wq[42] = '{11, 31};
    queue_obj.cq[42] = '{11, 31};
    fork
      watch(wq[42][1], d_first, d_last);
      queue_obj.watch_member(m_first, m_last);
    join_none
    #5;
    wq[42][1] = 54;
    queue_obj.cq[42][1] = 54;
    #10;
    `checkd(d_last, 54);
    `checkd(m_last, 54);
    wq[42][1] = 31;
    watch_queue(wq, wq, wout, w_first, w_last);
    `checkd(w_first, 31);
    `checkd(w_last, 31);
    `checkd(wout[42][1], 31);
  end

  aq_if aq_i ();
  sub_mp sub_mp_i (.p(aq_i));
  int own_first, own_last;
  initial begin
    aq_i.m[42] = '{11, 31};
    aq_i.own[42] = '{11, 31};
    fork
      aq_i.watch_own(own_first, own_last);
    join_none
    #5;
    aq_i.m[42][1] = 54;
    aq_i.own[42][1] = 54;
    #10;
    `checkd(sub_mp_i.first, 31);
    `checkd(sub_mp_i.last, 54);
    `checkd(own_first, 31);
    `checkd(own_last, 54);
  end

  // Element of a queue passed by const ref, also while the queue grows and loses the element,
  // like an element passed to a ref
  task automatic watch_ref(ref int e, output int first, output int last);
    first = e;
    #10;
    last = e;
  endtask
  task automatic forward_elem(const ref int q[$], output int first, output int last);
    watch(q[1], first, last);
  endtask
  task automatic forward_elem_ref(ref int q[$], output int first, output int last);
    watch_ref(q[1], first, last);
  endtask
  int fq1[$];
  int fq2[$];
  int fe_first, fe_last, fr_first, fr_last;
  initial begin
    fq1 = '{11, 31, 12};
    fq2 = '{11, 31, 12};
    fork
      forward_elem(fq1, fe_first, fe_last);
      forward_elem_ref(fq2, fr_first, fr_last);
    join_none
    #2;
    fq1.push_front(7);
    fq2.push_front(7);
    fq1[2] = 54;
    fq2[2] = 54;
    #2;
    fq1.delete();
    fq2.delete();
    #10;
    `checkd(fe_first, 31);
    `checkd(fe_last, 54);
    `checkd(fr_first, 31);
    `checkd(fr_last, 54);
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
