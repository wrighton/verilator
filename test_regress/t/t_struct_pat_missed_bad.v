// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  typedef struct {
    int a;
    real r;
    string s;
    int ua[2];
  } s_t;

  localparam s_t P = '{a: 1};  // Bad
  localparam real R = P.r * 2.0;
  localparam string S = {P.s, "x"};
  localparam int U = P.ua[1];
  localparam bit B = P == '{a: 1, r: 1.0, s: "", ua: '{0, 0}};

  function automatic real fr();
    s_t v;
    v = '{a: 1, s: "", ua: '{0, 0}};  // Bad
    return v.r * 2.0;
  endfunction
  localparam real FR = fr();

  class Cls;
  endclass
  typedef struct {
    int a;
    Cls c;
  } c_t;
  function automatic int fc();
    c_t v;
    v = '{a: 1};  // Bad
    return v.a;
  endfunction
  localparam int FC = fc();

endmodule
