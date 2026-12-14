// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An assignment pattern as a queue insert() or delete() index is unsupported
module t;
  int q[$];
  initial begin
    q.insert('{0: 1'b1, default: 1'b0}, 9);
    q.delete('{0: 1'b1, default: 1'b0});
`ifdef VERILATOR
    q.delete($c(1) ? '{1: 1'b1, default: 1'b0} : 0);
`endif
  end
endmodule
