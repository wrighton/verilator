// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Constants of a class that read two others, one of which reads the other only through a class,
// an item of an enum, a function or a type, in either order

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Width #(
    int N = 3
);
  localparam int L = N + 1;
endclass

class User #(
    type P = Width#(2)
) extends Width #(3);
  localparam int first = P::L;
  typedef Width#(first * 2) wide_t;
  localparam int second = wide_t::L;
  localparam int first_second = first + second;
  localparam int second_first = second * 100 + first;
endclass

// Read through an item of an enum, a function, and a type
class Indirect #(
    type P = Width#(2)
);
  localparam int first = P::L;
  typedef enum int {
    LOW = first + 1,
    HIGH
  } item_t;
  typedef logic [first-1:0] vector_t;
  localparam int by_item = HIGH;
  localparam int by_function = plus(1);
  localparam int by_type = $bits(vector_t);
  localparam int item_first = by_item * 100 + first;
  localparam int function_first = by_function * 100 + first;
  localparam int type_first = by_type * 100 + first;
  static function int plus(int value);
    return value + first;
  endfunction
endclass

// Read by another item of the enum than the one referred to, as an enum is evaluated whole
class OtherItem #(
    type P = Width#(2)
);
  localparam int first = P::L;
  typedef enum int {
    ONE = 1,
    LATER = first + 40
  } item_t;
  localparam int list[ONE+1] = '{default: 3};
  localparam int list_first = list[1] * 100 + first;
endclass

// Read only through the declaration of a variable or of another constant
class Declared #(
    type P = Width#(2)
);
  localparam int first = P::L;
  typedef logic [first-1:0] vector_t;
  typedef struct packed {
    vector_t high;
    logic low;
  } pair_t;
  localparam logic [first-1:0] ones = '1;
  localparam vector_t typed_ones = '1;
  localparam int list[first] = '{default: 3};
  logic [first-1:0] member;
  logic array[first+1:0];
  pair_t pair;
  localparam int by_list = list[first-1] + $size(list);
  localparam int by_bits_constant = $bits(ones);
  localparam int by_bits = $bits(member);
  localparam int by_size = $size(array);
  localparam int by_high = $high(array);
  localparam int by_type_operator = $bits(type(member));
  localparam int by_struct_member = $bits(pair.high);
  localparam int by_concatenation = $bits({member, member});
  localparam int ones_first = int'(ones) * 100 + first;
  localparam int typed_ones_first = int'(typed_ones) * 100 + first;
  localparam int list_first = by_list * 100 + first;
  localparam int bits_constant_first = by_bits_constant * 100 + first;
  localparam int bits_first = by_bits * 100 + first;
  localparam int size_first = by_size * 100 + first;
  localparam int high_first = by_high * 100 + first;
  localparam int type_operator_first = by_type_operator * 100 + first;
  localparam int struct_member_first = by_struct_member * 100 + first;
  localparam int concatenation_first = by_concatenation * 100 + first;
endclass

// Each read through a class by the next, so that no order but that of the reads is right
class Chain #(
    type P = Width#(2)
);
  localparam int k0 = P::L;
  typedef Width#(k0 + 1) t1_t;
  localparam int k1 = t1_t::L;
  typedef Width#(k1 + 1) t2_t;
  localparam int k2 = t2_t::L;
  typedef Width#(k2 + 1) t3_t;
  localparam int k3 = t3_t::L;
  typedef Width#(k3 + 1) t4_t;
  localparam int k4 = t4_t::L;
  typedef Width#(k4 + 1) t5_t;
  localparam int k5 = t5_t::L;
  typedef Width#(k5 + 1) t6_t;
  localparam int k6 = t6_t::L;
  typedef Width#(k6 + 1) t7_t;
  localparam int k7 = t7_t::L;
  typedef Width#(k7 + 1) t8_t;
  localparam int k8 = t8_t::L;
  typedef Width#(k8 + 1) t9_t;
  localparam int k9 = t9_t::L;
  typedef Width#(k9 + 1) t10_t;
  localparam int k10 = t10_t::L;
  typedef Width#(k10 + 1) t11_t;
  localparam int k11 = t11_t::L;
  localparam int sum = k0 + k1 + k2 + k3 + k4 + k5
      + k6 + k7 + k8 + k9 + k10 + k11;
endclass

module sub #(
    parameter int V = 3
) ();
endmodule

module t;
  typedef User#(Width#(5)) user5_t;
  sub #(.V(user5_t::first_second)) both ();
  sub #(.V(User#()::second_first)) swapped ();
  sub #(.V(Chain#()::sum)) chain ();
  sub #(.V(Chain#(Width#(5))::sum)) chain5 ();
  sub #(.V(Indirect#(Width#(5))::item_first)) item ();
  sub #(.V(OtherItem#(Width#(3))::list_first)) other_item ();
  sub #(.V(Declared#(Width#(5))::ones_first)) ones ();
  sub #(.V(Declared#(Width#(5))::typed_ones_first)) typed_ones ();
  sub #(.V(Declared#(Width#(5))::list_first)) list ();
  sub #(.V(Declared#(Width#(6))::bits_constant_first)) bits_constant ();
  sub #(.V(Declared#(Width#(6))::bits_first)) bits ();
  sub #(.V(Declared#(Width#(6))::size_first)) size ();
  sub #(.V(Declared#(Width#(6))::high_first)) high ();
  sub #(.V(Declared#(Width#(6))::type_operator_first)) type_operator ();
  sub #(.V(Declared#(Width#(6))::struct_member_first)) struct_member ();
  sub #(.V(Declared#(Width#(6))::concatenation_first)) concatenation ();
  sub #(.V(Indirect#(Width#(6))::function_first)) func ();
  sub #(.V(Indirect#(Width#(8))::type_first)) typed ();

  initial begin
    `checkd(both.V, 19);
    `checkd(swapped.V, 703);
    `checkd(chain.V, 168);
    `checkd(chain5.V, 204);
    `checkd(other_item.V, 304);
    `checkd(ones.V, 6306);
    `checkd(typed_ones.V, 6306);
    `checkd(list.V, 906);
    `checkd(bits_constant.V, 707);
    `checkd(bits.V, 707);
    `checkd(size.V, 907);
    `checkd(high.V, 807);
    `checkd(type_operator.V, 707);
    `checkd(struct_member.V, 707);
    `checkd(concatenation.V, 1407);
    `checkd(item.V, 806);
    `checkd(func.V, 807);
    `checkd(typed.V, 909);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
