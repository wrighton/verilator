// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

package tbi_pkg;
  typedef logic [`TBI_WIDTH-1:0] word_t;
  function automatic word_t twice(word_t w);
    return w * 2;
  endfunction
endpackage
