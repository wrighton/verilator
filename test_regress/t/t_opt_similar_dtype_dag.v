// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Two specializations of a class hold similar union types nested 40 deep, each union two members
// of the one below, and passing one by reference to the other's type compiles quickly

class Types #(
    int P = 0
);
  typedef bit [128 + (P % 2):0] u0_t;
  // verilog_format: off
  typedef union packed {u0_t a; u0_t b;} u1_t;
  typedef union packed {u1_t a; u1_t b;} u2_t;
  typedef union packed {u2_t a; u2_t b;} u3_t;
  typedef union packed {u3_t a; u3_t b;} u4_t;
  typedef union packed {u4_t a; u4_t b;} u5_t;
  typedef union packed {u5_t a; u5_t b;} u6_t;
  typedef union packed {u6_t a; u6_t b;} u7_t;
  typedef union packed {u7_t a; u7_t b;} u8_t;
  typedef union packed {u8_t a; u8_t b;} u9_t;
  typedef union packed {u9_t a; u9_t b;} u10_t;
  typedef union packed {u10_t a; u10_t b;} u11_t;
  typedef union packed {u11_t a; u11_t b;} u12_t;
  typedef union packed {u12_t a; u12_t b;} u13_t;
  typedef union packed {u13_t a; u13_t b;} u14_t;
  typedef union packed {u14_t a; u14_t b;} u15_t;
  typedef union packed {u15_t a; u15_t b;} u16_t;
  typedef union packed {u16_t a; u16_t b;} u17_t;
  typedef union packed {u17_t a; u17_t b;} u18_t;
  typedef union packed {u18_t a; u18_t b;} u19_t;
  typedef union packed {u19_t a; u19_t b;} u20_t;
  typedef union packed {u20_t a; u20_t b;} u21_t;
  typedef union packed {u21_t a; u21_t b;} u22_t;
  typedef union packed {u22_t a; u22_t b;} u23_t;
  typedef union packed {u23_t a; u23_t b;} u24_t;
  typedef union packed {u24_t a; u24_t b;} u25_t;
  typedef union packed {u25_t a; u25_t b;} u26_t;
  typedef union packed {u26_t a; u26_t b;} u27_t;
  typedef union packed {u27_t a; u27_t b;} u28_t;
  typedef union packed {u28_t a; u28_t b;} u29_t;
  typedef union packed {u29_t a; u29_t b;} u30_t;
  typedef union packed {u30_t a; u30_t b;} u31_t;
  typedef union packed {u31_t a; u31_t b;} u32_t;
  typedef union packed {u32_t a; u32_t b;} u33_t;
  typedef union packed {u33_t a; u33_t b;} u34_t;
  typedef union packed {u34_t a; u34_t b;} u35_t;
  typedef union packed {u35_t a; u35_t b;} u36_t;
  typedef union packed {u36_t a; u36_t b;} u37_t;
  typedef union packed {u37_t a; u37_t b;} u38_t;
  typedef union packed {u38_t a; u38_t b;} u39_t;
  typedef union packed {u39_t a; u39_t b;} u40_t;
  // verilog_format: on
  typedef u40_t elem_t;
  typedef elem_t arr_t[2];
endclass

typedef Types#(0)::arr_t arr0_t;
typedef Types#(2)::arr_t arr2_t;
typedef Types#(0)::elem_t elem0_t;
typedef Types#(2)::elem_t elem2_t;

module t;
  task automatic wr(ref arr0_t dst, const ref arr2_t src, input elem0_t v);
    /* verilator no_inline_task */
    dst[bit'(src[0])] = v;
  endtask

  arr0_t a;
  arr2_t b;
  initial begin
    b[0] = elem2_t'(1);
    b[1] = '0;
    a[0] = '0;
    a[1] = '0;
    wr(a, b, elem0_t'(129'h1_2345_6789));
    `checkh(a[0], '0);
    `checkh(a[1], 129'h1_2345_6789);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
