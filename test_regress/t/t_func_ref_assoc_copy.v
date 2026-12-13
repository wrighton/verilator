// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A missing associative array element that is not created when passed to a const ref argument, or
// when an element passed to one is selected from it, is read as the default value, which is warned
// of once for the source line and simulation context, unless the array is const

task automatic watch(const ref int e, output int first, output int last);
  first = e;
  #10;
  last = e;
endtask

// Element of an input port array
module sub_in (
    input var int in_aa[int]
);
  int first, last;
  initial begin
    #1;
    watch(in_aa[42], first, last);
  end
endmodule

interface aa_if;
  int m[int];
  modport rd(input m);
endinterface

// Element of an array seen through an input-only modport
module sub_mp (
    aa_if.rd p
);
  int first, last;
  initial begin
    #2;
    watch(p.m[42], first, last);
  end
endmodule

module t;
  // Element of an array passed by const ref, passed on to a task that waits, from three calls
  task automatic forward(const ref int aa[int], output int first, output int last);
    watch(aa[42], first, last);
  endtask
  int fwd_aa[int];
  int fwd_first, fwd_last;
  initial begin
    int first2, last2, first3, last3;
    fwd_aa = '{default: 31};
    fork
      forward(fwd_aa, fwd_first, fwd_last);
      forward(fwd_aa, first2, last2);
      forward(fwd_aa, first3, last3);
    join_none
    #5;
    fwd_aa[42] = 54;
    #10;
    `checkd(fwd_first, 31);
    `checkd(fwd_last, 31);
    `checkd(last3, 31);
  end

  // An existing element is the element itself, without a warning
  task automatic forward_existing(const ref int aa[int], output int first, output int last);
    watch(aa[42], first, last);
  endtask
  int ex_aa[int];
  int ex_first, ex_last;
  initial begin
    ex_aa[42] = 31;
    fork
      forward_existing(ex_aa, ex_first, ex_last);
    join_none
    #5;
    ex_aa[42] = 54;
    #10;
    `checkd(ex_first, 31);
    `checkd(ex_last, 54);
  end

  // A function reading the copy after writing the element through another reference
  function automatic int get_after_write(const ref int e, ref int w[int]);
    w[42] = 54;
    return e;
  endfunction
  function automatic int get_alias(const ref int aa[int], ref int w[int]);
    return get_after_write(aa[42], w);
  endfunction
  initial begin
    int al_aa[int];
    al_aa = '{default: 31};
    #4;
    repeat (2) begin
      `checkd(get_alias(al_aa, al_aa), 31);
      al_aa.delete(42);
    end
  end

  int in_aa[int];
  sub_in sub_in_i (.in_aa(in_aa));
  initial begin
    in_aa = '{default: 31};
    #5;
    in_aa[42] = 54;
    #10;
    `checkd(sub_in_i.first, 31);
    `checkd(sub_in_i.last, 31);
  end

  aa_if aa_i ();
  sub_mp sub_mp_i (.p(aa_i));
  initial begin
    aa_i.m = '{default: 31};
    #5;
    aa_i.m[42] = 54;
    #10;
    `checkd(sub_mp_i.first, 31);
    `checkd(sub_mp_i.last, 31);
  end

  // Element of a missing element, whose copy holds the element
  task automatic forward_nested(const ref int aa[int][int], output int first, output int last);
    watch(aa[42][7], first, last);
  endtask
  int nest_aa[int][int];
  int nest_first, nest_last;
  initial begin
    nest_aa = '{default: '{7: 31}};
    #3;
    fork
      forward_nested(nest_aa, nest_first, nest_last);
    join_none
    #5;
    nest_aa[42][7] = 54;
    #10;
    `checkd(nest_first, 31);
    `checkd(nest_last, 31);
  end

  // An associative array element read for the key of an element is not passed, so not warned of
  task automatic forward_index(const ref int aa[int][int], const ref int keys[int],
                               output int first, output int last);
    watch(aa[keys[1]][7], first, last);
  endtask
  int index_aa[int][int];
  int index_keys[int];
  int index_first, index_last;
  initial begin
    index_aa[0][7] = 31;
    fork
      forward_index(index_aa, index_keys, index_first, index_last);
    join_none
    #5;
    index_aa[0][7] = 54;
    #10;
    `checkd(index_last, 54);
  end

  // A member, and an element of a fixed-size array, of a missing element
  typedef struct {int x;} x_t;
  task automatic forward_member_of(const ref x_t aa[int], output int first, output int last);
    watch(aa[42].x, first, last);
  endtask
  task automatic forward_fixed_of(const ref int aa[int][2], output int first, output int last);
    watch(aa[42][1], first, last);
  endtask
  x_t member_of_aa[int];
  int fixed_of_aa[int][2];
  int member_of_first, member_of_last, fixed_of_first, fixed_of_last;
  initial begin
    #11;
    fork
      forward_member_of(member_of_aa, member_of_first, member_of_last);
      forward_fixed_of(fixed_of_aa, fixed_of_first, fixed_of_last);
    join_none
    #5;
    member_of_aa[42].x = 54;
    fixed_of_aa[42][1] = 54;
    #10;
    `checkd(member_of_last, 0);
    `checkd(fixed_of_last, 0);
  end

  // Element of a member, and of a fixed-size array, of a missing element, whose default holds it
  typedef struct {int inner[int];} inner_t;
  task automatic forward_member(const ref inner_t aa[int], output int first, output int last);
    watch(aa[42].inner[7], first, last);
  endtask
  task automatic forward_fixed(const ref int aa[int][2][int], output int first, output int last);
    watch(aa[42][0][7], first, last);
  endtask
  inner_t member_aa[int];
  int fixed_aa[int][2][int];
  int member_first, member_last, fixed_first, fixed_last;
  initial begin
    inner_t inner_default;
    inner_default.inner[7] = 31;
    member_aa = '{default: inner_default};
    fixed_aa = '{default: '{'{7: 31}, '{7: 31}}};
    #9;
    fork
      forward_member(member_aa, member_first, member_last);
      forward_fixed(fixed_aa, fixed_first, fixed_last);
    join_none
    #5;
    member_aa[42].inner[7] = 54;
    fixed_aa[42][0][7] = 54;
    #10;
    `checkd(member_first, 31);
    `checkd(member_last, 31);
    `checkd(fixed_first, 31);
    `checkd(fixed_last, 31);
  end

  // Element of a wildcard array, and of an array with string keys
  task automatic forward_wild(const ref int aa[*], output int first, output int last);
    watch(aa[42], first, last);
  endtask
  task automatic forward_str(const ref int aa[string], output int first, output int last);
    watch(aa["k"], first, last);
  endtask
  int wild_aa[*];
  int str_aa[string];
  int wild_first, wild_last, str_first, str_last;
  initial begin
    wild_aa = '{default: 31};
    str_aa = '{default: 31};
    #6;
    fork
      forward_wild(wild_aa, wild_first, wild_last);
    join_none
    #1;
    fork
      forward_str(str_aa, str_first, str_last);
    join_none
    #5;
    wild_aa[42] = 54;
    str_aa["k"] = 54;
    #10;
    `checkd(wild_last, 31);
    `checkd(str_last, 31);
  end

  // Likewise read for the index of a fixed-size array an element is selected from
  task automatic forward_fixed_index(const ref int aa[int][2][int], const ref int keys[int],
                                     output int first, output int last);
    watch(aa[42][keys[1]][7], first, last);
  endtask
  int fixed_index_aa[int][2][int];
  int fixed_index_keys[int];
  int fixed_index_first, fixed_index_last;
  initial begin
    fixed_index_aa[42][0][7] = 31;
    fork
      forward_fixed_index(fixed_index_aa, fixed_index_keys, fixed_index_first, fixed_index_last);
    join_none
    #5;
    fixed_index_aa[42][0][7] = 54;
    #10;
    `checkd(fixed_index_last, 54);
  end

  // Likewise read for the index of a queue or dynamic array an element is selected from
  task automatic forward_hop_index(const ref int aq[int][$][int], const ref int ad[int][][int],
                                   const ref int keys[int], output int first, output int last);
    watch(aq[42][keys[1]][7], first, last);
    watch(ad[42][keys[1]][7], first, last);
  endtask
  int hop_index_aq[int][$][int];
  int hop_index_ad[int][][int];
  int hop_index_keys[int];
  int hop_index_first, hop_index_last;
  initial begin
    hop_index_aq[42] = '{'{7: 31}};
    hop_index_ad[42] = new[1];
    hop_index_ad[42][0][7] = 31;
    forward_hop_index(hop_index_aq, hop_index_ad, hop_index_keys, hop_index_first, hop_index_last);
    `checkd(hop_index_last, 31);
  end

  // An element of a queue, and of a dynamic array, in a missing element
  task automatic forward_elem_of(const ref int aq[int][$], const ref int ad[int][],
                                 output int first, output int last);
    watch(aq[42][0], first, last);
    watch(ad[42][1], first, last);
  endtask
  initial begin
    int elem_of_aq[int][$];
    int elem_of_ad[int][];
    int first, last;
    forward_elem_of(elem_of_aq, elem_of_ad, first, last);
    `checkd(last, 0);
  end

  // Not warned of where the warning is off
  task automatic forward_off(const ref int aa[int], output int first, output int last);
    // verilator lint_off REFCOPY
    watch(aa[42], first, last);
    // verilator lint_on REFCOPY
  endtask
  initial begin
    int off_aa[int];
    int first, last;
    forward_off(off_aa, first, last);
    `checkd(last, 0);
  end

  // Element of an element of a queue in a missing element, whose default holds it
  task automatic forward_queue_hop(const ref int aa[int][$][int], output int first,
                                   output int last);
    watch(aa[42][0][7], first, last);
  endtask
  int hop_aa[int][$][int] = '{default: '{'{7: 31}}};
  int hop_first, hop_last;
  initial begin
    #8;
    fork
      forward_queue_hop(hop_aa, hop_first, hop_last);
    join_none
    #5;
    hop_aa[42] = '{'{7: 54}};
    #10;
    `checkd(hop_first, 31);
    `checkd(hop_last, 31);
  end

  // A size cast is a new value, so is not warned of
  typedef struct {bit [30:0] f;} cast_t;
  function automatic int peek31(const ref bit [30:0] e);
    return int'(e);
  endfunction
  task automatic forward_cast(const ref bit [30:0] aa[int], const ref cast_t ra[int],
                              output int first, output int last);
    first = peek31(31'(aa[42]));
    last = peek31(31'(ra[42].f));
  endtask
  initial begin
    bit [30:0] cast_aa[int];
    cast_t cast_ra[int];
    int first, last;
    forward_cast(cast_aa, cast_ra, first, last);
    `checkd(last, 0);
  end

  // A const array cannot be written later, so is not warned of, also nested, as a member, and
  // through a class handle or an interface
  const int const_aa[int] = '{1: 1, default: 31};
  const int const_nest[int][int] = '{default: '{default: 31}};
  typedef struct {int m[int];} ms_t;
  const ms_t const_struct = '{m: '{default: 31}};
  class ConstCls;
    const int cm[int] = '{default: 31};
  endclass
  ConstCls const_obj = new;
  initial begin
    int first, last;
    watch(const_aa[42], first, last);
    `checkd(first, 31);
    `checkd(last, 31);
    watch(const_nest[1][2], first, last);
    `checkd(last, 31);
    watch(const_struct.m[42], first, last);
    `checkd(last, 31);
    watch(const_obj.cm[42], first, last);
    `checkd(last, 31);
    #30;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
