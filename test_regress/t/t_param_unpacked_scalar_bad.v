// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An unpacked aggregate is not assignment compatible with an integral, real
// or string parameter (IEEE 1800-2023 7.6)

typedef int int_t;
typedef enum {
  E0,
  E1
} e_t;
typedef struct {
  int a;
  int b;
} s_t;
typedef union {
  int a;
  int b;
} u_t;

class Cls #(
    parameter int P = 0
);
  static function int get();
    return P;
  endfunction
endclass

interface ifc #(
    parameter int P = 0
);
endinterface

module sub #(
    parameter int P = 0,
    parameter int_t T = 0
);
endmodule

module sub_def;
  parameter int P = 0;
endmodule

module t;
  localparam int FIX[3:1] = '{1, 2, 3};
  localparam int DYN[] = '{4, 5};
  localparam int QUE[$] = '{6, 7};
  localparam int ASC[int] = '{3: 8};
  localparam s_t STR = '{a: 1, b: 2};

  // Localparam values
  localparam int L_FIX = FIX;
  localparam logic [62:0] L_DYN = DYN;
  localparam bit [6:0] L_QUE = QUE;
  localparam int_t L_ASC = ASC;
  localparam int L_STR = STR;
  localparam string L_STRING = FIX;
  localparam real L_REAL = FIX;
  localparam e_t L_ENUM = FIX;

  // Function results
  function automatic s_t mk(int a);
    return '{a: a, b: a};
  endfunction
  function automatic u_t mku(int a);
    u_t u;
    u.a = a;
    return u;
  endfunction
  localparam int L_FUNC = mk(2);
  localparam int L_UNI = mku(3);

  // Overrides
  sub #(
      .P(FIX),
      .T(QUE)
  ) u_sub ();
  ifc #(.P(DYN)) u_ifc ();
  initial $display("%0d", Cls#(STR)::get());

  // Defparam
  sub_def u_def ();
  defparam u_def.P = FIX;
endmodule
