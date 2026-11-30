// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class bc #(
    int K = 128
);
  typedef enum {
    S128 = 128,
    S256 = 256
  } ks_e;
  ks_e ks;
  function void set_key(bc#()::ks_e k);
    ks = k;  // Bad: the enum type of another specialization
  endfunction
endclass

module t;
  bc #(256) g = new;
endmodule
