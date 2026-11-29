// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

package tbi_cls_pkg;
  typedef enum logic [7:0] {
    E_ONE = 8'h01,
    E_TWO = 8'h02
  } e_t;
  class tbi_cls;
    static function logic [7:0] k();
      return 8'h05;
    endfunction
  endclass
endpackage

package tbi_exp_pkg;
  import tbi_cls_pkg::tbi_cls;
  export tbi_cls_pkg::tbi_cls;
endpackage
